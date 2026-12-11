import XCTest

#if canImport(islandia)
  @testable import islandia
#else
  @testable import CallPure
#endif

// Phase 6 call detection: the pure half (catalog, service/phrase/banner matching,
// and the session state machine). The CoreAudio / Accessibility plumbing around it
// cannot run in a unit test; see CallActivityChannel.swift.

final class CallCatalogTests: XCTestCase {
  func testAudioBundleIdsResolveToTheirApp() {
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "us.zoom.xos")?.name, "Zoom")
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.hnc.Discord")?.name, "Discord")
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "net.whatsapp.WhatsApp")?.name, "WhatsApp")
  }

  func testBrowserHelpersResolveToTheBrowser() {
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.google.Chrome.helper")?.bundleId, "com.google.Chrome")
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.brave.Browser.helper.plugin")?.bundleId, "com.brave.Browser")
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.microsoft.edgemac.helper.renderer")?.kind, .browser)
  }

  func testSystemProxiesResolveToTheirApp() {
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.apple.avconferenced")?.bundleId, "com.apple.FaceTime")
    XCTAssertEqual(CallAppCatalog.resolve(audioBundleId: "com.apple.WebKit.GPU")?.bundleId, "com.apple.Safari")
  }

  func testPwaIsABrowser() {
    let pwa = CallAppCatalog.resolve(audioBundleId: "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan")
    XCTAssertEqual(pwa?.kind, .browser)
  }

  func testNonCallAppsAreIgnored() {
    XCTAssertNil(CallAppCatalog.resolve(audioBundleId: "com.spotify.client"))
    XCTAssertNil(CallAppCatalog.resolve(audioBundleId: "com.apple.mediaremoted"))
    XCTAssertNil(CallAppCatalog.resolve(audioBundleId: ""))
  }

  func testOutermostAppPathTakesTheFirstApp() {
    let helper =
      "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/1/Helpers/Brave Browser Helper.app/Contents/MacOS/Brave Browser Helper"
    XCTAssertEqual(CallAppCatalog.outermostAppPath(fromExecutablePath: helper), "/Applications/Brave Browser.app")
    XCTAssertEqual(CallAppCatalog.outermostAppPath(fromExecutablePath: "/Applications/Zoom.app"), "/Applications/Zoom.app")
    XCTAssertNil(CallAppCatalog.outermostAppPath(fromExecutablePath: "/usr/bin/afplay"))
  }

  func testAppNamesInTextMatchOnWholeWords() {
    XCTAssertEqual(CallAppCatalog.app(mentionedIn: ["zoom.us"])?.bundleId, "us.zoom.xos")
    XCTAssertEqual(CallAppCatalog.app(mentionedIn: ["Microsoft Teams"])?.name, "Microsoft Teams")
    XCTAssertNil(CallAppCatalog.app(mentionedIn: ["Zoomable photos"]))
    XCTAssertNil(CallAppCatalog.app(mentionedIn: ["Weather"]))
  }
}

final class CallServiceTests: XCTestCase {
  func testServiceFromTitle() {
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["Meet – abc-defg-hij - Google Chrome"])?.service.name, "Google Meet")
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["(2) WhatsApp"])?.service.name, "WhatsApp")
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["Product Review | Microsoft Teams"])?.service.name, "Microsoft Teams")
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["Standup huddle - Slack"])?.service.name, "Slack")
  }

  func testPlainPagesAreNotCalls() {
    XCTAssertNil(CallServiceMatcher.service(forTitles: ["Inbox (4) - Gmail", "Stack Overflow", "Meeting notes - Google Docs"]))
  }

  func testFrontWindowWins() {
    let match = CallServiceMatcher.service(forTitles: ["Notes", "Meet – abc - Brave", "WhatsApp"])
    XCTAssertEqual(match?.service.name, "Google Meet")
    XCTAssertEqual(match?.title, "Meet – abc - Brave")
  }

  func testMessagingServicesNeedLongerSustainAndOutput() {
    let whatsapp = CallServiceMatcher.service(forTitles: ["WhatsApp"])?.service
    XCTAssertEqual(whatsapp?.requiresOutput, true)
    XCTAssertGreaterThanOrEqual(whatsapp?.startSustain ?? 0, 4)
  }
}

final class CallTitleTests: XCTestCase {
  private let chrome = CallAppCatalog.app(withBundleId: "com.google.Chrome")!
  private let zoom = CallAppCatalog.app(withBundleId: "us.zoom.xos")!

  func testTitlesAreStrippedOfAppAndBrowserNames() {
    XCTAssertEqual(CallTitleCleaner.clean("Meet – abc-defg-hij - Google Chrome", app: chrome, serviceName: "Google Meet"), "abc-defg-hij")
    XCTAssertEqual(CallTitleCleaner.clean("Product Review | Microsoft Teams", app: chrome, serviceName: "Microsoft Teams"), "Product Review")
  }

  func testTitlesThatOnlyNameTheAppBecomeNil() {
    XCTAssertNil(CallTitleCleaner.clean("Zoom Meeting", app: zoom, serviceName: nil))
    XCTAssertNil(CallTitleCleaner.clean("(3) WhatsApp", app: chrome, serviceName: "WhatsApp"))
    XCTAssertNil(CallTitleCleaner.clean("Google Chrome", app: chrome, serviceName: nil))
  }
}

final class CallPhraseTests: XCTestCase {
  func testWaitingRoomPhrases() {
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Please wait, the meeting host will let you in soon."]), .waiting)
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Someone in the meeting should let you in soon"]), .waiting)
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Asking to be let in…"]), .waiting)
  }

  func testOutgoingNeedsTheWholeText() {
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Ringing…"]), .outgoing)
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Calling..."]), .outgoing)
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Customer calling list"]), .idle)
  }

  func testOrdinaryTextIsIdle() {
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Mute", "Stop Video", "Share Screen"]), .idle)
    XCTAssertEqual(CallPhrases.phase(forTexts: []), .idle)
  }

  func testAskToJoinIsOnlyAButton() {
    // Before anyone has been asked nothing is waiting yet.
    XCTAssertEqual(CallPhrases.phase(forTexts: ["Ask to join"]), .idle)
  }
}

final class CallBannerTests: XCTestCase {
  private let accept = "Name:Accept\nTarget:0x0\nSelector:(null)"
  private let decline = "Name:Decline\nTarget:0x0\nSelector:(null)"

  func testFaceTimeAudioBanner() {
    let banner = CallBannerParser.parse(texts: ["FaceTime", "Aarav Mehta is calling"], actionNames: [accept, decline])
    XCTAssertEqual(banner?.app.bundleId, "com.apple.FaceTime")
    XCTAssertEqual(banner?.caller, "Aarav Mehta")
    XCTAssertEqual(banner?.isVideo, false)
    XCTAssertEqual(banner?.canAccept, true)
    XCTAssertEqual(banner?.canDecline, true)
  }

  func testFaceTimeBannerWithSubtitle() {
    // The shape of the fake banner used to exercise the reader by hand.
    let banner = CallBannerParser.parse(texts: ["FaceTime", "FaceTime Audio", "Aarav Mehta is calling"], actionNames: [])
    XCTAssertEqual(banner?.caller, "Aarav Mehta")
    XCTAssertEqual(banner?.canAccept, false)
    XCTAssertEqual(banner?.canDecline, false)
  }

  func testCallerFromASeparateLine() {
    let banner = CallBannerParser.parse(texts: ["WhatsApp", "Priya Kapoor", "Incoming video call"], actionNames: [])
    XCTAssertEqual(banner?.app.name, "WhatsApp")
    XCTAssertEqual(banner?.caller, "Priya Kapoor")
    XCTAssertEqual(banner?.isVideo, true)
  }

  func testCallFromPhrase() {
    let banner = CallBannerParser.parse(texts: ["Microsoft Teams", "Incoming call from Rohan Sharma"], actionNames: [])
    XCTAssertEqual(banner?.caller, "Rohan Sharma")
  }

  func testMissedCallsAndOtherBannersAreNotIncoming() {
    XCTAssertNil(CallBannerParser.parse(texts: ["FaceTime", "Missed call from Aarav Mehta"], actionNames: []))
    XCTAssertNil(CallBannerParser.parse(texts: ["Slack", "Aarav Mehta: are you free?"], actionNames: []))
    XCTAssertNil(CallBannerParser.parse(texts: ["Weather", "Rain starting in 10 minutes"], actionNames: []))
    XCTAssertNil(CallBannerParser.parse(texts: [], actionNames: []))
  }

  func testActionNames() {
    XCTAssertTrue(CallBannerParser.isAccept(accept))
    XCTAssertTrue(CallBannerParser.isAccept("Answer"))
    XCTAssertTrue(CallBannerParser.isDecline(decline))
    XCTAssertFalse(CallBannerParser.isDecline("Close"))
    XCTAssertEqual(CallBannerParser.displayName(ofAction: accept), "Accept")
  }
}

// MARK: - The session state machine

final class CallSessionTrackerTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_000_000)
  private var tracker = CallSessionTracker()

  private let zoom = CallAppCatalog.app(withBundleId: "us.zoom.xos")!
  private let whatsapp = CallAppCatalog.app(withBundleId: "net.whatsapp.WhatsApp")!
  private let faceTime = CallAppCatalog.app(withBundleId: "com.apple.FaceTime")!
  private let brave = CallAppCatalog.app(withBundleId: "com.brave.Browser")!
  private let meet = CallService(name: "Google Meet", startSustain: 1.5, requiresOutput: false)

  override func setUp() {
    tracker = CallSessionTracker()
  }

  private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

  private func world(
    audio: [(CallApp, Bool, Bool)] = [],
    windows: [String: CallWorld.WindowInfo] = [:],
    banners: [IncomingBanner] = [],
    camera: Bool = false
  ) -> CallWorld {
    var w = CallWorld()
    for (app, input, output) in audio { w.audio[app.bundleId] = .init(app: app, input: input, output: output) }
    w.windows = windows
    w.banners = banners
    w.cameraInUse = camera
    return w
  }

  private func banner(_ app: CallApp, caller: String? = "Aarav Mehta", video: Bool = false, accept: Bool = true, decline: Bool = true)
    -> IncomingBanner
  {
    IncomingBanner(app: app, caller: caller, isVideo: video, canAccept: accept, canDecline: decline)
  }

  // Audio-only calls

  func testMicNeedsToStayOpenBeforeItIsACall() {
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, false)]), now: at(0)).isEmpty)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, false)]), now: at(1.0)).isEmpty)
    let updates = tracker.update(world(audio: [(zoom, true, false)]), now: at(1.6))
    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates[0].state, .inCall)
    XCTAssertEqual(updates[0].appName, "Zoom")
    XCTAssertEqual(updates[0].connectedAt, at(0))
    XCTAssertEqual(updates[0].actions, [.open])
  }

  func testAMicBlipIsNotACall() {
    _ = tracker.update(world(audio: [(zoom, true, false)]), now: at(0))
    _ = tracker.update(world(audio: [(zoom, true, false)]), now: at(1.0))
    XCTAssertTrue(tracker.update(world(), now: at(1.2)).isEmpty)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, false)]), now: at(2.0)).isEmpty)
    XCTAssertFalse(tracker.hasSessions)
  }

  func testMutingDoesNotEndACall() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    // Muted: input off, the other side still audible.
    for s in stride(from: 3.0, through: 120.0, by: 3.0) {
      XCTAssertTrue(tracker.update(world(audio: [(zoom, false, true)]), now: at(s)).isEmpty)
    }
  }

  func testACallEndsOnlyAfterTheGracePeriod() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    let started = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    let id = started[0].id
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(10))
    XCTAssertTrue(tracker.update(world(), now: at(11)).isEmpty)
    XCTAssertTrue(tracker.update(world(), now: at(15.5)).isEmpty)
    let end = tracker.update(world(), now: at(17.5))
    XCTAssertEqual(end.map(\.state), [.ended])
    XCTAssertEqual(end[0].id, id)
    XCTAssertFalse(tracker.hasSessions)
  }

  func testAMuteFlapDoesNotStartASecondSession() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    let first = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    _ = tracker.update(world(audio: [(zoom, false, false)]), now: at(3))
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)]), now: at(4)).isEmpty)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)]), now: at(9)).isEmpty)
    XCTAssertEqual(first.count, 1)
  }

  func testIdenticalWorldsDoNotRepeatAnEvent() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    XCTAssertEqual(tracker.update(world(audio: [(zoom, true, true)]), now: at(2)).count, 1)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)]), now: at(3)).isEmpty)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)]), now: at(4)).isEmpty)
  }

  func testVoiceNotesInMessagingAppsAreNotCalls() {
    // Recording a voice message: mic only, no audio coming back.
    for s in stride(from: 0.0, through: 20.0, by: 1.0) {
      XCTAssertTrue(tracker.update(world(audio: [(whatsapp, true, false)]), now: at(s)).isEmpty)
    }
  }

  func testAMessagingAppCallNeedsBothDirectionsForAWhile() {
    _ = tracker.update(world(audio: [(whatsapp, true, true)]), now: at(0))
    XCTAssertTrue(tracker.update(world(audio: [(whatsapp, true, true)]), now: at(3)).isEmpty)
    let started = tracker.update(world(audio: [(whatsapp, true, true)]), now: at(4.2))
    XCTAssertEqual(started.map(\.state), [.inCall])
  }

  func testTheCameraMakesItAVideoCall() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    let started = tracker.update(world(audio: [(zoom, true, true)], camera: false), now: at(2))
    XCTAssertEqual(started[0].isVideo, false)
    let later = tracker.update(world(audio: [(zoom, true, true)], camera: true), now: at(5))
    XCTAssertEqual(later.count, 1)
    XCTAssertEqual(later[0].state, .inCall)
    XCTAssertEqual(later[0].id, started[0].id)
    XCTAssertTrue(later[0].isVideo)
  }

  // Browsers

  func testABrowserMicIsIgnoredWithoutAMatchingTab() {
    for s in stride(from: 0.0, through: 10.0, by: 1.0) {
      XCTAssertTrue(tracker.update(world(audio: [(brave, true, true)]), now: at(s)).isEmpty)
    }
  }

  func testABrowserCallNamesTheService() {
    let info = CallWorld.WindowInfo(service: meet, title: "abc-defg-hij", phase: .idle)
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(0))
    let started = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(2))
    XCTAssertEqual(started.count, 1)
    XCTAssertEqual(started[0].appName, "Google Meet")
    XCTAssertEqual(started[0].title, "abc-defg-hij")
  }

  func testSwitchingTabsDoesNotEndABrowserCall() {
    let info = CallWorld.WindowInfo(service: meet, title: "abc-defg-hij", phase: .idle)
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(0))
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(2))
    // The user goes to another tab: the title no longer matches, the mic is still on.
    let other = CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
    for s in stride(from: 3.0, through: 60.0, by: 3.0) {
      XCTAssertTrue(
        tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: other]), now: at(s)).isEmpty
      )
    }
  }

  // Incoming calls

  func testIncomingBannerStartsARingWithItsButtons() {
    let updates = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    XCTAssertEqual(updates.count, 1)
    XCTAssertEqual(updates[0].state, .incoming)
    XCTAssertEqual(updates[0].title, "Aarav Mehta")
    XCTAssertEqual(updates[0].actions, [.open, .accept, .decline])
  }

  func testNoButtonsWhenTheBannerHasNone() {
    let updates = tracker.update(world(banners: [banner(faceTime, accept: false, decline: false)]), now: at(0))
    XCTAssertEqual(updates[0].actions, [.open])
  }

  func testAnsweredRingBecomesTheSameCallConnected() {
    let ring = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    _ = tracker.update(world(banners: [banner(faceTime)]), now: at(3))
    // The user answers at t=4: the audio starts, then the banner goes.
    _ = tracker.update(world(audio: [(faceTime, true, true)], banners: [banner(faceTime)]), now: at(4))
    let connected = tracker.update(world(audio: [(faceTime, true, true)]), now: at(5.7))
    XCTAssertEqual(connected.count, 1)
    XCTAssertEqual(connected[0].id, ring[0].id)
    XCTAssertEqual(connected[0].state, .connected)
    XCTAssertEqual(connected[0].title, "Aarav Mehta")
    XCTAssertEqual(connected[0].connectedAt, at(4))
    XCTAssertEqual(connected[0].actions, [.open])
    // Nothing is reported as missed afterwards.
    for s in stride(from: 6.0, through: 20.0, by: 2.0) {
      XCTAssertTrue(tracker.update(world(audio: [(faceTime, true, true)]), now: at(s)).isEmpty)
    }
  }

  func testDeclinedFromTheIsland() {
    let ring = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    tracker.markPressed(id: ring[0].id, action: .decline, now: at(2))
    XCTAssertTrue(tracker.update(world(), now: at(2.3)).isEmpty)
    let updates = tracker.update(world(), now: at(3.5))
    XCTAssertEqual(updates.map(\.state), [.declined])
    XCTAssertEqual(updates[0].id, ring[0].id)
    XCTAssertFalse(tracker.hasSessions)
  }

  func testARingThatRangOutIsMissed() {
    let ring = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    _ = tracker.update(world(banners: [banner(faceTime)]), now: at(25))
    // The banner goes at t=26; nothing connects.
    XCTAssertTrue(tracker.update(world(), now: at(26)).isEmpty)
    XCTAssertTrue(tracker.update(world(), now: at(27.2)).isEmpty)
    XCTAssertTrue(tracker.update(world(), now: at(28.5)).isEmpty)
    let updates = tracker.update(world(), now: at(29.5))
    XCTAssertEqual(updates.map(\.state), [.missed])
    XCTAssertEqual(updates[0].id, ring[0].id)
  }

  func testABannerThatFlickersDoesNotEndTheRing() {
    _ = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    XCTAssertTrue(tracker.update(world(), now: at(5.0)).isEmpty)
    XCTAssertTrue(tracker.update(world(banners: [banner(faceTime)]), now: at(5.4)).isEmpty)
    XCTAssertTrue(tracker.update(world(), now: at(7.0)).isEmpty)
    XCTAssertTrue(tracker.update(world(banners: [banner(faceTime)]), now: at(7.4)).isEmpty)
    XCTAssertTrue(tracker.update(world(), now: at(15)).isEmpty)  // missing since 15; not over yet
  }

  func testAnsweredOnTheIslandButNeverConnectingEndsNotMisses() {
    let ring = tracker.update(world(banners: [banner(faceTime)]), now: at(0))
    tracker.markPressed(id: ring[0].id, action: .accept, now: at(2))
    _ = tracker.update(world(), now: at(2.2))
    XCTAssertTrue(tracker.update(world(), now: at(6)).isEmpty)
    let updates = tracker.update(world(), now: at(10))
    XCTAssertEqual(updates.map(\.state), [.ended])
  }

  func testACallThatAlreadyWasLiveIsNotAnsweredByARingFromTheSameApp() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    let live = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    // A second call arrives while the first is on: the audio predates the ring.
    let ring = tracker.update(world(audio: [(zoom, true, true)], banners: [banner(zoom, caller: "Rohan Sharma")]), now: at(30))
    XCTAssertEqual(ring.map(\.state), [.incoming])
    XCTAssertNotEqual(ring[0].id, live[0].id)
    XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)], banners: [banner(zoom, caller: "Rohan Sharma")]), now: at(32)).isEmpty)
  }

  // Waiting rooms and outgoing rings

  func testAWaitingRoomMustBeSeenForAMoment() {
    let wait = CallWorld.WindowInfo(service: nil, title: nil, phase: .waiting)
    XCTAssertTrue(tracker.update(world(windows: [zoom.bundleId: wait]), now: at(0)).isEmpty)
    XCTAssertTrue(tracker.update(world(windows: [zoom.bundleId: wait]), now: at(0.5)).isEmpty)
    let updates = tracker.update(world(windows: [zoom.bundleId: wait]), now: at(1.2))
    XCTAssertEqual(updates.map(\.state), [.waiting])
    XCTAssertEqual(updates[0].actions, [.open])
  }

  func testBeingLetInConnectsTheSameSession() {
    let wait = CallWorld.WindowInfo(service: nil, title: nil, phase: .waiting)
    _ = tracker.update(world(windows: [zoom.bundleId: wait]), now: at(0))
    let waiting = tracker.update(world(windows: [zoom.bundleId: wait]), now: at(1.2))
    let idle = CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
    _ = tracker.update(world(audio: [(zoom, true, true)], windows: [zoom.bundleId: idle]), now: at(5))
    let connected = tracker.update(world(audio: [(zoom, true, true)], windows: [zoom.bundleId: idle]), now: at(6.7))
    XCTAssertEqual(connected.map(\.state), [.connected])
    XCTAssertEqual(connected[0].id, waiting[0].id)
  }

  func testALobbyWithALiveMicConnectsWhenTheWaitTextGoes() {
    // The mic was already live in the lobby, so audio never "starts" afterwards.
    let wait = CallWorld.WindowInfo(service: nil, title: nil, phase: .waiting)
    let live = [(zoom, true, true)]
    _ = tracker.update(world(audio: live, windows: [zoom.bundleId: wait]), now: at(0))
    XCTAssertTrue(tracker.update(world(audio: live, windows: [zoom.bundleId: wait]), now: at(1.2)).map(\.state) == [.waiting])
    XCTAssertTrue(tracker.update(world(audio: live, windows: [zoom.bundleId: wait]), now: at(4)).isEmpty)
    let idle = CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
    let connected = tracker.update(world(audio: live, windows: [zoom.bundleId: idle]), now: at(6))
    XCTAssertEqual(connected.map(\.state), [.connected])
  }

  func testGivingUpOnAWaitEnds() {
    let wait = CallWorld.WindowInfo(service: nil, title: nil, phase: .waiting)
    _ = tracker.update(world(windows: [zoom.bundleId: wait]), now: at(0))
    _ = tracker.update(world(windows: [zoom.bundleId: wait]), now: at(1.2))
    let idle = CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
    XCTAssertTrue(tracker.update(world(windows: [zoom.bundleId: idle]), now: at(4)).isEmpty)
    let updates = tracker.update(world(windows: [zoom.bundleId: idle]), now: at(6.5))
    XCTAssertEqual(updates.map(\.state), [.ended])
    XCTAssertFalse(tracker.hasSessions)
  }

  func testAnOutgoingRingThenAnswered() {
    let ringing = CallWorld.WindowInfo(service: nil, title: nil, phase: .outgoing)
    _ = tracker.update(world(windows: [faceTime.bundleId: ringing]), now: at(0))
    let out = tracker.update(world(windows: [faceTime.bundleId: ringing]), now: at(1.1))
    XCTAssertEqual(out.map(\.state), [.outgoing])
    let idle = CallWorld.WindowInfo(service: nil, title: nil, phase: .idle)
    _ = tracker.update(world(audio: [(faceTime, true, true)], windows: [faceTime.bundleId: idle]), now: at(5))
    let connected = tracker.update(world(audio: [(faceTime, true, true)], windows: [faceTime.bundleId: idle]), now: at(6.7))
    XCTAssertEqual(connected.map(\.state), [.connected])
    XCTAssertEqual(connected[0].id, out[0].id)
  }

  func testWaitTextDuringALiveCallIsIgnored() {
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(0))
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    let wait = CallWorld.WindowInfo(service: nil, title: nil, phase: .waiting)
    for s in stride(from: 3.0, through: 10.0, by: 1.0) {
      XCTAssertTrue(tracker.update(world(audio: [(zoom, true, true)], windows: [zoom.bundleId: wait]), now: at(s)).isEmpty)
    }
  }

  // Several at once, and the clock

  func testTwoAppsAreTwoCalls() {
    _ = tracker.update(world(audio: [(zoom, true, true), (faceTime, true, true)]), now: at(0))
    let updates = tracker.update(world(audio: [(zoom, true, true), (faceTime, true, true)]), now: at(2))
    XCTAssertEqual(updates.count, 2)
    XCTAssertEqual(Set(updates.map(\.id)).count, 2)
  }

  func testTheClockOnlyRunsWhileThereIsSomethingToWatch() {
    XCTAssertNil(tracker.clockInterval)
    _ = tracker.update(world(audio: [(zoom, true, false)]), now: at(0))
    XCTAssertEqual(tracker.clockInterval, 0.5)
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(2))
    _ = tracker.update(world(audio: [(zoom, true, true)]), now: at(3))
    XCTAssertEqual(tracker.clockInterval, 1.0)  // a live call is only waiting to end
    _ = tracker.update(world(), now: at(4))
    XCTAssertEqual(tracker.clockInterval, 1.0)  // a live call whose audio has gone quiet
    _ = tracker.update(world(), now: at(11))
    XCTAssertNil(tracker.clockInterval)
  }
}
