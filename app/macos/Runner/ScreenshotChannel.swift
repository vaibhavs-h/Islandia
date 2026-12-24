import Cocoa
import FlutterMacOS
import ImageIO
import UniformTypeIdentifiers

/// The screenshot pill's native side: notices a screenshot, keeps a private copy of it, and turns a
/// press-and-drag on the pill into a real file drag.
///
/// How a screenshot is noticed: Spotlight marks every macOS screenshot (`kMDItemIsScreenCapture`), wherever
/// the user saves them, so one live metadata query sees each new one as soon as the file is indexed. No
/// folder is watched and nothing polls. Only images that appear after launch count, so the screenshots
/// already on disk never pop up.
///
/// The pill holds a COPY, like the Shelf: the original stays where macOS put it, so dragging the copy out
/// hands another app a file, dropping it back on the island deletes only the copy, and when the pill's
/// time is up the copy is removed and nothing else is touched. The copy lives in
/// `~/Library/Caches/<bundle id>/Screenshots/`, one file at a time (a new screenshot replaces it).
///
/// MainFlutterWindow forwards the island's drag-destination calls here before the Shelf sees them, since the
/// island is both where this drag starts and where it can be dropped back.
final class ScreenshotChannel: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var query: NSMetadataQuery?
  private var startedAt = Date()
  /// Paths already handled, so an index update that repeats a file does not show it twice.
  private var seen = Set<String>()
  private var gathered = false

  private struct Shot {
    /// The private copy (what a drag hands out).
    let url: URL
    /// The screenshot where macOS saved it (what Show in Finder points at).
    let original: URL
    let name: String
    let width: Int
    let height: Int
    let thumbnailPng: Data
  }

  /// The one screenshot the pill is holding, if any.
  private var shot: Shot?
  private var isDragSessionActive = false
  private weak var dragSourceWindow: NSWindow?
  private var isPendingDeleteOverIsland = false
  /// Shown to Dart as "nothing" right after a successful drag-out while the file stays on disk a while, so
  /// the app that is reading it does not lose it (the same trade the Shelf makes).
  private var isDisplayedAsGone = false

  private static let storageDirectory: URL = {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let dir = caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.islandia.islandia")
      .appendingPathComponent("Screenshots")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()

  /// How long a copy that was dragged out stays on disk, for the app it went to to finish reading it.
  private static let keepAfterDragOut: TimeInterval = 120

  func register(on controller: FlutterViewController) {
    let channel = FlutterEventChannel(
      name: "islandia/screenshot/updates", binaryMessenger: controller.engine.binaryMessenger)
    channel.setStreamHandler(self)

    // No screenshot is held at launch: clear what the last run left behind.
    if AppInstance.isOnly { Self.removeStorageContents() }

    let control = FlutterMethodChannel(
      name: "islandia/screenshot/control", binaryMessenger: controller.engine.binaryMessenger)
    control.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "startDragOut":
        self?.startDragOut()
        result(nil)
      case "clear":
        self?.clear(reason: nil)
        result(nil)
      case "finderIcon":
        result(Self.finderIconPNG().map { FlutterStandardTypedData(bytes: $0) })
      case "reveal":
        self?.revealOriginal()
        result(nil)
      case "lookForNew":
        self?.lookForNew()
        result(nil)
      case "ingest":
        // Debug builds only: pretend this image was just screenshotted (see CallSimulator).
        #if DEBUG
          if let path = call.arguments as? String { self?.ingest(URL(fileURLWithPath: path)) }
        #endif
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    startWatching()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    emit()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  // MARK: Noticing screenshots


  private func startWatching() {
    startedAt = Date()
    let query = NSMetadataQuery()
    query.predicate = NSPredicate(
      format: "kMDItemIsScreenCapture == 1 AND kMDItemContentTypeTree == 'public.image'")
    query.searchScopes = [NSMetadataQueryLocalComputerScope]
    NotificationCenter.default.addObserver(
      self, selector: #selector(queryGathered(_:)), name: .NSMetadataQueryDidFinishGathering, object: query)
    NotificationCenter.default.addObserver(
      self, selector: #selector(queryUpdated(_:)), name: .NSMetadataQueryDidUpdate, object: query)
    self.query = query
    query.start()
  }

  /// The screenshots that were already there: remembered, never shown.
  @objc private func queryGathered(_ note: Notification) {
    guard let query else { return }
    query.disableUpdates()
    for case let item as NSMetadataItem in query.results {
      if let path = item.value(forAttribute: NSMetadataItemPathKey) as? String { seen.insert(path) }
    }
    gathered = true
    query.enableUpdates()
  }

  @objc private func queryUpdated(_ note: Notification) {
    guard gathered else { return }
    let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []
    for item in added {
      guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, seen.insert(path).inserted else {
        continue
      }
      // Only a screenshot taken since launch (a file that was moved in from elsewhere with an old date is not).
      let created = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date
      if let created, created.timeIntervalSinceReferenceDate < startedAt.timeIntervalSinceReferenceDate - 5 { continue }
      ingest(URL(fileURLWithPath: path))
    }
  }

  // MARK: Looking in the screenshot folder

  /// The folder macOS saves screenshots to (Desktop unless the user changed it).
  private static var screenshotFolder: URL {
    let configured = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
    let path = (configured as NSString?)?.expandingTildeInPath
    if let path, !path.isEmpty { return URL(fileURLWithPath: path, isDirectory: true) }
    return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
  }

  private var lookTimer: Timer?

  /// A capture just happened (the system's capture indicator came on): look in the screenshot folder for
  /// the new picture for a while, since the file can land a few seconds later (macOS holds it while its
  /// own floating thumbnail is up). Spotlight alone cannot do this: it hides files in Desktop and
  /// Documents from an app that has not been let in, and reading the folder here is what makes macOS ask
  /// for that once.
  private func lookForNew() {
    let since = Date().addingTimeInterval(-2)
    var tries = 0
    lookTimer?.invalidate()
    lookTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
      guard let self else { return timer.invalidate() }
      tries += 1
      if let found = self.newestScreenshot(since: since) {
        timer.invalidate()
        self.lookTimer = nil
        self.seen.insert(found.path)
        self.ingest(found)
      } else if tries >= 40 {
        timer.invalidate()
        self.lookTimer = nil
      }
    }
  }

  private func newestScreenshot(since: Date) -> URL? {
    let keys: [URLResourceKey] = [.creationDateKey, .contentTypeKey]
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: Self.screenshotFolder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
    else { return nil }
    var best: (url: URL, created: Date)?
    for url in files where !seen.contains(url.path) {
      guard let values = try? url.resourceValues(forKeys: Set(keys)),
        let created = values.creationDate,
        created.timeIntervalSinceReferenceDate >= since.timeIntervalSinceReferenceDate,
        values.contentType?.conforms(to: .image) == true,
        Self.isScreenCapture(url)
      else { continue }
      if best == nil || created.timeIntervalSinceReferenceDate > best!.created.timeIntervalSinceReferenceDate {
        best = (url, created)
      }
    }
    return best?.url
  }

  /// macOS tags every screenshot it saves; the name ("Screenshot ...") is only a fallback for a file that
  /// has lost the tag.
  private static func isScreenCapture(_ url: URL) -> Bool {
    if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) >= 0 { return true }
    let name = url.lastPathComponent
    return name.hasPrefix("Screenshot") || name.hasPrefix("Screen Shot")
  }

  // MARK: Holding a screenshot

  private func ingest(_ source: URL) {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int,
        let thumbnail = Self.thumbnailPNG(from: image)
      else {
        // Not readable yet (still being written): let the next look try again.
        DispatchQueue.main.async { self?.seen.remove(source.path) }
        return
      }
      let destination = Self.storageDirectory.appendingPathComponent(source.lastPathComponent)
      Self.removeStorageContents()
      do {
        try FileManager.default.copyItem(at: source, to: destination)
      } catch {
        DispatchQueue.main.async { self?.seen.remove(source.path) }
        return
      }
      let held = Shot(url: destination, original: source, name: source.deletingPathExtension().lastPathComponent, width: width, height: height, thumbnailPng: thumbnail)
      DispatchQueue.main.async {
        guard let self else { return }
        self.isDisplayedAsGone = false
        self.shot = held
        self.emit()
      }
    }
  }

  /// A small PNG of the screenshot for the pill (the pill never needs the full image).
  private static func thumbnailPNG(from image: CGImageSource) -> Data? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 480,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary) else { return nil }
    let data = NSMutableData()
    guard
      let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(target, cgImage, nil)
    return CGImageDestinationFinalize(target) ? data as Data : nil
  }

  private static func removeStorageContents() {
    guard let contents = try? FileManager.default.contentsOfDirectory(at: storageDirectory, includingPropertiesForKeys: nil) else { return }
    for url in contents { try? FileManager.default.removeItem(at: url) }
  }

  /// The pill is done with the screenshot: its time ran out, or it was dropped back on the island.
  private func clear(reason: String?) {
    // Not after a drag-out: the file stays for a while on purpose, and goes on its own timer.
    guard shot != nil, !isDisplayedAsGone else { return }
    Self.removeStorageContents()
    shot = nil
    isPendingDeleteOverIsland = false
    emit(reason: reason)
  }

  // MARK: Telling Dart

  private func emit(reason: String? = nil) {
    guard let sink = eventSink else { return }
    guard let shot, !isDisplayedAsGone else {
      sink(["state": "none", "reason": reason as Any])
      return
    }
    sink([
      "state": "shown",
      "name": shot.name,
      "width": shot.width,
      "height": shot.height,
      "thumbnailPng": FlutterStandardTypedData(bytes: shot.thumbnailPng),
      "isDragging": isDragSessionActive,
      "pendingDelete": isPendingDeleteOverIsland,
    ])
  }

  // MARK: Finder's own icon (for the Show in Finder button)

  private static func finderIconPNG() -> Data? {
    let icon = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
    let pixels = 64
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
  }

  // MARK: Show in Finder

  /// Selects the screenshot, where macOS saved it, in a Finder window, then dismisses the pill. Nothing
  /// happens if it has since been moved or deleted (the pill's own copy is not the file anyone is looking for).
  private func revealOriginal() {
    guard let held = shot, FileManager.default.fileExists(atPath: held.original.path) else { return }
    NSWorkspace.shared.activateFileViewerSelecting([held.original])
    // The user has gone to Finder for it: the pill is done, shortly after its check has shown.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.dismissAfterReveal) { [weak self] in
      guard let self, !self.isDragSessionActive, self.shot?.url == held.url else { return }
      self.clear(reason: nil)
    }
  }

  /// How long after Show in Finder the pill goes (its green check shows for 0.6 s).
  private static let dismissAfterReveal: TimeInterval = 0.7

  // MARK: Drag-out

  private func startDragOut() {
    guard let shot, !isDragSessionActive else { return }
    guard
      let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }),
      let contentView = window.contentView,
      let event = NSApp.currentEvent
    else { return }
    // A plain file URL, as the Shelf does: it is the one form every app takes (a file promise is only
    // understood by Finder).
    let item = NSDraggingItem(pasteboardWriter: shot.url as NSURL)
    let image = NSImage(data: shot.thumbnailPng) ?? NSWorkspace.shared.icon(forFile: shot.url.path)
    let width: CGFloat = 96
    let height = max(40, min(96, width * CGFloat(shot.height) / CGFloat(max(shot.width, 1))))
    item.setDraggingFrame(NSRect(x: 0, y: 0, width: width, height: height), contents: image)
    isDragSessionActive = true
    dragSourceWindow = window
    emit()
    _ = contentView.beginDraggingSession(with: [item], event: event, source: self)
  }

  // MARK: Drop back on the island (called by MainFlutterWindow before the Shelf's own handling)

  /// True when this drag is the pill's own screenshot coming back to the island.
  func owns(_ sender: NSDraggingInfo) -> Bool {
    sender.draggingSource as? ScreenshotChannel === self
  }

  func draggingOperation(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

  /// Dropped back on the island: the copy is deleted (the original on disk is untouched).
  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    clear(reason: "deleted")
    return true
  }
}

extension ScreenshotChannel: NSDraggingSource {
  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    .copy
  }

  func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
    guard let window = dragSourceWindow else { return }
    let over = window.frame.contains(screenPoint)
    if over == isPendingDeleteOverIsland { return }
    isPendingDeleteOverIsland = over
    emit()
  }

  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    isDragSessionActive = false
    dragSourceWindow = nil
    isPendingDeleteOverIsland = false
    // Dropped back on the island: performDragOperation already cleared it and told Dart.
    guard let held = shot else { return }
    // Dropped nowhere: the pill carries on as it was.
    guard operation != [] else {
      emit()
      return
    }
    // Handed to another app: the pill is done, but the file stays a while for the app to read it.
    isDisplayedAsGone = true
    emit(reason: "draggedOut")
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.keepAfterDragOut) { [weak self] in
      try? FileManager.default.removeItem(at: held.url)
      if self?.shot?.url == held.url {
        self?.shot = nil
        self?.isDisplayedAsGone = false
      }
    }
  }
}
