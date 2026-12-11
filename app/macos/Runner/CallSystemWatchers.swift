import ApplicationServices
import Cocoa
import CoreAudio
import Darwin

// The system half of Phase 6 call detection: CoreAudio per-process audio state,
// Accessibility reads of windows and notification banners, and app icons. Each piece
// only *observes* and hands plain values to the pure layer (CallCatalog.swift /
// CallSessionTracker.swift). Nothing here imports Flutter, so it can be exercised
// outside the app.

// MARK: - Audio: which call apps have their mic / speakers running

/// Watches CoreAudio's per-process objects (macOS 14.2+): every process that has
/// opened audio appears as an object with an `IsRunningInput` / `IsRunningOutput`
/// flag. Event-driven: a listener on the process list, and one on each call app's
/// flags. Below macOS 14.2 it does nothing (no detection, no crash). Needs no
/// permission: these are read-only HAL properties, no audio stream is opened.
final class CallAudioWatcher {
  /// What counts as a call app for a process. Injected so a harness can adopt
  /// processes the catalog does not know.
  typealias Resolver = (_ bundleId: String, _ pid: pid_t, _ executablePath: String?) -> CallApp?

  var onChange: (() -> Void)?

  private let resolver: Resolver
  private struct Tracked {
    let pid: pid_t
    let app: CallApp
    var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
  }
  private var tracked: [AudioObjectID: Tracked] = [:]
  private var resolution: [pid_t: CallApp?] = [:]
  private var listListener: AudioObjectPropertyListenerBlock?
  private var started = false

  init(resolver: @escaping Resolver = CallAudioWatcher.catalogResolver) {
    self.resolver = resolver
  }

  /// The real resolver: CoreAudio's bundle id first (browser helpers carry the
  /// browser's id plus ".helper"), then the process's executable path, whose first
  /// `.app` component is the outermost app.
  static let catalogResolver: Resolver = { bundleId, _, path in
    if let app = CallAppCatalog.resolve(audioBundleId: bundleId) { return named(app) }
    guard let path = path, let appPath = CallAppCatalog.outermostAppPath(fromExecutablePath: path),
      let id = Bundle(path: appPath)?.bundleIdentifier, let app = CallAppCatalog.app(withBundleId: id)
    else { return nil }
    return named(app)
  }

  /// A PWA is just "Web app" in the catalog; the real name is on the running app.
  private static func named(_ app: CallApp) -> CallApp {
    guard app.name == "Web app" else { return app }
    let name = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleId).first?.localizedName
    return CallApp(bundleId: app.bundleId, name: name ?? app.name, kind: app.kind, aliases: [])
  }

  var isSupported: Bool {
    if #available(macOS 14.2, *) { return true }
    return false
  }

  func start() {
    guard !started else { return }
    started = true
    guard #available(macOS 14.2, *) else { return }
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.syncProcesses()
      self?.onChange?()
    }
    listListener = block
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
    syncProcesses()
  }

  func stop() {
    guard started else { return }
    started = false
    guard #available(macOS 14.2, *) else { return }
    if let block = listListener {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
      )
      AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
    }
    listListener = nil
    for (id, _) in tracked { removeListeners(for: id) }
    tracked.removeAll()
    resolution.removeAll()
  }

  /// Per call app (key: bundle id): is any of its processes running input / output.
  func presence() -> [String: CallWorld.AudioPresence] {
    var result: [String: CallWorld.AudioPresence] = [:]
    guard #available(macOS 14.2, *) else { return result }
    for (id, entry) in tracked {
      let input = Self.flag(id, kAudioProcessPropertyIsRunningInput)
      let output = Self.flag(id, kAudioProcessPropertyIsRunningOutput)
      guard input || output else { continue }
      var presence = result[entry.app.bundleId] ?? CallWorld.AudioPresence(app: entry.app, input: false, output: false)
      presence.input = presence.input || input
      presence.output = presence.output || output
      result[entry.app.bundleId] = presence
    }
    return result
  }

  // MARK: Process list

  @available(macOS 14.2, *)
  private func syncProcesses() {
    let current = Self.processObjects()
    for id in tracked.keys where !current.contains(id) {
      removeListeners(for: id)
      if let pid = tracked[id]?.pid { resolution[pid] = nil }
      tracked[id] = nil
    }
    for id in current where tracked[id] == nil {
      guard let pid = Self.pid(of: id), let app = resolve(id, pid: pid) else { continue }
      var entry = Tracked(pid: pid, app: app)
      for selector in [kAudioProcessPropertyIsRunningInput, kAudioProcessPropertyIsRunningOutput] {
        var address = AudioObjectPropertyAddress(
          mSelector: selector,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
        AudioObjectAddPropertyListenerBlock(id, &address, DispatchQueue.main, block)
        entry.listeners.append((address, block))
      }
      tracked[id] = entry
    }
  }

  @available(macOS 14.2, *)
  private func resolve(_ id: AudioObjectID, pid: pid_t) -> CallApp? {
    if let cached = resolution[pid] { return cached }
    let app = resolver(Self.bundleId(of: id) ?? "", pid, Self.executablePath(pid))
    resolution[pid] = .some(app)
    return app
  }

  private func removeListeners(for id: AudioObjectID) {
    guard let entry = tracked[id] else { return }
    for (address, block) in entry.listeners {
      var address = address
      AudioObjectRemovePropertyListenerBlock(id, &address, DispatchQueue.main, block)
    }
  }

  // MARK: HAL reads

  @available(macOS 14.2, *)
  private static func processObjects() -> [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
  }

  @available(macOS 14.2, *)
  private static func flag(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr && value != 0
  }

  @available(macOS 14.2, *)
  private static func pid(of id: AudioObjectID) -> pid_t? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyPID,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var pid: pid_t = 0
    var size = UInt32(MemoryLayout<pid_t>.size)
    return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &pid) == noErr ? pid : nil
  }

  @available(macOS 14.2, *)
  private static func bundleId(of id: AudioObjectID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyBundleID,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let cf = value else { return nil }
    return cf.takeRetainedValue() as String
  }

  static func executablePath(_ pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? String(cString: buffer) : nil
  }
}

// MARK: - Accessibility: what an app's windows say

enum CallAccessibility {
  /// Read-only. Never prompts: Accessibility is something the user grants in
  /// System Settings, as for Now Playing and Clock; without it, names, browser
  /// calls, banners and waiting-room text are simply unavailable.
  static var isTrusted: Bool { AXIsProcessTrusted() }

  static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
  }

  static func string(_ element: AXUIElement, _ name: String) -> String? {
    guard let value = attribute(element, name) as? String, !value.isEmpty else { return nil }
    return value
  }

  static func children(_ element: AXUIElement) -> [AXUIElement] {
    (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
  }

  static func windows(of pid: pid_t) -> [AXUIElement] {
    let app = AXUIElementCreateApplication(pid)
    // A hung app must not hang the reader.
    AXUIElementSetMessagingTimeout(app, 0.4)
    return (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
  }

  /// Texts of one subtree, shallow and capped: titles, descriptions and values.
  static func texts(in root: AXUIElement, maxDepth: Int, maxNodes: Int) -> [String] {
    var out: [String] = []
    var visited = 0
    func walk(_ element: AXUIElement, _ depth: Int) {
      guard depth <= maxDepth, visited < maxNodes else { return }
      visited += 1
      for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        if let text = string(element, name) { out.append(text) }
      }
      for child in children(element) { walk(child, depth + 1) }
    }
    walk(root, 0)
    return out
  }
}

/// Reads what one running app's windows say. Browsers give window titles only (a
/// tab's title is the front tab's; a call in a background tab is not seen); native
/// apps also give a shallow pass over their static text, for waiting-room and
/// ringing messages.
enum CallWindowReader {
  static func info(for app: CallApp, pid: pid_t) -> CallWorld.WindowInfo? {
    guard CallAccessibility.isTrusted else { return nil }
    let windows = CallAccessibility.windows(of: pid)
    guard !windows.isEmpty else { return nil }
    let titles = windows.compactMap { CallAccessibility.string($0, kAXTitleAttribute) }
    var texts: [String] = []
    if app.kind == .native {
      for window in windows.prefix(3) { texts += CallAccessibility.texts(in: window, maxDepth: 6, maxNodes: 80) }
    }

    var service: CallService?
    var rawTitle: String?
    if app.kind == .browser {
      guard let match = CallServiceMatcher.service(forTitles: titles) else {
        return CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
      }
      service = match.service
      rawTitle = match.title
    } else {
      rawTitle = titles.first
    }
    let cleaned = rawTitle.flatMap { CallTitleCleaner.clean($0, app: app, serviceName: service?.name) }
    // For native apps every window title is a candidate for the meeting's name.
    let title =
      cleaned
      ?? (app.kind == .native ? titles.lazy.compactMap { CallTitleCleaner.clean($0, app: app, serviceName: nil) }.first : nil)
    return CallWorld.WindowInfo(service: service, title: title, phase: CallPhrases.phase(forTexts: titles + texts))
  }

  /// Brings the app forward and, when we know which window the call is in, raises it.
  static func raiseCallWindow(pid: pid_t, matching title: String?, serviceName: String?) {
    guard CallAccessibility.isTrusted else { return }
    let windows = CallAccessibility.windows(of: pid)
    let needles = [title, serviceName].compactMap { $0?.lowercased() }
    for window in windows {
      guard let windowTitle = CallAccessibility.string(window, kAXTitleAttribute)?.lowercased() else { continue }
      if needles.contains(where: { windowTitle.contains($0) }) {
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        return
      }
    }
  }
}

// MARK: - Accessibility: incoming-call banners

/// Finds incoming-call banners in Notification Center. Polls cheaply (one
/// Accessibility call for the window list) and only walks windows it has not
/// already judged, so an idle poll costs almost nothing.
///
/// FRAGILE and unverified against a real call banner: the banner's Accessibility
/// shape is the same technique RingingNotificationController relies on for the
/// Clock alarm banner (actions on the banner element, "Name:Accept\nTarget:...").
final class CallBannerReader {
  struct Handle {
    let rawName: String
    let element: AXUIElement
  }

  struct Hit {
    let banner: IncomingBanner
    let handles: [Handle]
  }

  private static let notificationCenterBundleId = "com.apple.notificationcenterui"
  private var judgedNotBanners: [AXUIElement] = []
  private var scans = 0

  /// Everything currently on screen that is an incoming call. Call off the main thread.
  func scan() -> [Hit] {
    guard CallAccessibility.isTrusted,
      let nc = NSRunningApplication.runningApplications(withBundleIdentifier: Self.notificationCenterBundleId).first
    else {
      judgedNotBanners.removeAll()
      return []
    }
    scans += 1
    let windows = CallAccessibility.windows(of: nc.processIdentifier)
    // Forget judged windows that have gone; re-judge the rest now and then, in case
    // a banner's text arrived after it appeared.
    judgedNotBanners = judgedNotBanners.filter { known in windows.contains { CFEqual($0, known) } }
    if scans % 8 == 0 { judgedNotBanners.removeAll() }

    var hits: [Hit] = []
    for window in windows {
      if judgedNotBanners.contains(where: { CFEqual($0, window) }) { continue }
      let (texts, handles) = Self.collect(window)
      let names = handles.map(\.rawName)
      if let banner = CallBannerParser.parse(texts: texts, actionNames: names) {
        hits.append(Hit(banner: banner, handles: handles))
      } else {
        judgedNotBanners.append(window)
      }
    }
    return hits
  }

  private static func collect(_ root: AXUIElement) -> ([String], [Handle]) {
    var texts: [String] = []
    var handles: [Handle] = []
    var visited = 0
    func walk(_ element: AXUIElement, _ depth: Int) {
      guard depth <= 10, visited < 150 else { return }
      visited += 1
      for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        if let text = CallAccessibility.string(element, name) { texts.append(text) }
      }
      var names: CFArray?
      if AXUIElementCopyActionNames(element, &names) == .success, let list = names as? [String] {
        for name in list { handles.append(Handle(rawName: name, element: element)) }
      }
      for child in CallAccessibility.children(element) { walk(child, depth + 1) }
    }
    walk(root, 0)
    return (texts, handles)
  }

  static func press(_ handle: Handle) -> Bool {
    AXUIElementPerformAction(handle.element, handle.rawName as CFString) == .success
  }
}

// MARK: - Icons

/// An app's icon as a small PNG for the pill, cached per app.
final class CallIconProvider {
  private var cache: [String: Data] = [:]
  private let pixels: CGFloat = 96

  func png(forBundleId bundleId: String) -> Data? {
    if let cached = cache[bundleId] { return cached }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return nil }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    guard let data = Self.pngData(icon, pixels: pixels) else { return nil }
    cache[bundleId] = data
    return data
  }

  static func pngData(_ image: NSImage, pixels: CGFloat) -> Data? {
    let size = Int(pixels)
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
      )
    else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
  }
}
