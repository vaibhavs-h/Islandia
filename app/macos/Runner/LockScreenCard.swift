import Cocoa
import Combine
import SwiftUI

/// The Now Playing card on the lock screen (spec: temp/lock-screen-now-playing-spec.md).
///
/// A borderless panel holding a Liquid Glass card. It is created at launch, invisible and
/// click-through, and moved into the lock-screen space (IslandSpace.lockSpace) straight away:
/// found by experiment, a window that is in that space from the start is still there when the
/// lock screen comes up and takes hover and clicks, whereas windows in a higher-level space are
/// hidden the moment the lock screen appears. Locking and unlocking only fade it in and out. It
/// is never ordered out, which would also let AppKit decide the app has no windows left.
///
/// The panel is a fixed 364 x 204 pt transparent window; the card sits inside it with 24 pt of
/// room on every side, which is all the movement the arrival and exit need. Everything that
/// moves is a Core Animation layer animation on the glass or SwiftUI inside it: animating the
/// window itself (alpha, frame) was tried and stalls in this space.
///
/// It shows only while the Mac is locked, the display is awake, a player is worth showing (Dart
/// decides, see lib/providers/lock_card_bridge.dart) and the card is not switched off.
///
/// Preferences (no settings window yet), under the app's bundle id:
///   islandia.lockCard.enabled      (bool, default true)
///   islandia.lockCard.hideDetails  (bool, default false): transport controls only, no title or artwork
final class LockScreenCard {
  static let shared = LockScreenCard()

  static let enabledKey = "islandia.lockCard.enabled"
  static let hideDetailsKey = "islandia.lockCard.hideDetails"

  private static let cardWidth: CGFloat = LockCardLayout.width
  private static let inset: CGFloat = 24
  private static let panelSize = NSSize(width: LockCardLayout.width + 48, height: 210)
  /// The card's top edge as a fraction of the screen height: 584 pt on a 982 pt screen, which
  /// puts it low in the gap between the clock and the user's avatar (the lock screen's own
  /// layout can't be read, so this is proportional).
  private static let topFraction: CGFloat = 584.0 / 982.0

  let model = LockCardModel()

  private var panel: NSPanel?
  /// The glass (or the frosted fallback) inside the panel; the card itself.
  private var glass: NSView?
  private var isLocked = false
  private var lockedAt: Date?
  private var lastWake: Date?
  /// True from the moment the card is asked to appear until it is asked to go.
  private var isShown = false
  private var pendingAppear: DispatchWorkItem?
  private var fadeGeneration = 0
  private var heightTimer: Timer?
  /// Debug builds only: show the card on the normal desktop to look at it without locking.
  private var forceVisible = false
  /// Debug builds only: true while the sample track is showing, so Dart's readings don't replace it.
  private(set) var isPreviewingSample = false
  private var cancellables = Set<AnyCancellable>()

  private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func start() {
    // The block-based addObserver coalesces notifications while the app is inactive, which for
    // an agent app is always: the "locked" signal would only arrive after unlocking. The
    // selector-based form can ask for immediate delivery.
    let center = DistributedNotificationCenter.default()
    center.suspended = false
    center.addObserver(
      self, selector: #selector(didLock), name: Notification.Name("com.apple.screenIsLocked"), object: nil,
      suspensionBehavior: .deliverImmediately)
    center.addObserver(
      self, selector: #selector(didUnlock), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil,
      suspensionBehavior: .deliverImmediately)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    // While the display sleeps nothing repeats and the card is gone; waking onto the lock screen
    // brings it back with a short arrival.
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      self, selector: #selector(didSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(didWake), name: NSWorkspace.screensDidWakeNotification, object: nil)

    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    isLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false

    #if DEBUG
      // ISLANDIA_LOCK_CARD_DEBUG=1 shows the card on the desktop; =sample also fills it with the
      // spec's sample track and ignores Dart's readings, to look at the design.
      if let debug = ProcessInfo.processInfo.environment["ISLANDIA_LOCK_CARD_DEBUG"] {
        forceVisible = true
        if debug == "sample" { loadSample() }
      }
    #endif

    // Resize and show or hide whenever the content changes what is worth showing.
    Publishers.CombineLatest3(model.$hasPlayer, model.$duration, model.$hideDetails)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _, _, _ in self?.refresh() }
      .store(in: &cancellables)

    prepare()
  }

  #if DEBUG
    private func loadSample() {
      isPreviewingSample = true
      model.title = "2 MUCH $ (feat. THE-DREAM)"
      model.artist = "Don Toliver"
      model.sourceName = "Spotify"
      model.isPlaying = true
      model.elapsed = 117
      model.duration = 182
      model.stamp = Date()
      model.output = .airpodsPro
      model.outputName = "AirPods Pro"
      model.hasPlayer = true
    }
  #endif

  @objc private func didLock() {
    isLocked = true
    lockedAt = Date()
    refresh()
  }

  @objc private func didUnlock() {
    isLocked = false
    lockedAt = nil
    refresh()
  }

  @objc private func screensChanged() {
    refresh()
  }

  @objc private func didSleep() {
    model.isAwake = false
    hideAtOnce()
  }

  @objc private func didWake() {
    model.isAwake = true
    lastWake = Date()
    refresh()
  }

  // MARK: Window

  /// Creates the panel and gets it into the lock space. The window server only accepts a window
  /// into a space after it has been on screen for a moment, so this retries until the server
  /// confirms membership (the add call's own return code is 3 even when it works).
  private func prepare(attempt: Int = 0) {
    guard NSScreen.main ?? NSScreen.screens.first != nil else {
      if attempt < 30 {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.prepare(attempt: attempt + 1) }
      }
      return
    }
    let panel = panel ?? makePanel()
    self.panel = panel
    if attempt == 0 {
      place(panel)
      panel.alphaValue = 0
      panel.ignoresMouseEvents = true
      panel.orderFrontRegardless()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
      guard let self, let panel = self.panel else { return }
      if IslandSpace.shared.attachForLockScreen(panel) {
        self.refresh()
      } else if attempt < 30 {
        self.prepare(attempt: attempt + 1)
      }
    }
  }

  private func cardFrame(height: CGFloat) -> NSRect {
    NSRect(
      x: Self.inset, y: Self.panelSize.height - Self.inset - height, width: Self.cardWidth, height: height)
  }

  private func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.panelSize),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

    let root = NSView(frame: NSRect(origin: .zero, size: Self.panelSize))
    root.wantsLayer = true

    let frame = cardFrame(height: model.cardHeight)
    let hosting = NSHostingView(rootView: LockCardView(model: model))
    hosting.frame = NSRect(origin: .zero, size: frame.size)
    hosting.autoresizingMask = [.width, .height]
    let glass = Self.glassContainer(around: hosting, size: frame.size)
    glass.frame = frame
    glass.autoresizingMask = []
    glass.wantsLayer = true
    glass.layer?.opacity = 0
    root.addSubview(glass)
    panel.contentView = root
    self.glass = glass
    return panel
  }

  /// Real Liquid Glass on macOS 26 and later; a plain frosted card before that. The tint follows the
  /// system appearance: darker in dark mode, lighter in light mode.
  private static func glassContainer(around content: NSView, size: NSSize) -> NSView {
    if #available(macOS 26.0, *) {
      let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
      glass.style = .regular
      glass.cornerRadius = 24
      glass.tintColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
          ? NSColor(srgbRed: 0.047, green: 0.047, blue: 0.063, alpha: 0.22)
          : NSColor(white: 1.0, alpha: 0.16)
      }
      // Left non-interactive (the default, `effectIsInteractive`): the buttons draw their own hover
      // wash, and a pointer moving across empty glass should not shimmer on the lock screen.
      glass.contentView = content
      return glass
    }
    let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
    blur.material = .hudWindow
    blur.blendingMode = .behindWindow
    blur.state = .active
    blur.wantsLayer = true
    blur.layer?.cornerRadius = 24
    blur.layer?.cornerCurve = .continuous
    blur.layer?.masksToBounds = true
    content.frame = blur.bounds
    blur.addSubview(content)
    return blur
  }

  /// The panel is fixed in size; the card's top edge stays where the spec puts it, so the artwork
  /// and title don't move when the card is 130 or 156 high.
  private func place(_ panel: NSPanel) {
    guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
    let frame = screen.frame
    let cardTop = frame.maxY - frame.height * Self.topFraction
    let origin = NSPoint(x: frame.midX - Self.panelSize.width / 2, y: cardTop + Self.inset - Self.panelSize.height)
    let target = NSRect(origin: origin, size: Self.panelSize)
    if panel.frame != target { panel.setFrame(target, display: false) }
  }

  // MARK: Showing and hiding

  private func refresh() {
    guard let panel else { return }
    let defaults = UserDefaults.standard
    let enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    let hide = defaults.bool(forKey: Self.hideDetailsKey)
    if model.hideDetails != hide { model.hideDetails = hide }

    place(panel)
    setHeight(model.cardHeight, animated: isShown)
    let want = (isLocked || forceVisible) && enabled && model.hasPlayer && model.isAwake
    if want && !isShown {
      appear()
    } else if !want && isShown {
      disappear()
    }
  }

  private func appearKind() -> LockCardModel.AppearKind {
    if let wake = lastWake, Date().timeIntervalSince(wake) < 4 { return .wake }
    if let locked = lockedAt, Date().timeIntervalSince(locked) < 3 { return .freshLock }
    if forceVisible && !isLocked { return .freshLock }
    return .alreadyLocked
  }

  private func appear() {
    let kind = appearKind()
    isShown = true
    fadeGeneration += 1
    pendingAppear?.cancel()
    // Wait for macOS to finish its own transition to the lock screen (about half a second) so
    // the card arrives into a settled screen; a wake onto the lock screen barely waits.
    let delay: TimeInterval = kind == .freshLock ? 0.22 : (kind == .wake ? 0.06 : 0)
    let work = DispatchWorkItem { [weak self] in self?.runAppear(kind) }
    pendingAppear = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  private func runAppear(_ kind: LockCardModel.AppearKind) {
    guard isShown, let panel, let layer = glass?.layer else { return }
    let reduce = reduceMotion
    model.gentleExit = false
    model.appearKind = kind
    model.appearedAt = Date()
    panel.ignoresMouseEvents = false
    panel.alphaValue = 1
    setHeight(model.cardHeight, animated: false)

    let from = layer.presentation()?.opacity ?? 0
    layer.opacity = 1
    let duration: CFTimeInterval = reduce ? 0.18 : (kind == .freshLock ? 0.42 : (kind == .alreadyLocked ? 0.32 : 0.24))
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = from
    fade.toValue = 1
    fade.duration = duration
    fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
    layer.add(fade, forKey: "fade")

    if !reduce {
      // The glass rises into place on a settling spring (response 0.42 s, damping 0.92 on a fresh lock).
      let rise: CGFloat = kind == .freshLock ? 12 : (kind == .alreadyLocked ? 8 : 4)
      let response = kind == .freshLock ? 0.42 : (kind == .alreadyLocked ? 0.32 : 0.24)
      let stiffness = pow(2 * Double.pi / response, 2)
      let move = CASpringAnimation(keyPath: "transform.translation.y")
      move.fromValue = -rise
      move.toValue = 0
      move.mass = 1
      move.stiffness = CGFloat(stiffness)
      move.damping = CGFloat(2 * 0.92 * stiffness.squareRoot())
      move.duration = move.settlingDuration
      layer.add(move, forKey: "rise")
    }

    model.presented = true
    if kind == .freshLock && !reduce { model.sweepToken += 1 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak panel] in panel?.invalidateShadow() }
  }

  private func disappear() {
    isShown = false
    pendingAppear?.cancel()
    pendingAppear = nil
    fadeGeneration += 1
    let generation = fadeGeneration
    guard let panel, let layer = glass?.layer else { return }
    let reduce = reduceMotion
    // Locked still: the player stopped or a paused one ran out of time, so nobody is waiting on
    // this and it can melt away. Unlocked: quick and quiet, since unlocking must never wait on it.
    let gentle = (isLocked || forceVisible) && model.isAwake
    model.gentleExit = gentle
    panel.ignoresMouseEvents = true
    model.presented = false

    let from = layer.presentation()?.opacity ?? 1
    layer.opacity = 0
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self, weak panel] in
      if self?.fadeGeneration == generation { panel?.alphaValue = 0 }
    }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = from
    fade.toValue = 0
    fade.duration = reduce ? (gentle ? 0.32 : 0.11) : (gentle ? 0.52 : 0.14)
    fade.timingFunction =
      gentle
      ? CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.55, 0.95)
      : CAMediaTimingFunction(controlPoints: 0.32, 0.0, 0.67, 0.0)
    if gentle && !reduce {
      fade.beginTime = CACurrentMediaTime() + 0.1
      fade.fillMode = .backwards
    }
    layer.add(fade, forKey: "fade")
    if !reduce {
      let drop = CABasicAnimation(keyPath: "transform.translation.y")
      drop.fromValue = 0
      drop.toValue = gentle ? -10 : -6
      drop.duration = fade.duration
      drop.beginTime = fade.beginTime
      drop.fillMode = .backwards
      drop.timingFunction = fade.timingFunction
      layer.add(drop, forKey: "drop")
    }
    CATransaction.commit()
  }

  /// Gone immediately, with no animation: the display went to sleep, and there is nothing to see.
  private func hideAtOnce() {
    isShown = false
    pendingAppear?.cancel()
    pendingAppear = nil
    fadeGeneration += 1
    glass?.layer?.removeAllAnimations()
    glass?.layer?.opacity = 0
    model.gentleExit = false
    model.presented = false
    panel?.ignoresMouseEvents = true
    panel?.alphaValue = 0
  }

  // MARK: Height

  /// Resizes the glass (the panel stays put), keeping the top edge fixed. The glass has no animatable
  /// height of its own that is safe to rely on, so it eases there on a short timer while the content
  /// inside springs to its new layout.
  private func setHeight(_ target: CGFloat, animated: Bool) {
    guard let glass else { return }
    heightTimer?.invalidate()
    heightTimer = nil
    let start = glass.frame.height
    guard abs(start - target) > 0.5 else { return }
    guard animated, !reduceMotion else {
      glass.frame = cardFrame(height: target)
      panel?.invalidateShadow()
      return
    }
    let began = CACurrentMediaTime()
    let duration: CFTimeInterval = 0.3
    let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
      guard let self, let glass = self.glass else {
        timer.invalidate()
        return
      }
      let progress = min(1, (CACurrentMediaTime() - began) / duration)
      let eased = 1 - pow(1 - progress, 3)
      glass.frame = self.cardFrame(height: start + (target - start) * CGFloat(eased))
      if progress >= 1 {
        timer.invalidate()
        self.panel?.invalidateShadow()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    heightTimer = timer
  }
}
