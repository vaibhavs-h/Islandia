import Cocoa
import FlutterMacOS
import QuartzCore

/// The Island's own window. This is not a normal app window: its frame is the
/// pill itself, not a canvas around it, so anything outside the frame is
/// click-through for free — there's simply no window there. `.nonactivatingPanel`
/// keeps clicking it from stealing focus from whatever app the user is in;
/// `isInteractive` is the one escape hatch, flipped from Dart when the Island
/// genuinely needs keyboard/text input (see IslandWindowChannel).
///
/// Subclasses `NSPanel`, not `NSWindow` — `.nonactivatingPanel` is
/// documented as valid only on `NSPanel` (confirmed against Apple's own
/// docs and multiple independent reports of the exact
/// "NSWindow does not support nonactivating panel styleMask 0x80" error
/// this produced on NSWindow, including a tracked Electron issue hitting
/// the identical failure for the identical reason). This was the real
/// root cause of an earlier intermittent "window fails to render" bug —
/// AppKit was silently rejecting the styleMask on the wrong base class.
class MainFlutterWindow: NSPanel, NSDraggingDestination {
  private var flutterViewController: FlutterViewController!
  private let batteryStreamHandler = BatteryStreamHandler()
  private let nowPlayingChannel = NowPlayingChannel()
  private let audioRouteChannel = AudioRouteChannel()
  private let bluetoothBatteryChannel = BluetoothBatteryChannel()
  private let bluetoothClassicChannel = BluetoothClassicChannel()
  private let microphoneActivityChannel = MicrophoneActivityChannel()
  private let cameraActivityChannel = CameraActivityChannel()
  private let screenCaptureActivityChannel = ScreenCaptureActivityChannel()
  private let wifiConnectionChannel = WiFiConnectionChannel()
  private let clockActivityChannel = ClockActivityChannel()
  private let weatherChannel = WeatherChannel()
  private let calamityAlertChannel = CalamityAlertChannel()
  private let shelfChannel = ShelfChannel()
  private let screenshotChannel = ScreenshotChannel()
  private let downloadProgressChannel = DownloadProgressChannel()
  private let callActivityChannel = CallActivityChannel()
  private let lockCardChannel = LockCardChannel()

  /// Held for the life of the app. Islandia is a background agent with no frontmost window, so
  /// macOS treats it as idle and "naps" it: timers that should fire in a fraction of a second
  /// (the lock-screen card's arrival, animations, hover delays) were measured running 30 to 110
  /// seconds late. This keeps the app out of App Nap without stopping the Mac from sleeping.
  private static var napActivity: NSObjectProtocol?

  override func awakeFromNib() {
    if Self.napActivity == nil {
      Self.napActivity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Islandia keeps its pill and lock-screen card responsive")
    }
    flutterViewController = FlutterViewController()
    flutterViewController.backgroundColor = .clear
    // This window is never key unless Dart asks for it (see canBecomeKey), and
    // Flutter's default only sends hover to a key window — so without this the
    // Shelf's open-on-hover, and every hover cue, would never arrive.
    flutterViewController.mouseTrackingMode = .always
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    IslandWindowChannel.register(on: self, controller: flutterViewController)

    let batteryChannel = FlutterEventChannel(
      name: "islandia/battery/updates",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    batteryChannel.setStreamHandler(batteryStreamHandler)
    nowPlayingChannel.register(on: flutterViewController)
    audioRouteChannel.register(on: flutterViewController)
    bluetoothBatteryChannel.register(on: flutterViewController)
    bluetoothClassicChannel.register(on: flutterViewController)
    microphoneActivityChannel.register(on: flutterViewController)
    cameraActivityChannel.register(on: flutterViewController)
    screenCaptureActivityChannel.register(on: flutterViewController)
    wifiConnectionChannel.register(on: flutterViewController)
    clockActivityChannel.register(on: flutterViewController)
    weatherChannel.register(on: flutterViewController)
    calamityAlertChannel.register(on: flutterViewController)
    shelfChannel.register(on: flutterViewController)
    screenshotChannel.register(on: flutterViewController)
    downloadProgressChannel.register(on: flutterViewController)
    callActivityChannel.register(on: flutterViewController)
    lockCardChannel.register(on: flutterViewController)

    configureAsIslandPanel()
    attachToIslandSpace()
    LockScreenCard.shared.start()
    // The menu-bar icon with "Quit Islandia".
    StatusItemController.shared.install()

    super.awakeFromNib()
  }

  /// Moves the window into its own always-on-top Space so it stays put while
  /// the user swipes between desktops (see IslandSpace). The window only has
  /// a window-server number once it is on screen, so this retries briefly.
  private func attachToIslandSpace(attempt: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      guard let self else { return }
      if IslandSpace.shared.attach(self) {
        NSLog("IslandSpace: attached window \(self.windowNumber)")
      } else if attempt < 12 {
        self.attachToIslandSpace(attempt: attempt + 1)
      } else {
        NSLog("IslandSpace: could not attach; window stays in its normal space")
      }
    }
  }

  private func configureAsIslandPanel() {
    styleMask = [.borderless, .nonactivatingPanel]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    isMovableByWindowBackground = false
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

    contentView?.wantsLayer = true
    contentView?.layer?.backgroundColor = NSColor.clear.cgColor

    positionUnderNotch()

    // The Shelf's own drag destination — confirmed live that this exact
    // window configuration receives the full NSDraggingDestination
    // lifecycle with no friction (see ShelfChannel's own doc comment).
    registerForDraggedTypes([.fileURL, .rtf, .html, .string])
  }

  // MARK: - NSDraggingDestination — each method is a 1-line forward to
  // ShelfChannel, which owns all the real logic. See ShelfChannel's own
  // doc comment for why the protocol conformance has to live here at all.

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    if screenshotChannel.owns(sender) { return screenshotChannel.draggingOperation(sender) }
    return shelfChannel.draggingEntered(sender)
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    if screenshotChannel.owns(sender) { return screenshotChannel.draggingOperation(sender) }
    return shelfChannel.draggingUpdated(sender)
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    // The pill's own screenshot dropped back on the island is a delete, not a drop for the Shelf to keep.
    if screenshotChannel.owns(sender) { return screenshotChannel.performDragOperation(sender) }
    return shelfChannel.performDragOperation(sender)
  }

  /// A rough first-paint fallback before Dart's own bootstrap fetches real
  /// geometry (the exact 0.2mm gap math, live screen-change tracking) and
  /// repositions properly — see `pill_geometry.dart`. This only needs to be
  /// in the neighborhood so there's no visible flash of an unpositioned window.
  private func positionUnderNotch() {
    guard let screen = NSScreen.main else { return }
    let pillSize = NSSize(width: 220, height: 32)
    let topInset = screen.safeAreaInsets.top
    let gap: CGFloat = topInset > 0 ? 6 : 10
    let originX = screen.frame.midX - pillSize.width / 2
    let originY = screen.frame.maxY - topInset - gap - pillSize.height
    setFrame(NSRect(x: originX, y: originY, width: pillSize.width, height: pillSize.height), display: true)
  }

  /// Never a main window — the Island never owns the app's document/menu state.
  override var canBecomeMain: Bool { return false }

  /// Only key when Dart has explicitly asked for interactive input; otherwise
  /// hover/hit-testing works fine on a non-key window and we avoid stealing
  /// keystrokes from whatever the user was typing into.
  override var canBecomeKey: Bool { return isInteractive }

  var isInteractive: Bool = false {
    didSet {
      guard isInteractive != oldValue else { return }
      if isInteractive {
        makeKey()
      } else if isKeyWindow {
        resignKey()
      }
    }
  }

  /// The window resize *is* the shell's expand/collapse animation — the
  /// Flutter content underneath is laid out at its full target size the
  /// whole time (see IslandShell's OverflowBox) and simply gets revealed as
  /// this frame grows, rather than reflowing every intermediate frame.
  /// `durationSeconds <= 0` snaps instantly (first layout, or a caller that
  /// wants no animation). Keep this timing function in sync with
  /// `IslandMotion.expansionDuration`/`expansionCurve` on the Dart side —
  /// they're meant to read as one motion, not two.
  ///
  /// `curve` is the four cubic-bezier control points (x1, y1, x2, y2); it
  /// defaults to the expand curve. Collapse passes its own, calmer one.
  func setPillFrame(_ rect: NSRect, animated: Bool, durationSeconds: TimeInterval, curve: [Float]? = nil) {
    guard animated, durationSeconds > 0 else {
      setFrame(rect, display: true)
      return
    }
    let points = (curve?.count == 4) ? curve! : [0.16, 1.0, 0.3, 1.0]
    NSAnimationContext.runAnimationGroup { context in
      context.duration = durationSeconds
      // No overshoot — even a subtle bounce is a brief reversal in
      // velocity, which reads as snappy rather than smooth. Keep in sync
      // with IslandMotion.expansionCurve / collapseCurve on the Dart side.
      context.timingFunction = CAMediaTimingFunction(
        controlPoints: points[0], points[1], points[2], points[3])
      self.animator().setFrame(rect, display: true)
    }
  }
}
