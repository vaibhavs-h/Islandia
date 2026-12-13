import XCTest

#if canImport(islandia)
  @testable import islandia
#else
  @testable import CallPure
#endif

// Call detection: the pure half (catalog, service matching,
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

  func testChatAppsDoNotNameACallAfterTheirOpenChannel() {
    XCTAssertFalse(CallAppCatalog.app(withBundleId: "com.hnc.Discord")!.titleNamesTheCall)
    XCTAssertFalse(CallAppCatalog.app(withBundleId: "com.tinyspeck.slackmacgap")!.titleNamesTheCall)
    XCTAssertTrue(CallAppCatalog.app(withBundleId: "us.zoom.xos")!.titleNamesTheCall)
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

  func testTheMeetHomePageIsNotACall() {
    // Where a finished call lands, and a tab that is simply open.
    XCTAssertNil(CallServiceMatcher.service(forTitles: ["Google Meet"]))
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["Meet – uqt-bdrm-oyh"])?.service.name, "Google Meet")
  }

  func testAMeetingPageBeatsAChatAppsAlwaysOpenOne() {
    // The WhatsApp tab is open all day; it must not hide the meeting, whichever comes first.
    for titles in [["(3) WhatsApp", "Meet – abc-defg-hij"], ["Meet – abc-defg-hij", "(3) WhatsApp"]] {
      XCTAssertEqual(CallServiceMatcher.service(forTitles: titles)?.service.name, "Google Meet")
    }
    XCTAssertEqual(CallServiceMatcher.service(forTitles: ["Inbox", "(3) WhatsApp"])?.service.name, "WhatsApp")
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
    camera: Bool = false
  ) -> CallWorld {
    var w = CallWorld()
    for (app, input, output) in audio { w.audio[app.bundleId] = .init(app: app, input: input, output: output) }
    w.windows = windows
    w.cameraInUse = camera
    return w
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
    let info = CallWorld.WindowInfo(service: meet, title: "abc-defg-hij")
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(0))
    let started = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(2))
    XCTAssertEqual(started.count, 1)
    XCTAssertEqual(started[0].appName, "Google Meet")
    XCTAssertEqual(started[0].title, "abc-defg-hij")
  }

  func testSwitchingTabsDoesNotEndABrowserCall() {
    let info = CallWorld.WindowInfo(service: meet, title: "abc-defg-hij")
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(0))
    _ = tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: info]), now: at(2))
    // The user goes to another tab: the title no longer matches, the mic is still on.
    let other = CallWorld.WindowInfo(service: nil, title: nil)
    for s in stride(from: 3.0, through: 60.0, by: 3.0) {
      XCTAssertTrue(
        tracker.update(world(audio: [(brave, true, true)], windows: [brave.bundleId: other]), now: at(s)).isEmpty
      )
    }
  }

  // A browser call ends with the call, not with whatever else the browser is doing.

  private func browserCall(_ service: CallService?, title: String? = "abc-defg-hij", tabsRead: Bool = true) -> [String: CallWorld.WindowInfo] {
    [brave.bundleId: CallWorld.WindowInfo(service: service, title: title, tabsRead: tabsRead)]
  }

  private func startMeet() {
    _ = tracker.update(world(audio: [(brave, true, true)], windows: browserCall(meet)), now: at(0))
    let started = tracker.update(world(audio: [(brave, true, true)], windows: browserCall(meet)), now: at(2))
    XCTAssertEqual(started.first?.state, .inCall)
  }

  func testALeftBrowserCallEndsEvenWhileAnotherTabPlaysSound() {
    startMeet()
    // The mic is released, but a music tab keeps the speakers going.
    var ended: [CallUpdate] = []
    for s in stride(from: 3.0, through: 12.0, by: 1.0) {
      ended += tracker.update(world(audio: [(brave, false, true)], windows: browserCall(meet)), now: at(s))
    }
    XCTAssertEqual(ended.map(\.state), [.ended])
  }

  func testALeftBrowserCallEndsAfterThreeSecondsWithoutTheMic() {
    startMeet()  // last seen with the mic at t=2
    for s in [3.0, 4.0, 4.9] {
      XCTAssertTrue(
        tracker.update(world(audio: [(brave, false, true)], windows: browserCall(meet)), now: at(s)).isEmpty, "still holding at \(s)"
      )
    }
    let ended = tracker.update(world(audio: [(brave, false, true)], windows: browserCall(meet)), now: at(5.1))
    XCTAssertEqual(ended.map(\.state), [.ended])
  }

  func testTheTrackerSaysWhichAppsHaveACall() {
    XCTAssertFalse(tracker.hasSession(forApp: brave.bundleId))
    startMeet()
    XCTAssertTrue(tracker.hasSession(forApp: brave.bundleId))
    XCTAssertFalse(tracker.hasSession(forApp: zoom.bundleId))
  }

  func testMutingABrowserCallDoesNotEndIt() {
    startMeet()
    // Muted: Meet keeps the capture open, so the input stays running; the speakers go quiet.
    for s in stride(from: 3.0, through: 60.0, by: 3.0) {
      XCTAssertTrue(tracker.update(world(audio: [(brave, true, false)], windows: browserCall(meet)), now: at(s)).isEmpty)
    }
  }

  func testLeavingForAnotherPageEndsABrowserCallWhileTheMicIsStillBusy() {
    startMeet()
    // The call page went to the Meet home page; some other tab holds the mic.
    var ended: [CallUpdate] = []
    for s in stride(from: 3.0, through: 12.0, by: 1.0) {
      ended += tracker.update(world(audio: [(brave, true, true)], windows: browserCall(nil, title: nil)), now: at(s))
    }
    XCTAssertEqual(ended.map(\.state), [.ended])
  }

  func testAnotherServicesTabNeitherRenamesNorInheritsALiveCall() {
    startMeet()
    let whatsApp = CallService(name: "WhatsApp", startSustain: 4.0, requiresOutput: true, persistent: true)
    var events: [CallUpdate] = []
    // The meeting is left and a WhatsApp call begins in the same browser.
    for s in stride(from: 3.0, through: 30.0, by: 1.0) {
      events += tracker.update(world(audio: [(brave, true, true)], windows: browserCall(whatsApp, title: nil)), now: at(s))
    }
    let meetEvents = events.filter { $0.appName == "Google Meet" }
    XCTAssertEqual(meetEvents.map(\.state), [.ended], "the meeting just ends, it never turns into the other call")
    let whatsAppStart = events.first { $0.appName == "WhatsApp" && $0.state == .inCall }
    XCTAssertNotNil(whatsAppStart)
    XCTAssertNotEqual(whatsAppStart?.id, meetEvents.first?.id)
    // Its clock starts when it did, not when the meeting did.
    XCTAssertGreaterThan(whatsAppStart?.connectedAt ?? .distantPast, at(2))
  }

  func testAUnreadableTabListNeverEndsACallByItself() {
    startMeet()
    // Automation was declined: only front windows are known, and none says Meet.
    for s in stride(from: 3.0, through: 60.0, by: 3.0) {
      XCTAssertTrue(
        tracker.update(world(audio: [(brave, true, true)], windows: browserCall(nil, title: nil, tabsRead: false)), now: at(s)).isEmpty
      )
    }
  }

  // Incoming calls

  // Waiting rooms and outgoing rings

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
