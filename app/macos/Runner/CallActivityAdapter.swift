import ApplicationServices
import Cocoa

/// Wires the system watchers (CallSystemWatchers.swift) to the session state machine
/// (CallSessionTracker.swift) and turns its updates into plain dictionaries for
/// CallActivityChannel. No Flutter here, so it runs in a harness too.
///
/// It follows a call that is going on, and nothing else: no incoming or outgoing rings, no
/// waiting rooms. What each source can tell us:
///  - A call app's mic/speakers running (CoreAudio): reliable, no permission. This alone says a
///    native app is in a call.
///  - A browser's tab titles (macOS Automation, asked for by the system the first time): which
///    service a browser's microphone belongs to (Google Meet, WhatsApp Web...).
///  - A native app's window title (Accessibility, only if the user has given it): the meeting's
///    name where the title carries one. Never asked for.
///
/// Costs: a process-list read once a second; window and tab reads only for a call app that has
/// its microphone on or a call going; the camera log watch only while a call is live.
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
  private let icons = CallIconProvider()
  private let workQueue = DispatchQueue(label: "islandia.call-activity.windows", qos: .utility)

  private var world = CallWorld()
  private var started = false

  private var clockTimer: Timer?
  private var clockInterval: TimeInterval?
  private var windowTimer: Timer?
  private var audioTimer: Timer?
  private var windowReadInFlight = false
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

    // Safety net: CoreAudio does not always say when an app starts or stops using the microphone,
    // so look again every second and act on a difference exactly as if it had said so.
    audioTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.pollAudio() }
    pump()
  }

  func stop() {
    guard started else { return }
    started = false
    audio.stop()
    audio.onChange = nil
    for timer in [clockTimer, windowTimer, audioTimer] { timer?.invalidate() }
    clockTimer = nil
    windowTimer = nil
    audioTimer = nil
    clockInterval = nil
    stopCamera?()
    stopCamera = nil
    world = CallWorld()
  }

  // MARK: Inputs

  private func audioChanged() {
    world.audio = audio.presence()
    readWindows()
    pump()
  }

  private func pollAudio() {
    guard started else { return }
    audio.poll()
    if audio.presence() != world.audio { audioChanged() }
  }

  /// Reads what the windows and tabs of every call app with audio running say.
  private func readWindows() {
    guard started, !windowReadInFlight else { return }
    // Without Accessibility a native app's windows can't be read, but a browser's tabs come
    // from the browser itself (Automation), so browsers are still looked at.
    let trusted = CallAccessibility.isTrusted
    var targets: [String: CallApp] = [:]
    for (key, presence) in world.audio where trusted || presence.app.kind == .browser { targets[key] = presence.app }
    guard !targets.isEmpty else {
      if !world.windows.isEmpty {
        world.windows = [:]
        pump()
      }
      return
    }
    // Asking a browser for its tabs costs it a moment, so only when it could be in a call: its
    // microphone is on, or a call is already being followed in it. Music in a tab is not that.
    let tabReaders = Set(targets.keys.filter { world.audio[$0]?.input == true || tracker.hasSession(forApp: $0) })
    windowReadInFlight = true
    let snapshot = targets
    workQueue.async { [weak self] in
      var infos: [String: CallWorld.WindowInfo] = [:]
      for (key, app) in snapshot {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: key).first,
          let info = CallWindowReader.info(for: app, pid: running.processIdentifier, readTabs: tabReaders.contains(key))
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
    // Window and tab titles are re-read while a call app has audio or a call is live.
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
    }
  }

  private func openApp(_ app: CallApp, title: String?) -> Bool {
    let serviceName = world.windows[app.bundleId]?.service?.name
    if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleId).first {
      let pid = running.processIdentifier
      running.activate(options: [.activateAllWindows])
      workQueue.async {
        if app.kind == .browser, BrowserTabs.reveal(bundleId: app.bundleId, matching: title ?? serviceName) { return }
        CallWindowReader.raiseCallWindow(pid: pid, matching: title, serviceName: serviceName)
      }
      return true
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleId) else { return false }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    return true
  }
}
