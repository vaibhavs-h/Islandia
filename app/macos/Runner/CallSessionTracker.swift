import Foundation

// The session state machine of call detection. Pure: it is fed snapshots of what the world
// looks like (which call apps have audio running, what their windows and tabs say) plus a
// clock, and answers with the events to send to Dart. No CoreAudio, no Accessibility, no
// timers of its own.
//
// It only follows a call that is going on: its audio starts, it runs, it ends. Incoming rings,
// outgoing rings and waiting rooms are not detected.

/// The pill's call states, spelled exactly as the Dart side's CallState enum.
enum CallSessionState: String {
  case inCall, ended

  var isExit: Bool { self == .ended }
}

/// Spelled exactly as the Dart side's CallAction enum.
enum CallActionName: String {
  case open
}

/// One event for Dart: a call's current state. The same `id` keeps meaning the same
/// call; a repeated state with new details (a title that arrived late, the camera
/// turning on) is an update to it, not a new arrival.
struct CallUpdate: Equatable {
  let id: String
  let state: CallSessionState
  let app: CallApp
  /// The service people know a web call by ("Google Meet"), when it is one.
  let serviceName: String?
  let title: String?
  let isVideo: Bool
  let connectedAt: Date?
  let actions: [CallActionName]

  /// What the pill shows as the source: the service for a web call, else the app.
  var appName: String { serviceName ?? app.name }
}

/// What the world looks like right now.
struct CallWorld: Equatable {
  /// Audio activity per call app (key: bundle id), already resolved from CoreAudio
  /// processes. Browsers appear whether or not a call service was matched.
  var audio: [String: AudioPresence] = [:]
  /// What the app's windows and tabs say (key: bundle id): the call service a browser tab
  /// belongs to and a cleaned title.
  var windows: [String: WindowInfo] = [:]
  /// Whether the camera is on anywhere.
  var cameraInUse = false

  struct AudioPresence: Equatable {
    var app: CallApp
    var input: Bool
    var output: Bool
  }

  struct WindowInfo: Equatable {
    var service: CallService?
    var title: String?
    /// True when a browser's whole tab list was read (not only its front windows), so a
    /// service that is not in it really is not open.
    var tabsRead = false
  }
}

final class CallSessionTracker {
  struct Timing {
    /// How long both input and output must be off before a call is over, so
    /// muting (input off, output still on) never ends one and a hiccup does not.
    var endGrace: TimeInterval = 6.0
    /// The same for a browser call, which is judged by its microphone alone (muting keeps the
    /// capture open, so nothing short of leaving the call closes it): leaving should show quickly.
    var browserEndGrace: TimeInterval = 3.0
  }

  var timing = Timing()

  private struct Session {
    let id: String
    let createdAt: Date
    var app: CallApp
    var state: CallSessionState
    var serviceName: String?
    var title: String?
    var isVideo = false
    var connectedAt: Date?
    var actions: [CallActionName] = [.open]
    var lastActive: Date?
    var serviceMissingSince: Date?
    var emitted: CallUpdate?
  }

  private struct Candidate {
    var inputSince: Date?
    var outputSince: Date?
  }

  private var sessions: [String: Session] = [:]  // by app bundle id
  private var candidates: [String: Candidate] = [:]  // by app bundle id
  private var counter = 0

  var hasSessions: Bool { !sessions.isEmpty }

  /// How often to call [update] with the last world while nothing else changes:
  /// quickly while an app's audio is being weighed (a sustain), slowly while calls are
  /// simply live, not at all when there is nothing to watch.
  var clockInterval: TimeInterval? {
    let live = Set(sessions.values.map(\.app.bundleId))
    let deciding = candidates.contains { !live.contains($0.key) && ($0.value.inputSince != nil || $0.value.outputSince != nil) }
    if deciding { return 0.5 }
    return sessions.isEmpty ? nil : 1.0
  }

  /// Whether a call is being tracked for this app (key: bundle id).
  func hasSession(forApp bundleId: String) -> Bool {
    sessions.values.contains { $0.app.bundleId == bundleId }
  }

  /// The session id and app of everything live, for the control channel.
  func liveSession(id: String) -> (app: CallApp, state: CallSessionState, title: String?)? {
    guard let s = sessions.values.first(where: { $0.id == id }) else { return nil }
    return (s.app, s.state, s.title)
  }

  // MARK: Update

  func update(_ world: CallWorld, now: Date) -> [CallUpdate] {
    var out: [CallUpdate] = []

    trackCandidates(world, now: now)
    updateSessions(world, now: now)
    startSessions(world, now: now)

    // Video, titles, and the diff against what was last sent.
    for key in sessions.keys.sorted() {
      guard var s = sessions[key] else { continue }
      let info = world.windows[s.app.bundleId]
      if s.state == .inCall {
        if world.cameraInUse { s.isVideo = true }
        // A browser's call stays the call it began as: another tab matching is not this call
        // becoming that one (it ends, and the other starts fresh).
        if let service = info?.service, s.serviceName == nil || (s.serviceName != service.name && s.app.kind != .browser) {
          s.serviceName = service.name
        }
        if s.title == nil, let title = info?.title { s.title = title }
      }
      sessions[key] = s
      if let update = emit(&s) { out.append(update) }
      sessions[key] = s
    }

    // Exits go out once, then the session is forgotten.
    for key in sessions.keys.sorted() where sessions[key]?.state.isExit == true {
      // A call that ended starts counting from nothing: a mic that stayed on (a browser's)
      // must not give the next call this one's start time.
      if let app = sessions[key]?.app { candidates[app.bundleId] = nil }
      sessions[key] = nil
    }
    return out
  }

  // MARK: Candidates (audio that might become a call)

  private func trackCandidates(_ world: CallWorld, now: Date) {
    for (key, presence) in world.audio {
      var c = candidates[key] ?? Candidate()
      c.inputSince = presence.input ? (c.inputSince ?? now) : nil
      c.outputSince = presence.output ? (c.outputSince ?? now) : nil
      candidates[key] = c
    }
    for key in candidates.keys where world.audio[key] == nil { candidates[key] = nil }
    for key in candidates.keys where candidates[key]?.inputSince == nil && candidates[key]?.outputSince == nil {
      candidates[key] = nil
    }
  }

  /// The moment the audio became call-like, if it has been for long enough.
  private func sustainedSince(_ key: String, app: CallApp, service: CallService?, now: Date) -> Date? {
    guard let c = candidates[key], let input = c.inputSince else { return nil }
    let needsOutput = app.requiresOutput || (service?.requiresOutput ?? false)
    var since = input
    if needsOutput {
      guard let output = c.outputSince else { return nil }
      since = input.isBefore(output) ? output : input
    }
    let sustain = max(app.startSustain, service?.startSustain ?? 0)
    return now.timeIntervalSince(since) >= sustain ? since : nil
  }

  // MARK: Live calls

  private func updateSessions(_ world: CallWorld, now: Date) {
    for key in sessions.keys.sorted() {
      guard var s = sessions[key], s.state == .inCall else { continue }
      let presence = world.audio[s.app.bundleId]
      // A browser makes sound for many reasons (any tab playing); only its microphone being
      // open says the call is still going. Muting keeps the capture open, so it never ends one.
      let isBrowser = s.app.kind == .browser
      let alive = isBrowser ? presence?.input == true : (presence?.input == true || presence?.output == true)
      if alive {
        s.lastActive = now
      } else if let last = s.lastActive, now.timeIntervalSince(last) >= (isBrowser ? timing.browserEndGrace : timing.endGrace) {
        s.state = .ended
        s.actions = [.open]
      }
      // The call's tab is gone (closed, or it left the call for another page): over, even if
      // some other tab keeps the microphone busy.
      if isBrowser, !s.state.isExit, let info = world.windows[s.app.bundleId], info.tabsRead {
        if info.service?.name == s.serviceName {
          s.serviceMissingSince = nil
        } else {
          if s.serviceMissingSince == nil { s.serviceMissingSince = now }
          if let missing = s.serviceMissingSince, now.timeIntervalSince(missing) >= timing.browserEndGrace {
            s.state = .ended
            s.actions = [.open]
          }
        }
      }
      sessions[key] = s
    }
  }

  /// A call from audio alone: nothing announced it, so the mic itself is the event.
  private func startSessions(_ world: CallWorld, now: Date) {
    for (key, presence) in world.audio {
      let app = presence.app
      let service = world.windows[key]?.service
      // A browser only counts once a tab says which call service is open.
      if app.kind == .browser && service == nil { continue }
      // One that just ended still counts this tick: its event has to go out before another
      // call takes its place (the next tick starts it, with a fresh clock).
      if sessions.values.contains(where: { $0.app.bundleId == key }) { continue }
      guard let since = sustainedSince(key, app: app, service: service, now: now) else { continue }
      var s = Session(id: nextId(app), createdAt: now, app: app, state: .inCall, serviceName: service?.name, title: world.windows[key]?.title)
      s.connectedAt = since
      s.lastActive = now
      sessions[key] = s
    }
  }

  // MARK: Emission

  private func emit(_ s: inout Session) -> CallUpdate? {
    let update = CallUpdate(
      id: s.id,
      state: s.state,
      app: s.app,
      serviceName: s.serviceName,
      title: s.title,
      isVideo: s.isVideo,
      connectedAt: s.connectedAt,
      actions: s.actions
    )
    guard update != s.emitted else { return nil }
    s.emitted = update
    return update
  }

  private func nextId(_ app: CallApp) -> String {
    counter += 1
    return "\(app.bundleId)#\(counter)"
  }
}

private extension Date {
  /// Date's own `<` and `>=` are avoided on purpose: on the macOS 27 beta this was
  /// built against, Foundation's `Date.>=` is missing from the runtime and calling
  /// it crashes. Comparing the underlying interval is equivalent and always safe.
  func isBefore(_ other: Date) -> Bool {
    timeIntervalSinceReferenceDate < other.timeIntervalSinceReferenceDate
  }
}
