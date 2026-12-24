import ApplicationServices
import Cocoa
import CoreAudio
import Darwin

// The system half of call detection: CoreAudio per-process audio state, a browser's tab
// titles (Automation), a native app's window titles (Accessibility), and app icons. Each piece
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

  /// Looks for audio processes that appeared without being announced. CoreAudio's change
  /// notifications are not reliable for every app (Discord's helpers never delivered one), so
  /// the adapter also asks once a second; this is the cheap part of that, a process list read.
  func poll() {
    guard started, #available(macOS 14.2, *) else { return }
    syncProcesses()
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

// MARK: - Accessibility: a native app's window titles

enum CallAccessibility {
  /// Without it only a native app's window title is unavailable: whether a call is going on
  /// comes from audio (and a browser's tabs from Automation). A check only, never a prompt.
  static var isTrusted: Bool { AXIsProcessTrusted() }

  static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
  }

  static func string(_ element: AXUIElement, _ name: String) -> String? {
    guard let value = attribute(element, name) as? String, !value.isEmpty else { return nil }
    return value
  }

  static func windows(of pid: pid_t) -> [AXUIElement] {
    let app = AXUIElementCreateApplication(pid)
    // A hung app must not hang the reader.
    AXUIElementSetMessagingTimeout(app, 0.4)
    return (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
  }
}

/// Reads what one running app's windows say. Browsers give window titles only (a
/// tab's title is the front tab's; a call in a background tab is not seen); native
/// apps also give a shallow pass over their static text, for waiting-room and
/// ringing messages.
enum CallWindowReader {
  /// [readTabs]: a browser is asked for every tab's title (see BrowserTabs); false leaves it
  /// to the front windows' titles, which costs the browser nothing.
  static func info(for app: CallApp, pid: pid_t, readTabs: Bool = true) -> CallWorld.WindowInfo? {
    // Windows need Accessibility; a browser's tabs do not.
    let windows = CallAccessibility.isTrusted ? CallAccessibility.windows(of: pid) : []
    var titles = windows.compactMap { CallAccessibility.string($0, kAXTitleAttribute) }
    var tabsRead = false
    if app.kind == .browser && readTabs {
      // A window's title is only its front tab's, and Accessibility only lists the windows
      // on the current Space. A meeting in a background tab, a minimized window or another
      // Space is found by asking the browser for every tab's title.
      if let tabs = BrowserTabs.titles(bundleId: app.bundleId) {
        titles += tabs
        tabsRead = true
      }
    }
    guard !windows.isEmpty || !titles.isEmpty else { return nil }

    var service: CallService?
    var rawTitle: String?
    if app.kind == .browser {
      guard let match = CallServiceMatcher.service(forTitles: titles) else {
        return CallWorld.WindowInfo(service: nil, title: nil, tabsRead: tabsRead)
      }
      service = match.service
      rawTitle = match.title
    } else {
      rawTitle = titles.first
    }
    let cleaned = rawTitle.flatMap { CallTitleCleaner.clean($0, app: app, serviceName: service?.name) }
    // For native apps every window title is a candidate for the meeting's name.
    let title: String? =
      app.kind == .native && !app.titleNamesTheCall
      ? nil
      : cleaned
        ?? (app.kind == .native ? titles.lazy.compactMap { CallTitleCleaner.clean($0, app: app, serviceName: nil) }.first : nil)
    return CallWorld.WindowInfo(service: service, title: title, tabsRead: tabsRead)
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

// MARK: - Browser tabs (Automation)

/// The title of every tab in every window of a browser, read by asking the browser
/// (macOS Automation, explained by NSAppleEventsUsageDescription). Needed because a call
/// in a background tab, a minimized window or another Space is invisible to the window
/// titles Accessibility gives. Never launches the browser, and the first use asks the
/// user to allow Islandia to control it; if they say no it stays quiet for a while.
enum BrowserTabs {
  private static let lock = NSLock()
  private static var cache: [String: (at: Date, titles: [String])] = [:]
  private static var retryAt: [String: Date] = [:]
  private static var inFlight: Set<String> = []
  /// Its own queue: a browser with many tabs can take seconds to answer, and nothing else
  /// (the banner scan, the window reads) should wait for it.
  private static let queue = DispatchQueue(label: "islandia.call-activity.browser-tabs", qos: .utility)

  /// How long a reading is reused before asking again, and how long an old one is still
  /// trusted while the next is on its way.
  private static let reuse: TimeInterval = 3
  private static let trustFor: TimeInterval = 30
  private static let retryAfterDenied: TimeInterval = 120
  private static let retryAfterFailure: TimeInterval = 10
  private static let notAuthorized = -1743

  private static let bundleIdCharacters = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")

  /// A bundle id goes into AppleScript source as written, and an app picks its own. Anything but
  /// the characters a real one uses (a quote above all) could run as script, so it is refused.
  static func isSafeBundleId(_ bundleId: String) -> Bool {
    !bundleId.isEmpty && bundleId.unicodeScalars.allSatisfy(bundleIdCharacters.contains)
  }

  /// The last reading, or nil when there isn't one (not allowed, not answered yet, or the
  /// browser is not running), so "no call tab" is never confused with "could not look".
  /// Never waits: a stale or missing reading starts a refresh in the background and the next
  /// poll picks it up. The first refresh is what asks the user to allow Islandia to control
  /// the browser.
  static func titles(bundleId: String) -> [String]? {
    guard isSafeBundleId(bundleId),
      !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty
    else { return nil }
    let now = Date()
    lock.lock()
    defer { lock.unlock() }
    let cached = cache[bundleId]
    let stale = cached.map { now.timeIntervalSince($0.at) >= reuse } ?? true
    // Date's own comparison operators crash on the macOS 27 beta this was built against
    // (see CallSessionTracker), so compare the intervals instead.
    let waiting = retryAt[bundleId].map { $0.timeIntervalSinceReferenceDate > now.timeIntervalSinceReferenceDate } ?? false
    if stale, !inFlight.contains(bundleId), !waiting {
      inFlight.insert(bundleId)
      queue.async { refresh(bundleId) }
    }
    if let cached, now.timeIntervalSince(cached.at) < trustFor { return cached.titles }
    return nil
  }

  /// Brings the tab whose title contains [text] to the front of its window and that window to
  /// the front of the browser, wherever it is (a background tab, another Space). True when one
  /// was found. Chromium browsers and Safari only; anything else, or a refusal, is false.
  static func reveal(bundleId: String, matching text: String?) -> Bool {
    guard let text, !text.isEmpty, isSafeBundleId(bundleId),
      !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty
    else { return false }
    let needle = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let source: String
    if bundleId == "com.apple.Safari" {
      source = """
        with timeout of 5 seconds
          tell application id "\(bundleId)"
            repeat with w from 1 to count of windows
              repeat with t from 1 to count of tabs of window w
                if (name of tab t of window w) contains "\(needle)" then
                  set current tab of window w to tab t of window w
                  set index of window w to 1
                  return true
                end if
              end repeat
            end repeat
          end tell
          return false
        end timeout
        """
    } else {
      source = """
        with timeout of 5 seconds
          tell application id "\(bundleId)"
            repeat with w from 1 to count of windows
              repeat with t from 1 to count of tabs of window w
                if (title of tab t of window w) contains "\(needle)" then
                  set active tab index of window w to t
                  set index of window w to 1
                  return true
                end if
              end repeat
            end repeat
          end tell
          return false
        end timeout
        """
    }
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    return error == nil && result?.booleanValue == true
  }

  private static func refresh(_ bundleId: String) {
    let property = bundleId == "com.apple.Safari" ? "name" : "title"
    let source = """
      with timeout of 15 seconds
        tell application id "\(bundleId)" to get \(property) of every tab of every window
      end timeout
      """
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    lock.lock()
    defer { lock.unlock() }
    inFlight.remove(bundleId)
    if let error {
      // Not allowed is a decision, so leave it alone for a while; anything else (the browser
      // was busy, it quit) is worth trying again soon.
      let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
      retryAt[bundleId] = Date().addingTimeInterval(code == notAuthorized ? retryAfterDenied : retryAfterFailure)
      if code == notAuthorized { cache[bundleId] = nil }
    } else if let result {
      retryAt[bundleId] = nil
      cache[bundleId] = (Date(), flatten(result))
    }
  }

  /// The answer is a list of windows, each a list of titles; take every string in it.
  private static func flatten(_ descriptor: NSAppleEventDescriptor) -> [String] {
    if descriptor.numberOfItems == 0 { return descriptor.stringValue.map { [$0] } ?? [] }
    var out: [String] = []
    for index in 1...descriptor.numberOfItems {
      if let item = descriptor.atIndex(index) { out += flatten(item) }
    }
    return out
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
