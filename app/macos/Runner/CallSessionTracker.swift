import Foundation

// The session state machine of Phase 6 call detection. Pure: it is fed snapshots of
// what the world looks like (which call apps have audio running, which incoming-call
// banners are on screen, what window text says) plus a clock, and answers with the
// events to send to Dart. No CoreAudio, no Accessibility, no timers of its own.

/// The pill's call states, spelled exactly as the Dart side's CallState enum.
enum CallSessionState: String {
  case incoming, outgoing, waiting, connected, inCall, ended, missed, declined

  var isExit: Bool { self == .ended || self == .missed || self == .declined }
}

/// Spelled exactly as the Dart side's CallAction enum.
enum CallActionName: String {
  case open, accept, decline, leave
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
  /// What the app's windows say (key: bundle id): the call service a browser window
  /// belongs to, a cleaned title, and any waiting-room or ringing text.
  var windows: [String: WindowInfo] = [:]
  /// Incoming-call banners currently on screen.
  var banners: [IncomingBanner] = []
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
    var phase: CallWindowPhase
  }
}

final class CallSessionTracker {
  struct Timing {
    /// How long both input and output must be off before a call is over, so
    /// muting (input off, output still on) never ends one and a hiccup does not.
    var endGrace: TimeInterval = 6.0
    /// A banner has to be gone this long before the ring counts as over.
    var bannerGone: TimeInterval = 1.0
    /// After the ring ends, nothing connecting within this long means it was missed.
    var missedGrace: TimeInterval = 3.0
    /// The same, when the user pressed Accept from the island.
    var answeredGrace: TimeInterval = 6.0
    /// A waiting-room or ringing text has to hold this long before it is believed.
    var phaseConfirm: TimeInterval = 1.0
    /// ...and has to be gone this long before the wait is over.
    var phaseGone: TimeInterval = 2.0
    /// Pressing Decline counts for this long after the ring ends.
    var declineWindow: TimeInterval = 10.0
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
    var bannerMissingSince: Date?
    var ringEndedAt: Date?
    var declinePressedAt: Date?
    var acceptPressedAt: Date?
    var phaseMissingSince: Date?
    var emitted: CallUpdate?
  }

  private struct Candidate {
    var inputSince: Date?
    var outputSince: Date?
  }

  private struct PhaseCandidate {
    var phase: CallWindowPhase
    var since: Date
  }

  private var sessions: [String: Session] = [:]  // by session key
  private var candidates: [String: Candidate] = [:]  // by app bundle id
  private var phaseCandidates: [String: PhaseCandidate] = [:]
  private var counter = 0

  var hasSessions: Bool { !sessions.isEmpty }

  /// How often to call [update] with the last world while nothing else changes:
  /// quickly while something is deciding (a sustain, a ring, a wait), slowly while
  /// calls are simply live, not at all when there is nothing to watch.
  var clockInterval: TimeInterval? {
    let live = Set(sessions.values.filter { $0.state == .connected || $0.state == .inCall }.map(\.app.bundleId))
    let deciding =
      !phaseCandidates.isEmpty
      || candidates.contains { !live.contains($0.key) && ($0.value.inputSince != nil || $0.value.outputSince != nil) }
      || sessions.values.contains { $0.state != .connected && $0.state != .inCall }
    if deciding { return 0.5 }
    return sessions.isEmpty ? nil : 1.0
  }

  /// The session id and app of everything live, for the control channel.
  func liveSession(id: String) -> (app: CallApp, state: CallSessionState, title: String?)? {
    guard let s = sessions.values.first(where: { $0.id == id }) else { return nil }
    return (s.app, s.state, s.title)
  }

  /// The user pressed Decline or Accept from the island.
  func markPressed(id: String, action: CallActionName, now: Date) {
    guard let key = sessions.first(where: { $0.value.id == id })?.key else { return }
    switch action {
    case .decline: sessions[key]?.declinePressedAt = now
    case .accept: sessions[key]?.acceptPressedAt = now
    default: break
    }
  }

  // MARK: Update

  func update(_ world: CallWorld, now: Date) -> [CallUpdate] {
    var out: [CallUpdate] = []

    trackCandidates(world, now: now)
    updateAudioSessions(world, now: now)
    updateRingSessions(world, now: now, out: &out)
    updatePhaseSessions(world, now: now, out: &out)
    startAudioSessions(world, now: now)

    // Video, titles, and the diff against what was last sent.
    for key in sessions.keys.sorted() {
      guard var s = sessions[key] else { continue }
      let info = world.windows[s.app.bundleId]
      if s.state == .connected || s.state == .inCall || s.state == .waiting || s.state == .outgoing {
        if world.cameraInUse { s.isVideo = true }
        if let service = info?.service, s.serviceName == nil || s.serviceName != service.name { s.serviceName = service.name }
        if s.title == nil, let title = info?.title { s.title = title }
      }
      sessions[key] = s
      if let update = emit(&s) { out.append(update) }
      sessions[key] = s
    }

    // Exits go out once, then the session is forgotten.
    for key in sessions.keys.sorted() where sessions[key]?.state.isExit == true { sessions[key] = nil }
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

  private func updateAudioSessions(_ world: CallWorld, now: Date) {
    for key in sessions.keys.sorted() {
      guard var s = sessions[key], s.state == .connected || s.state == .inCall else { continue }
      let presence = world.audio[s.app.bundleId]
      if presence?.input == true || presence?.output == true {
        s.lastActive = now
      } else if let last = s.lastActive, now.timeIntervalSince(last) >= timing.endGrace {
        s.state = .ended
        s.actions = [.open]
      }
      sessions[key] = s
    }
  }

  /// A call from audio alone: nothing announced it, so the mic itself is the event.
  private func startAudioSessions(_ world: CallWorld, now: Date) {
    for (key, presence) in world.audio {
      let app = presence.app
      let service = world.windows[key]?.service
      // A browser only counts once a window says which call service is open.
      if app.kind == .browser && service == nil { continue }
      // Already has a call (or a ring/wait that answering will turn into one).
      if sessions.values.contains(where: { $0.app.bundleId == key && $0.state != .ended }) { continue }
      guard let since = sustainedSince(key, app: app, service: service, now: now) else { continue }
      var s = Session(id: nextId(app), createdAt: now, app: app, state: .inCall, serviceName: service?.name, title: world.windows[key]?.title)
      s.connectedAt = since
      s.lastActive = now
      sessions[key] = s
    }
  }

  // MARK: Incoming rings

  private func updateRingSessions(_ world: CallWorld, now: Date, out: inout [CallUpdate]) {
    // A banner nobody is tracking yet starts a ring.
    for banner in world.banners {
      let ringKey = "ring:" + banner.app.bundleId
      if var existing = sessions[ringKey], existing.state == .incoming {
        existing.bannerMissingSince = nil
        existing.ringEndedAt = nil
        if let caller = banner.caller { existing.title = caller }
        existing.actions = actions(for: banner)
        existing.isVideo = existing.isVideo || banner.isVideo
        sessions[ringKey] = existing
      } else if sessions[ringKey] == nil {
        var s = Session(id: nextId(banner.app), createdAt: now, app: banner.app, state: .incoming, title: banner.caller)
        s.isVideo = banner.isVideo
        s.actions = actions(for: banner)
        sessions[ringKey] = s
      }
    }

    for key in sessions.keys.sorted() where key.hasPrefix("ring:") {
      guard var s = sessions[key], s.state == .incoming else { continue }
      let appKey = s.app.bundleId
      let bannerVisible = world.banners.contains { $0.app.bundleId == appKey }
      if !bannerVisible {
        if s.bannerMissingSince == nil { s.bannerMissingSince = now }
        if s.ringEndedAt == nil, let missing = s.bannerMissingSince, now.timeIntervalSince(missing) >= timing.bannerGone {
          s.ringEndedAt = missing
        }
      }
      let service = world.windows[appKey]?.service
      // Answered: the app's audio is now live, banner or not.
      if let since = sustainedSince(appKey, app: s.app, service: service, now: now), !since.isBefore(s.createdAt) {
        s.state = .connected
        s.connectedAt = since
        s.actions = [.open]
        s.lastActive = now
        // The ring becomes the app's call; a call it replaces is over.
        if var old = sessions[appKey], !old.state.isExit {
          old.state = .ended
          old.actions = [.open]
          sessions[appKey] = old
          if let update = emit(&old) { out.append(update) }
          sessions[appKey] = nil
        }
        sessions[key] = nil
        sessions[appKey] = s
        continue
      }
      if let ended = s.ringEndedAt {
        let declined = s.declinePressedAt.map { abs(ended.timeIntervalSince($0)) <= timing.declineWindow } ?? false
        if declined {
          s.state = .declined
          s.actions = []
        } else {
          let audioStarting = candidates[appKey]?.inputSince != nil
          let grace = s.acceptPressedAt != nil ? timing.answeredGrace : timing.missedGrace
          let waited = now.timeIntervalSince(ended)
          if waited >= grace && !(audioStarting && waited < grace + timing.missedGrace) {
            s.state = s.acceptPressedAt != nil ? .ended : .missed
            s.actions = []
          }
        }
      }
      sessions[key] = s
    }
  }

  private func actions(for banner: IncomingBanner) -> [CallActionName] {
    var list: [CallActionName] = [.open]
    if banner.canAccept { list.append(.accept) }
    if banner.canDecline { list.append(.decline) }
    return list
  }

  // MARK: Waiting rooms and outgoing rings

  private func updatePhaseSessions(_ world: CallWorld, now: Date, out: inout [CallUpdate]) {
    for (key, info) in world.windows {
      let blocked = sessions.values.contains { $0.app.bundleId == key && ($0.state == .connected || $0.state == .inCall || $0.state == .incoming) }
      guard !blocked, info.phase != .idle, let app = world.audio[key]?.app ?? phaseApp(key, world: world) else {
        phaseCandidates[key] = nil
        continue
      }
      let wanted: CallSessionState = info.phase == .waiting ? .waiting : .outgoing
      if var s = sessions[key], s.state == .waiting || s.state == .outgoing {
        s.phaseMissingSince = nil
        s.state = wanted
        sessions[key] = s
        continue
      }
      if let candidate = phaseCandidates[key], candidate.phase == info.phase {
        if now.timeIntervalSince(candidate.since) >= timing.phaseConfirm, sessions[key] == nil {
          var s = Session(id: nextId(app), createdAt: now, app: app, state: wanted, serviceName: info.service?.name, title: info.title)
          s.actions = [.open]
          sessions[key] = s
          phaseCandidates[key] = nil
        }
      } else {
        phaseCandidates[key] = PhaseCandidate(phase: info.phase, since: now)
      }
    }
    for key in phaseCandidates.keys where world.windows[key]?.phase ?? CallWindowPhase.idle == .idle { phaseCandidates[key] = nil }

    // A wait or a ring that went away without the call connecting is over.
    for key in sessions.keys.sorted() {
      guard var s = sessions[key], s.state == .waiting || s.state == .outgoing else { continue }
      let phase = world.windows[s.app.bundleId]?.phase ?? CallWindowPhase.idle
      let service = world.windows[s.app.bundleId]?.service
      let sustained = sustainedSince(s.app.bundleId, app: s.app, service: service, now: now)
      // Audio that starts after the wait began is the answer. A lobby that already
      // has a live mic preview never "starts", so there the wait text going away
      // while audio is live is what means "let in".
      if let since = sustained, !since.isBefore(s.createdAt) || phase == .idle {
        s.state = .connected
        s.connectedAt = since.isBefore(s.createdAt) ? s.createdAt : since
        s.lastActive = now
        s.actions = [.open]
        sessions[key] = s
        continue
      }
      if phase == .idle {
        if s.phaseMissingSince == nil { s.phaseMissingSince = now }
        if let missing = s.phaseMissingSince, now.timeIntervalSince(missing) >= timing.phaseGone {
          s.state = .ended
          s.actions = []
        }
      } else {
        s.phaseMissingSince = nil
      }
      sessions[key] = s
    }
  }

  private func phaseApp(_ key: String, world: CallWorld) -> CallApp? {
    CallAppCatalog.app(withBundleId: key)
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
