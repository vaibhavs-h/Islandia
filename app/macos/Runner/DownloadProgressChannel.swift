import Cocoa
import FlutterMacOS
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
      var finished: [String: Any] = ["type": "finished", "name": entry.lastName, "operation": entry.lastOperation, "completed": completed]
      if let url = entry.lastURL {
        let final = Self.finalURL(for: url)
        finished["path"] = final.path
        if let size = Self.fileSize(final: final, partial: url, reportedTotal: entry.lastTotalUnits) { finished["sizeBytes"] = size }
        if let kind = Self.kindDescription(for: final) { finished["kind"] = kind }
      }
      eventSink?(finished)
    }
    publishActive()
    if tracked.isEmpty { stopTimer() }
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
      entry.lastName = Self.displayName(for: url)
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
