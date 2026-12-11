import Foundation

// Phase 6 call detection, the PURE half: which apps and services count as a call
// app, how a window title or a notification banner is read, and what each phrase
// means. Nothing here touches CoreAudio, Accessibility or Flutter, so all of it is
// unit-tested (RunnerTests/CallDetectionTests.swift). The plumbing that feeds it
// lives in CallActivityChannel.swift; the session state machine is in
// CallSessionTracker.swift.

// MARK: - Apps

enum CallAppKind: Equatable {
  /// A native app (or Electron app) that is itself the call client.
  case native
  /// A browser or a PWA host: its mic use only counts once a window title says
  /// which call service is open (never guessed).
  case browser
}

struct CallApp: Equatable {
  let bundleId: String
  let name: String
  let kind: CallAppKind
  /// How the app names itself in banners and window titles (lower-cased match).
  let aliases: [String]
  /// How long the mic has to stay open before it counts as a call. Apps that also
  /// record voice notes need longer.
  let startSustain: TimeInterval
  /// Messaging apps record voice notes with the mic alone; a real call also has
  /// audio coming back, so for these both input and output must be running.
  let requiresOutput: Bool

  init(
    bundleId: String,
    name: String,
    kind: CallAppKind = .native,
    aliases: [String]? = nil,
    startSustain: TimeInterval = 1.5,
    requiresOutput: Bool = false
  ) {
    self.bundleId = bundleId
    self.name = name
    self.kind = kind
    self.aliases = (aliases ?? [name]).map { $0.lowercased() }
    self.startSustain = startSustain
    self.requiresOutput = requiresOutput
  }
}

enum CallAppCatalog {
  static let faceTimeBundleId = "com.apple.FaceTime"
  static let safariBundleId = "com.apple.Safari"

  static let apps: [CallApp] = [
    CallApp(bundleId: faceTimeBundleId, name: "FaceTime", aliases: ["FaceTime"]),
    CallApp(bundleId: "us.zoom.xos", name: "Zoom", aliases: ["zoom.us", "Zoom"]),
    CallApp(bundleId: "com.microsoft.teams2", name: "Microsoft Teams", aliases: ["Microsoft Teams", "Teams"]),
    CallApp(bundleId: "com.microsoft.teams", name: "Microsoft Teams", aliases: ["Microsoft Teams", "Teams"]),
    CallApp(bundleId: "com.hnc.Discord", name: "Discord", aliases: ["Discord"]),
    CallApp(bundleId: "com.tinyspeck.slackmacgap", name: "Slack", aliases: ["Slack"], startSustain: 3.0, requiresOutput: true),
    CallApp(bundleId: "net.whatsapp.WhatsApp", name: "WhatsApp", aliases: ["WhatsApp"], startSustain: 4.0, requiresOutput: true),
    CallApp(bundleId: "ru.keepcoder.Telegram", name: "Telegram", aliases: ["Telegram"], startSustain: 4.0, requiresOutput: true),
    CallApp(bundleId: "com.tdesktop.Telegram", name: "Telegram", aliases: ["Telegram"], startSustain: 4.0, requiresOutput: true),
    CallApp(bundleId: "com.skype.skype", name: "Skype", aliases: ["Skype"]),
    CallApp(bundleId: "org.whispersystems.signal-desktop", name: "Signal", aliases: ["Signal"], startSustain: 4.0, requiresOutput: true),
    CallApp(bundleId: "Cisco-Systems.Spark", name: "Webex", aliases: ["Webex"]),
    CallApp(bundleId: "com.cisco.webexmeetingsapp", name: "Webex", aliases: ["Webex"]),
    CallApp(bundleId: "com.webex.meetingmanager", name: "Webex", aliases: ["Webex"]),
    // Browsers.
    CallApp(bundleId: "com.google.Chrome", name: "Google Chrome", kind: .browser, aliases: ["Google Chrome", "Chrome"]),
    CallApp(bundleId: "com.google.Chrome.canary", name: "Google Chrome Canary", kind: .browser, aliases: ["Google Chrome Canary"]),
    CallApp(bundleId: "com.brave.Browser", name: "Brave Browser", kind: .browser, aliases: ["Brave Browser", "Brave"]),
    CallApp(bundleId: "com.microsoft.edgemac", name: "Microsoft Edge", kind: .browser, aliases: ["Microsoft Edge", "Edge"]),
    CallApp(bundleId: "company.thebrowser.Browser", name: "Arc", kind: .browser, aliases: ["Arc"]),
    CallApp(bundleId: safariBundleId, name: "Safari", kind: .browser, aliases: ["Safari"]),
    CallApp(bundleId: "org.mozilla.firefox", name: "Firefox", kind: .browser, aliases: ["Firefox", "Mozilla Firefox"]),
    CallApp(bundleId: "com.vivaldi.Vivaldi", name: "Vivaldi", kind: .browser, aliases: ["Vivaldi"]),
    CallApp(bundleId: "com.operasoftware.Opera", name: "Opera", kind: .browser, aliases: ["Opera"]),
  ]

  /// Chromium PWAs ("Install as app") are their own app with their own bundle id,
  /// all sharing one of these prefixes. They are browsers for detection purposes.
  private static let pwaPrefixes = [
    "com.google.Chrome.app.", "com.brave.Browser.app.", "com.microsoft.edgemac.app.", "company.thebrowser.Browser.app.",
  ]

  /// Audio processes that are not the app itself but do its audio.
  /// FaceTime's media runs in a system daemon; WebKit's runs in a shared GPU
  /// process (which serves Safari and any other WebKit client; the window-title
  /// gate keeps this from ever guessing).
  private static let proxies: [String: String] = [
    "com.apple.avconferenced": faceTimeBundleId,
    "com.apple.WebKit.GPU": safariBundleId,
    "com.apple.WebKit.WebContent": safariBundleId,
  ]

  static func app(withBundleId id: String) -> CallApp? {
    if let known = apps.first(where: { $0.bundleId == id }) { return known }
    if pwaPrefixes.contains(where: { id.hasPrefix($0) }) {
      return CallApp(bundleId: id, name: "Web app", kind: .browser, aliases: [])
    }
    return nil
  }

  /// What a CoreAudio process object's bundle id means. Browser helpers carry the
  /// browser's id plus ".helper", ".helper.plugin", ".helper.renderer"...; strip
  /// that and look the browser up. Returns nil for anything that is not a call app.
  static func resolve(audioBundleId raw: String) -> CallApp? {
    let id = raw.trimmingCharacters(in: .whitespaces)
    if id.isEmpty { return nil }
    if let proxy = proxies[id] { return app(withBundleId: proxy) }
    if let direct = app(withBundleId: id) { return direct }
    if let range = id.range(of: ".helper", options: .caseInsensitive) {
      return app(withBundleId: String(id[id.startIndex..<range.lowerBound]))
    }
    return nil
  }

  /// "/Applications/Brave Browser.app/Contents/Frameworks/.../Brave Browser Helper.app/Contents/MacOS/..."
  /// -> "/Applications/Brave Browser.app". The first `.app` component is the
  /// outermost app, which is the one the user knows. Nil when the path is not
  /// inside any app.
  static func outermostAppPath(fromExecutablePath path: String) -> String? {
    if let range = path.range(of: ".app/") { return String(path[..<range.lowerBound]) + ".app" }
    if path.hasSuffix(".app") { return path }
    return nil
  }

  /// A banner or window text names an app in whatever words it likes.
  static func app(mentionedIn texts: [String]) -> CallApp? {
    for text in texts {
      let lower = text.lowercased()
      for app in apps where app.kind == .native {
        for alias in app.aliases where containsWord(lower, alias) { return app }
      }
    }
    return nil
  }

  static func containsWord(_ haystack: String, _ needle: String) -> Bool {
    guard !needle.isEmpty else { return false }
    var searchRange = haystack.startIndex..<haystack.endIndex
    while let found = haystack.range(of: needle, range: searchRange) {
      let before = found.lowerBound == haystack.startIndex ? nil : haystack[haystack.index(before: found.lowerBound)]
      let after = found.upperBound == haystack.endIndex ? nil : haystack[found.upperBound]
      let boundaryBefore = before.map { !$0.isLetter && !$0.isNumber } ?? true
      let boundaryAfter = after.map { !$0.isLetter && !$0.isNumber } ?? true
      if boundaryBefore && boundaryAfter { return true }
      searchRange = found.upperBound..<haystack.endIndex
    }
    return false
  }
}

// MARK: - Services (what a browser tab or PWA is)

struct CallService: Equatable {
  let name: String
  let startSustain: TimeInterval
  let requiresOutput: Bool
}

enum CallServiceMatcher {
  private struct Rule {
    let service: CallService
    /// Any of these in the lower-cased title is a match.
    let contains: [String]
    /// Any of these as a prefix of the lower-cased title is a match.
    let prefixes: [String]
  }

  private static let rules: [Rule] = [
    Rule(
      service: CallService(name: "Google Meet", startSustain: 1.5, requiresOutput: false),
      contains: ["meet.google.com", "google meet"],
      prefixes: ["meet –", "meet -", "meet —", "meet |"]
    ),
    Rule(
      service: CallService(name: "Zoom", startSustain: 1.5, requiresOutput: false),
      contains: ["zoom meeting", "zoom.us", "- zoom", "| zoom"],
      prefixes: []
    ),
    Rule(
      service: CallService(name: "Microsoft Teams", startSustain: 1.5, requiresOutput: false),
      contains: ["| microsoft teams", "- microsoft teams", "teams.microsoft.com", "teams.live.com"],
      prefixes: ["microsoft teams"]
    ),
    Rule(
      service: CallService(name: "WhatsApp", startSustain: 4.0, requiresOutput: true),
      contains: ["whatsapp"],
      prefixes: []
    ),
    Rule(
      service: CallService(name: "Discord", startSustain: 1.5, requiresOutput: false),
      contains: ["discord"],
      prefixes: []
    ),
    Rule(
      service: CallService(name: "Slack", startSustain: 3.0, requiresOutput: true),
      contains: ["huddle", "| slack", "- slack"],
      prefixes: ["slack"]
    ),
    Rule(
      service: CallService(name: "Telegram", startSustain: 4.0, requiresOutput: true),
      contains: ["telegram"],
      prefixes: []
    ),
    Rule(service: CallService(name: "Whereby", startSustain: 1.5, requiresOutput: false), contains: ["whereby"], prefixes: []),
    Rule(service: CallService(name: "Jitsi Meet", startSustain: 1.5, requiresOutput: false), contains: ["jitsi"], prefixes: []),
    Rule(
      service: CallService(name: "Webex", startSustain: 1.5, requiresOutput: false),
      contains: ["webex"],
      prefixes: []
    ),
    Rule(
      service: CallService(name: "FaceTime", startSustain: 1.5, requiresOutput: false),
      contains: ["facetime.apple.com"],
      prefixes: []
    ),
  ]

  /// The call service any of these window titles belongs to, with that window's
  /// title. The first title that matches wins, in the order given (the browser's
  /// own window order), so the front window is checked first.
  static func service(forTitles titles: [String]) -> (service: CallService, title: String)? {
    for title in titles {
      let lower = title.lowercased()
      for rule in rules {
        if rule.prefixes.contains(where: { lower.hasPrefix($0) }) || rule.contains.contains(where: { lower.contains($0) }) {
          return (rule.service, title)
        }
      }
    }
    return nil
  }
}

// MARK: - Titles

enum CallTitleCleaner {
  private static let separators: [String] = [" - ", " – ", " — ", " | "]
  private static let noise: Set<String> = [
    "meet", "meeting", "audio playing", "camera recording", "microphone recording", "zoom meeting", "zoom workplace",
    "zoom", "huddle", "voice connected", "video connected", "now sharing", "people", "chat",
  ]

  /// The meeting or caller name inside a window title, or nil when the title only
  /// names the app, the browser or the service. "Meet – abc-defg-hij - Google Chrome" -> "abc-defg-hij";
  /// "Product Review | Microsoft Teams" -> "Product Review"; "Zoom Meeting" -> nil.
  static func clean(_ title: String, app: CallApp, serviceName: String?) -> String? {
    var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
    // A leading unread count: "(3) WhatsApp".
    if text.hasPrefix("("), let close = text.firstIndex(of: ")"), text[text.index(after: text.startIndex)..<close].allSatisfy(\.isNumber) {
      text = String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
    }
    var segments = [text]
    for separator in separators {
      segments = segments.flatMap { $0.components(separatedBy: separator) }
    }
    let known = Set(
      (app.aliases + [app.name.lowercased(), serviceName?.lowercased()].compactMap { $0 }
        + CallAppCatalog.apps.flatMap(\.aliases)).map { $0.lowercased() }
    )
    for segment in segments {
      let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
      let lower = trimmed.lowercased()
      if trimmed.isEmpty || known.contains(lower) || noise.contains(lower) { continue }
      return trimmed
    }
    return nil
  }
}

// MARK: - Waiting rooms and outgoing rings (window text)

enum CallWindowPhase: Equatable {
  case idle
  /// Locked meeting or waiting room.
  case waiting
  /// The user is calling and it is ringing.
  case outgoing
}

enum CallPhrases {
  /// Best effort and the most fragile part of detection: apps word these however
  /// they like, and localized UIs will not match. A miss only means no pill.
  private static let waiting: [String] = [
    "waiting room", "host will let you in", "let you in soon", "asking to join", "asking to be let in",
    "waiting for the host", "waiting for host", "waiting to be admitted", "waiting for someone to let you in",
    "someone in the meeting should let you in", "waiting for the organizer", "you're in the lobby", "you are in the lobby",
  ]

  /// Matched on the whole text (not a substring): "Calling" appears in plenty of UI.
  private static let outgoing: Set<String> = ["calling", "calling…", "calling...", "ringing", "ringing…", "ringing..."]

  static func phase(forTexts texts: [String]) -> CallWindowPhase {
    var result: CallWindowPhase = .idle
    for raw in texts {
      let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if waiting.contains(where: { lower.contains($0) }) { return .waiting }
      if outgoing.contains(lower) { result = .outgoing }
    }
    return result
  }
}

// MARK: - Incoming call banners

struct IncomingBanner: Equatable {
  let app: CallApp
  let caller: String?
  let isVideo: Bool
  let canAccept: Bool
  let canDecline: Bool
}

enum CallBannerParser {
  private static let incomingPhrases: [String] = [
    "incoming call", "incoming video call", "incoming voice call", "incoming audio call", "incoming facetime",
    "is calling", "calling you", "call from", "wants to facetime", "facetime audio", "facetime video", "is video calling",
  ]
  private static let notIncomingPhrases: [String] = [
    "missed call", "missed facetime", "missed video call", "missed voice call", "call ended", "declined", "voicemail",
    "you missed",
  ]
  private static let acceptNames: [String] = ["accept", "answer"]
  private static let declineNames: [String] = ["decline", "reject", "hang up"]

  /// "Name:Accept\nTarget:0x0\nSelector:(null)" -> "Accept"; plain names pass through.
  static func displayName(ofAction name: String) -> String {
    guard name.hasPrefix("Name:") else { return name }
    return String(name.dropFirst("Name:".count).prefix { $0 != "\n" })
  }

  static func isAccept(_ actionName: String) -> Bool {
    let lower = displayName(ofAction: actionName).lowercased()
    return acceptNames.contains(where: { lower == $0 || lower.hasPrefix($0 + " ") })
  }

  static func isDecline(_ actionName: String) -> Bool {
    let lower = displayName(ofAction: actionName).lowercased()
    return declineNames.contains(where: { lower == $0 || lower.hasPrefix($0 + " ") })
  }

  /// Reads one notification banner (every text in it plus its action names). Nil
  /// unless it is an incoming call from a known call app.
  static func parse(texts rawTexts: [String], actionNames: [String]) -> IncomingBanner? {
    var texts: [String] = []
    for raw in rawTexts {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty, !texts.contains(trimmed) { texts.append(trimmed) }
    }
    guard !texts.isEmpty, let app = CallAppCatalog.app(mentionedIn: texts) else { return nil }
    let joined = texts.joined(separator: "\n").lowercased()
    if notIncomingPhrases.contains(where: { joined.contains($0) }) { return nil }
    guard incomingPhrases.contains(where: { joined.contains($0) }) else { return nil }

    let video = joined.contains("video")
    return IncomingBanner(
      app: app,
      caller: caller(in: texts, app: app),
      isVideo: video,
      canAccept: actionNames.contains(where: isAccept),
      canDecline: actionNames.contains(where: isDecline)
    )
  }

  private static func caller(in texts: [String], app: CallApp) -> String? {
    // "Aarav Mehta is calling", "Aarav Mehta is calling you on WhatsApp"
    for text in texts {
      if let name = capture(text, #"(?i)^(.+?)\s+(?:is|is video|is voice)\s+calling"#) { return name }
      if let name = capture(text, #"(?i)^(.+?)\s+wants to FaceTime"#) { return name }
      if let name = capture(text, #"(?i)call from\s+(.+)$"#) { return name }
    }
    // Otherwise the first line that is neither the app's name nor call boilerplate
    // ("FaceTime" / "Aarav Mehta" / "FaceTime Audio").
    let boilerplate = incomingPhrases + app.aliases + ["incoming", "facetime audio", "facetime video", "audio", "video"]
    for text in texts {
      let lower = text.lowercased()
      if boilerplate.contains(where: { lower == $0 }) { continue }
      if incomingPhrases.contains(where: { lower.contains($0) }) { continue }
      if text.count > 60 { continue }
      return text
    }
    return nil
  }

  private static func capture(_ text: String, _ pattern: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
      let captured = Range(match.range(at: 1), in: text)
    else { return nil }
    let name = String(text[captured]).trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? nil : name
  }
}
