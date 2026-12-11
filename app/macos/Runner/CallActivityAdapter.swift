import ApplicationServices
import Cocoa

/// Wires the system watchers (CallSystemWatchers.swift) to the session state machine
/// (CallSessionTracker.swift) and turns its updates into plain dictionaries for
/// CallActivityChannel. No Flutter here, so it runs in a harness too.
///
/// What each source can tell us, in order of how much to trust it:
///  - A call app's mic/speakers running (CoreAudio): reliable, no permission.
///  - Names, browser calls, waiting-room text, incoming banners: Accessibility
///    (`AXIsProcessTrusted`), never auto-prompted; absent without it.
///
/// Costs: while idle, one cheap Accessibility call per second (the Notification Center
/// window list) and nothing else. Window reads run only for a call app that has audio
/// running or is frontmost; the camera log watch runs only while a call is live.
final class CallActivityAdapter {
  /// One emitted call event, ready for the method channel.
  struct Emission {
    var fields: [String: Any]
    var icon: Data?
  }

  /// Watches the camera while a call is live; returns how to stop. Injected because
  /// the WindowServer log adapter lives in the Flutter-facing layer.
  typealias CameraProbe = (_ onChange: @escaping (Bool) -> Void) -> (() -> Void)

  var emit: ((Emission) -> Void)?
  var cameraProbe: CameraProbe?

  private let tracker = CallSessionTracker()
  private let audio: CallAudioWatcher
  private let bannerReader = CallBannerReader()
  private let icons = CallIconProvider()
  private let workQueue = DispatchQueue(label: "islandia.call-activity.accessibility", qos: .utility)

  private var world = CallWorld()
  private var bannerHandles: [String: [CallBannerReader.Handle]] = [:]
  private var started = false

  private var clockTimer: Timer?
  private var clockInterval: TimeInterval?
  private var windowTimer: Timer?
  private var bannerTimer: Timer?
  private var windowReadInFlight = false
  private var bannerScanInFlight = false
  private var activationObserver: NSObjectProtocol?
  private var stopCamera: (() -> Void)?

  init(audio: CallAudioWatcher = CallAudioWatcher()) {
    self.audio = audio
  }

  // MARK: Lifecycle (main thread)

  func start() {
    guard !started else { return }
    started = true
    audio.onChange = { [weak self] in self?.audioChanged() }
    audio.start()
    world.audio = audio.presence()

    // Waiting-room text is only on screen once the app is in front.
    activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in self?.readWindows() }

    bannerTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.scanBanners() }
    pump()
  }

  func stop() {
    guard started else { return }
    started = false
    audio.stop()
    audio.onChange = nil
    if let observer = activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    activationObserver = nil
    for timer in [clockTimer, windowTimer, bannerTimer] { timer?.invalidate() }
    clockTimer = nil
    windowTimer = nil
    bannerTimer = nil
    clockInterval = nil
    stopCamera?()
    stopCamera = nil
    world = CallWorld()
    bannerHandles.removeAll()
  }

  // MARK: Inputs

  private func audioChanged() {
    world.audio = audio.presence()
    readWindows()
    pump()
  }

  private func scanBanners() {
    guard !bannerScanInFlight else { return }
    bannerScanInFlight = true
    workQueue.async { [weak self] in
      guard let self else { return }
      let hits = self.bannerReader.scan()
      DispatchQueue.main.async {
        self.bannerScanInFlight = false
        guard self.started else { return }
        self.bannerHandles = Dictionary(hits.map { ($0.banner.app.bundleId, $0.handles) }, uniquingKeysWith: { _, new in new })
        let banners = hits.map(\.banner)
        if banners != self.world.banners {
          self.world.banners = banners
          self.pump()
        }
      }
    }
  }

  /// Reads the windows of every call app that could be in a call: it has audio
  /// running, or it is the front app.
  private func readWindows() {
    guard started, CallAccessibility.isTrusted, !windowReadInFlight else { return }
    var targets: [String: CallApp] = [:]
    for (key, presence) in world.audio { targets[key] = presence.app }
    if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
      let app = CallAppCatalog.app(withBundleId: front), app.kind == .native
    {
      targets[front] = app
    }
    guard !targets.isEmpty else {
      if !world.windows.isEmpty {
        world.windows = [:]
        pump()
      }
      return
    }
    windowReadInFlight = true
    let snapshot = targets
    workQueue.async { [weak self] in
      var infos: [String: CallWorld.WindowInfo] = [:]
      for (key, app) in snapshot {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: key).first,
          let info = CallWindowReader.info(for: app, pid: running.processIdentifier)
        else { continue }
        infos[key] = info
      }
      DispatchQueue.main.async {
        guard let self else { return }
        self.windowReadInFlight = false
        guard self.started else { return }
        if infos != self.world.windows {
          self.world.windows = infos
          self.pump()
        }
      }
    }
  }

  // MARK: Pump

  /// Runs the state machine on the current world and sends what changed.
  func pump() {
    guard started else { return }
    let updates = tracker.update(world, now: Date())
    for update in updates { send(update) }
    manageTimers()
  }

  private func manageTimers() {
    // The clock only runs while there is something to decide or a call to end.
    let interval = tracker.clockInterval
    if interval != clockInterval {
      clockTimer?.invalidate()
      clockTimer = nil
      clockInterval = interval
      if let interval {
        clockTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.pump() }
      }
    }
    // Window text is re-read while a call app has audio or a call is live.
    let wantsWindows = !world.audio.isEmpty || tracker.hasSessions
    if wantsWindows, windowTimer == nil {
      windowTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.readWindows() }
    } else if !wantsWindows, windowTimer != nil {
      windowTimer?.invalidate()
      windowTimer = nil
    }
    // The camera log watch costs a subprocess: only while a call is live.
    if tracker.hasSessions, stopCamera == nil, let probe = cameraProbe {
      stopCamera = probe { [weak self] on in
        guard let self, self.started, self.world.cameraInUse != on else { return }
        self.world.cameraInUse = on
        self.pump()
      }
    } else if !tracker.hasSessions, let stop = stopCamera {
      stop()
      stopCamera = nil
      world.cameraInUse = false
    }
  }

  // MARK: Output

  private func send(_ update: CallUpdate) {
    var fields: [String: Any] = [
      "id": update.id,
      "state": update.state.rawValue,
      "appId": update.app.bundleId,
      "appName": update.appName,
      "video": update.isVideo,
      "actions": update.actions.map(\.rawValue),
    ]
    if let title = update.title { fields["title"] = title }
    if let connected = update.connectedAt { fields["connectedAtMs"] = Int(connected.timeIntervalSince1970 * 1000) }
    emit?(Emission(fields: fields, icon: icons.png(forBundleId: update.app.bundleId)))
  }

  // MARK: Control

  /// The user pressed a button on the pill. Calls `completion` on the main thread
  /// with whether the action really happened.
  func perform(id: String, action: CallActionName, completion: @escaping (Bool) -> Void) {
    guard let live = tracker.liveSession(id: id) else { return completion(false) }
    switch action {
    case .open:
      completion(openApp(live.app, title: live.title))
    case .accept, .decline:
      guard let handles = bannerHandles[live.app.bundleId] else { return completion(false) }
      let wanted = handles.first { action == .accept ? CallBannerParser.isAccept($0.rawName) : CallBannerParser.isDecline($0.rawName) }
      guard let handle = wanted else { return completion(false) }
      workQueue.async { [weak self] in
        let pressed = CallBannerReader.press(handle)
        DispatchQueue.main.async {
          if pressed { self?.tracker.markPressed(id: id, action: action, now: Date()) }
          completion(pressed)
        }
      }
    case .leave:
      // No app exposes a leave button we can press reliably; never listed in
      // `actions`, so the pill never offers it.
      completion(false)
    }
  }

  private func openApp(_ app: CallApp, title: String?) -> Bool {
    let serviceName = world.windows[app.bundleId]?.service?.name
    if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleId).first {
      let pid = running.processIdentifier
      running.activate(options: [.activateAllWindows])
      workQueue.async { CallWindowReader.raiseCallWindow(pid: pid, matching: title, serviceName: serviceName) }
      return true
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleId) else { return false }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    return true
  }
}
