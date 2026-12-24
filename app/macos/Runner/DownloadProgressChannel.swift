import Cocoa
import FlutterMacOS
import SQLite3
import UniformTypeIdentifiers

/// Download / file-transfer progress (§05, Phase 4) — the same live
/// progress Finder and the Dock's Downloads stack show.
///
/// The blueprint's original plan was an FSEvents watch plus guesswork over
/// partial-file extensions (`.crdownload`, `.download`, `.part`…), which
/// can only ever show "a file is growing" — never a real percentage,
/// because a browser's total size isn't on disk anywhere. macOS has a
/// public API for exactly this instead: apps that move files (Safari,
/// Chromium browsers, Finder, AirDrop) *publish* a file-backed
/// `NSProgress`, and any other process can subscribe to it with
/// `Progress.addSubscriber(forFileURL:withPublishingHandler:)` — real
/// fraction, real file name, real operation kind, event-driven.
///
/// Confirmed in a spike (publisher and subscriber in two separate
/// processes): the subscription covers the folder's *direct children
/// only* — not deeper descendants, and not an ancestor like `/` — so this
/// watches `~/Downloads` specifically, where browsers write. More folders
/// are one line in `watchedDirectories`. Whether a given app publishes at
/// all is up to that app; one that doesn't is simply never seen — the
/// same "silence, never a crash" failure mode as every other provider.
///
/// A subscribed `Progress` is a live proxy whose values keep updating on
/// their own, but its `userInfo` (file URL, operation kind) arrives a
/// moment *after* the publish callback — so entries aren't reported until
/// they have a file URL, and a light 4 Hz timer (running only while a
/// transfer is active, only reading in-memory values) emits the changes.
final class DownloadProgressChannel: NSObject, FlutterStreamHandler, @unchecked Sendable {
  private var eventSink: FlutterEventSink?
  private var subscriptionTokens: [Any] = []
  private var tracked: [ObjectIdentifier: Tracked] = [:]
  private var timer: Timer?
  private var lastEmittedActive: NSArray?

  /// The real name of a download the browser is still writing to a temporary name (Chromium's "Unconfirmed
  /// 456265.crdownload"), by that temporary file's path. The browser's download history knows the name; see
  /// [BrowserDownloadNames].
  private var realNames: [String: String] = [:]
  private var nextLookup: [String: Date] = [:]
  private var lookupTries: [String: Int] = [:]
  private var lookingUp: Set<String> = []

  private final class Tracked {
    let progress: Progress
    var hasEverHadURL = false
    var lastFraction: Double = 0
    var lastName: String = ""
    var lastOperation: String = "other"
    var lastURL: URL?
    var lastTotalUnits: Int64 = 0
    init(progress: Progress) { self.progress = progress }
  }

  /// Directories whose direct children's published progress is watched.
  private var watchedDirectories: [URL] {
    FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)
  }

  func register(on controller: FlutterViewController) {
    let channel = FlutterEventChannel(
      name: "islandia/downloads/updates",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setStreamHandler(self)
    // A quit in the middle of a lookup leaves a copy of the browser's history behind.
    BrowserDownloadNames.queue.async { BrowserDownloadNames.removeLeftovers() }

    let control = FlutterMethodChannel(
      name: "islandia/downloads/control",
      binaryMessenger: controller.engine.binaryMessenger
    )
    control.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  /// Pause/resume/cancel go to the publisher itself (Safari, Chromium, …)
  /// through the subscribed proxy — `Progress.pause()` etc. relay to the
  /// handlers the publishing app registered, so they only do anything for
  /// an app that registered them. Dart only shows a button when the row
  /// says that transfer is actually pausable / cancellable.
  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pause", "resume", "cancel":
      guard let id = call.arguments as? String,
        let entry = tracked.first(where: { "\($0.key.hashValue)" == id })?.value
      else {
        result(nil)
        return
      }
      switch call.method {
      case "pause": entry.progress.pause()
      case "resume": entry.progress.resume()
      default: entry.progress.cancel()
      }
      result(nil)
    case "reveal":
      guard let path = call.arguments as? String else {
        result(nil)
        return
      }
      let url = URL(fileURLWithPath: path)
      if FileManager.default.fileExists(atPath: path) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } else {
        // The file was moved or renamed since — the folder is the next best thing.
        NSWorkspace.shared.open(url.deletingLastPathComponent())
      }
      result(nil)
    case "finderIcon":
      let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
      icon.size = NSSize(width: 64, height: 64)
      if let tiff = icon.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:]) {
        result(FlutterStandardTypedData(bytes: png))
      } else {
        result(nil)
      }
    case "fileIcon":
      guard let fileExtension = call.arguments as? String else {
        result(nil)
        return
      }
      result(Self.iconPNG(forExtension: fileExtension).map { FlutterStandardTypedData(bytes: $0) })
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The file-type icon Finder would show for a file with this extension
  /// (64x64 PNG) — the transfer's real file doesn't exist yet at its final
  /// name while downloading, so this goes by extension, not by path.
  private static func iconPNG(forExtension fileExtension: String) -> Data? {
    let type = UTType(filenameExtension: fileExtension) ?? .data
    let icon = NSWorkspace.shared.icon(for: type)
    icon.size = NSSize(width: 64, height: 64)
    guard
      let tiff = icon.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff)
    else { return nil }
    return bitmap.representation(using: .png, properties: [:])
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    for directory in watchedDirectories {
      let token = Progress.addSubscriber(forFileURL: directory) { [weak self] progress in
        DispatchQueue.main.async { self?.began(progress) }
        return { [weak self] in
          DispatchQueue.main.async { self?.ended(progress) }
        }
      }
      subscriptionTokens.append(token)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    for token in subscriptionTokens { Progress.removeSubscriber(token) }
    subscriptionTokens = []
    timer?.invalidate()
    timer = nil
    tracked = [:]
    lastEmittedActive = nil
    return nil
  }

  private func began(_ progress: Progress) {
    tracked[ObjectIdentifier(progress)] = Tracked(progress: progress)
    startTimerIfNeeded()
  }

  private func ended(_ progress: Progress) {
    guard let entry = tracked.removeValue(forKey: ObjectIdentifier(progress)) else { return }
    if entry.hasEverHadURL {
      let completed = !progress.isCancelled && max(entry.lastFraction, progress.fractionCompleted) >= 0.99
      let finished: [String: Any] = ["type": "finished", "name": entry.lastName, "operation": entry.lastOperation, "completed": completed]
      if let url = entry.lastURL, Self.needsLookup(url), realNames[url.path] == nil {
        // Still under the browser's temporary name. Its history may know the real one; failing that, the finished
        // file will turn up in the folder under it a moment after the browser renames it. Wait a little for that
        // rather than showing "Unconfirmed 123456" on the finished card.
        let path = url.path
        BrowserDownloadNames.queue.async { [weak self] in
          let name = BrowserDownloadNames.lookup(partialPath: path)
          DispatchQueue.main.async {
            guard let self else { return }
            if let name { self.realNames[path] = name }
            if self.realNames[path] == nil && completed {
              self.awaitRenamedFile(for: url, entry: entry, base: finished, tries: 0)
            } else {
              self.emitFinished(finished, entry: entry)
            }
          }
        }
      } else {
        emitFinished(finished, entry: entry)
      }
    }
    publishActive()
    if tracked.isEmpty { stopTimer() }
  }

  /// Sends the finished card for [entry], with the real file (its size and kind) when its path is known.
  private func emitFinished(_ base: [String: Any], entry: Tracked) {
    var finished = base
    if let url = entry.lastURL {
      if let name = realNames[url.path] { finished["name"] = name }
      let final = realNames[url.path].map { url.deletingLastPathComponent().appendingPathComponent($0) }
        ?? Self.finalURL(for: url)
      finished["path"] = final.path
      if let size = Self.fileSize(final: final, partial: url, reportedTotal: entry.lastTotalUnits) { finished["sizeBytes"] = size }
      if let kind = Self.kindDescription(for: final) { finished["kind"] = kind }
    }
    eventSink?(finished)
  }

  /// Looks for the finished file for up to three seconds (the browser renames the temporary file just after it
  /// stops publishing progress), then sends the finished card with whatever name is known.
  private func awaitRenamedFile(for partial: URL, entry: Tracked, base: [String: Any], tries: Int) {
    if let found = Self.renamedFile(near: partial, expectedSize: entry.lastTotalUnits) {
      realNames[partial.path] = found.lastPathComponent
      emitFinished(base, entry: entry)
      return
    }
    if tries >= 10 {
      emitFinished(base, entry: entry)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      self?.awaitRenamedFile(for: partial, entry: entry, base: base, tries: tries + 1)
    }
  }

  /// The file the browser renamed [partial] to: a finished (not partial) file in the same folder that appeared in
  /// the last half minute, preferring the one whose size matches the download's, else the newest.
  private static func renamedFile(near partial: URL, expectedSize: Int64) -> URL? {
    let folder = partial.deletingLastPathComponent()
    let keys: [URLResourceKey] = [.contentModificationDateKey, .creationDateKey, .fileSizeKey, .isDirectoryKey]
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
    else { return nil }
    let cutoff = Date().addingTimeInterval(-30)
    var best: (url: URL, score: Double, when: Date)?
    for url in files where !partialExtensions.contains(url.pathExtension.lowercased()) {
      guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isDirectory != true else { continue }
      let when = max(values.contentModificationDate ?? .distantPast, values.creationDate ?? .distantPast)
      guard when > cutoff else { continue }
      var score = 0.0
      if expectedSize >= 4096, let size = values.fileSize, size > 0 {
        // Within two percent of the size the download reported: almost certainly this one.
        if abs(Double(size) - Double(expectedSize)) / Double(expectedSize) < 0.02 { score = 1 }
      }
      if best == nil || score > best!.score || (score == best!.score && when > best!.when) {
        best = (url, score, when)
      }
    }
    // With a known size, only a file of that size will do (another file saved at the same time is not this one).
    if expectedSize >= 4096, (best?.score ?? 0) < 1 { return nil }
    return best?.url
  }

  private func startTimerIfNeeded() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      self?.publishActive()
    }
  }

  private func stopTimer() {
    timer?.invalidate()
    timer = nil
  }

  private func publishActive() {
    var rows: [[String: Any]] = []
    for (id, entry) in tracked {
      let progress = entry.progress
      // Touching userInfo first is what makes the subscribed proxy fetch its
      // file URL / operation kind — read before it, fileURL stays nil forever
      // (confirmed in-app; the spike only worked because its log line happened
      // to read userInfo first).
      _ = progress.userInfo
      guard let url = progress.fileURL else { continue }
      entry.hasEverHadURL = true
      entry.lastName = realName(for: url)
      entry.lastURL = url
      entry.lastTotalUnits = progress.totalUnitCount
      entry.lastFraction = progress.fractionCompleted
      entry.lastOperation = Self.operationName(progress.fileOperationKind)
      var row: [String: Any] = [
        "id": "\(id.hashValue)",
        "name": entry.lastName,
        "operation": entry.lastOperation,
        "indeterminate": progress.isIndeterminate,
        "fraction": min(max(progress.fractionCompleted, 0), 1),
      ]
      if !progress.isIndeterminate {
        row["completedUnits"] = progress.completedUnitCount
        row["totalUnits"] = progress.totalUnitCount
      }
      if let remaining = progress.estimatedTimeRemaining { row["secondsRemaining"] = remaining }
      row["isPausable"] = progress.isPausable
      row["isPaused"] = progress.isPaused
      row["isCancellable"] = progress.isCancellable
      rows.append(row)
    }
    rows.sort { ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") }
    let snapshot = rows as NSArray
    if let last = lastEmittedActive, last.isEqual(snapshot) { return }
    lastEmittedActive = snapshot
    eventSink?(["type": "active", "transfers": rows])
  }

  /// Browsers write to a temporary partial file and rename on completion —
  /// the user cares about the real file's name, not `.crdownload`.
  private static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "unconfirmed"]

  /// A Chromium download that is still under its temporary "Unconfirmed 123456" name.
  private static func needsLookup(_ url: URL) -> Bool {
    url.pathExtension.lowercased() == "crdownload" && url.deletingPathExtension().lastPathComponent.hasPrefix("Unconfirmed ")
  }

  /// The name to show for a partial file: the real one once the browser's history has given it, else the
  /// partial file's own name. Looks it up in the background (about every 2 seconds, ten times at most).
  private func realName(for url: URL) -> String {
    if let known = realNames[url.path] { return known }
    if Self.needsLookup(url), !lookingUp.contains(url.path), (lookupTries[url.path] ?? 0) < 10,
      (nextLookup[url.path] ?? .distantPast).timeIntervalSinceNow <= 0
    {
      let path = url.path
      lookingUp.insert(path)
      lookupTries[path, default: 0] += 1
      BrowserDownloadNames.queue.async { [weak self] in
        let name = BrowserDownloadNames.lookup(partialPath: path)
        DispatchQueue.main.async {
          guard let self else { return }
          self.lookingUp.remove(path)
          self.nextLookup[path] = Date().addingTimeInterval(2)
          if let name { self.realNames[path] = name }
        }
      }
    }
    return Self.displayName(for: url)
  }

  /// Where the finished file ends up: the partial file's own path minus its
  /// temporary suffix (browsers rename it in place on completion).
  private static func finalURL(for url: URL) -> URL {
    partialExtensions.contains(url.pathExtension.lowercased()) ? url.deletingPathExtension() : url
  }

  /// Size of the finished file for the completed card. The browser may not
  /// have renamed the partial file yet when it unpublishes its progress, so
  /// fall back to the partial file, then to the publisher's own total.
  private static func fileSize(final: URL, partial: URL, reportedTotal: Int64) -> Int64? {
    for candidate in [final, partial] {
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
      if let size = (try? FileManager.default.attributesOfItem(atPath: candidate.path)[.size] as? NSNumber)?.int64Value, size > 0 {
        return size
      }
    }
    return reportedTotal >= 4096 ? reportedTotal : nil
  }

  /// "ZIP Archive", "PDF Document" — the same wording Finder's Kind column
  /// uses. From the real file when it exists, else from the extension.
  private static func kindDescription(for url: URL) -> String? {
    if let kind = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription {
      return kind
    }
    return UTType(filenameExtension: url.pathExtension)?.localizedDescription
  }

  private static func displayName(for url: URL) -> String {
    if partialExtensions.contains(url.pathExtension.lowercased()) {
      return url.deletingPathExtension().lastPathComponent
    }
    return url.lastPathComponent
  }

  private static func operationName(_ kind: Progress.FileOperationKind?) -> String {
    switch kind {
    case .downloading: return "downloading"
    case .receiving: return "receiving"
    case .copying: return "copying"
    case .uploading: return "uploading"
    case .decompressingAfterDownloading: return "decompressing"
    case .duplicating: return "duplicating"
    default: return "other"
    }
  }
}


/// The real names of downloads a Chromium browser (Brave, Chrome, Edge, Vivaldi, Arc, Opera) is still writing
/// under a temporary "Unconfirmed 123456.crdownload" name. The browser records each download, with the name it
/// will end up with, in its History database, so the name is read from there. The database is kept open and
/// locked by the browser, so a copy is read, and removed again at once. It is copied only when it has changed
/// since the last look, and only on [queue]. Reading another app's data may make macOS ask for permission the
/// first time; without it nothing is found and the temporary name is shown as before.
enum BrowserDownloadNames {
  private static let roots = [
    "BraveSoftware/Brave-Browser", "Google/Chrome", "Microsoft Edge", "Vivaldi", "Arc/User Data", "Chromium",
    "com.operasoftware.Opera",
  ]
  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  /// Every lookup runs here, one at a time: never on the main thread, never two copies at once.
  static let queue = DispatchQueue(label: "islandia.browser-download-names", qos: .utility)

  private static let leftoverPrefix = "islandia-history-"
  /// How each history database looked when it last had no answer, by partial file and database.
  /// Only touched on [queue].
  private static var seen: [String: String] = [:]
  /// Replaceable so a test can count the copies.
  static var copyFile: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }

  /// Deletes history copies that an earlier run did not get to remove.
  static func removeLeftovers(in folder: URL = FileManager.default.temporaryDirectory) {
    let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    for url in contents where url.lastPathComponent.hasPrefix(leftoverPrefix) {
      try? FileManager.default.removeItem(at: url)
    }
  }

  /// Size and modification time of the database and the files SQLite keeps beside it.
  private static func state(of history: URL) -> String {
    ["", "-journal", "-wal"].map { suffix in
      let attributes = (try? FileManager.default.attributesOfItem(atPath: history.path + suffix)) ?? [:]
      let size = (attributes[.size] as? NSNumber)?.int64Value ?? -1
      let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
      return "\(size):\(modified)"
    }.joined(separator: ",")
  }

  /// The file name the download whose temporary file is at [partialPath] will have, if a browser knows it.
  static func lookup(
    partialPath: String,
    in support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  ) -> String? {
    for root in roots {
      let base = support.appendingPathComponent(root)
      guard let profiles = try? FileManager.default.contentsOfDirectory(atPath: base.path) else { continue }
      for profile in profiles.sorted() where profile == "Default" || profile.hasPrefix("Profile ") {
        let history = base.appendingPathComponent(profile).appendingPathComponent("History")
        if let name = query(history, partialPath: partialPath) { return name }
      }
    }
    return nil
  }

  static func query(_ history: URL, partialPath: String) -> String? {
    guard FileManager.default.fileExists(atPath: history.path) else { return nil }
    // Taken before the copy, so a write during the copy is looked at again next time.
    let key = partialPath + "|" + history.path
    let before = state(of: history)
    if seen[key] == before { return nil }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(leftoverPrefix + UUID().uuidString)
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return nil }
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = folder.appendingPathComponent("History")
    do { try copyFile(history, copy) } catch { return nil }
    for suffix in ["-journal", "-wal", "-shm"] {
      let source = URL(fileURLWithPath: history.path + suffix)
      if FileManager.default.fileExists(atPath: source.path) {
        try? copyFile(source, URL(fileURLWithPath: copy.path + suffix))
      }
    }
    var db: OpaquePointer?
    guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_close(db) }
    var statement: OpaquePointer?
    let sql = "SELECT target_path FROM downloads WHERE current_path = ?1 ORDER BY id DESC LIMIT 1"
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(statement) }
    sqlite3_bind_text(statement, 1, partialPath, -1, transient)
    let step = sqlite3_step(statement)
    if step == SQLITE_DONE {
      // A clean "not there": no point copying the same database again.
      if seen.count > 200 { seen.removeAll() }
      seen[key] = before
    }
    guard step == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { return nil }
    let target = String(cString: text)
    guard !target.isEmpty else { return nil }
    return (target as NSString).lastPathComponent
  }
}
