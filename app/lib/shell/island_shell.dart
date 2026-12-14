import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/activity.dart';
import '../engine/activity_stack.dart';
import '../providers/audio_route_provider.dart';
import '../providers/battery_provider.dart';
import '../providers/call_activity.dart' show callActivityId;
import '../providers/call_motion.dart';
import '../providers/call_pill_controller.dart';
import '../providers/call_provider.dart';
import '../providers/call_simulator.dart';
import '../providers/bluetooth_battery_activity.dart';
import '../providers/bluetooth_battery_provider.dart';
import '../providers/bluetooth_classic_provider.dart';
import '../providers/calamity_alert_activity.dart';
import '../providers/calamity_alert_provider.dart';
import '../providers/camera_activity_activity.dart';
import '../providers/camera_activity_provider.dart';
import '../providers/clock_alarm_activity.dart';
import '../providers/download_activity.dart';
import '../providers/download_provider.dart';
import '../providers/clock_awareness_activity.dart';
import '../providers/clock_awareness_provider.dart';
import '../providers/dashboard_tasks.dart';
import '../providers/dashboard_activity.dart';
import '../providers/ringing_card.dart';
import '../providers/microphone_activity_activity.dart';
import '../providers/microphone_activity_provider.dart';
import '../providers/now_playing_activity.dart';
import '../providers/lock_card_bridge.dart';
import '../providers/now_playing_provider.dart';
import '../providers/now_playing_visibility_gate.dart';
import '../providers/screen_capture_activity.dart';
import '../providers/screen_capture_activity_provider.dart';
import '../providers/screenshot_activity.dart';
import '../providers/screenshot_provider.dart';
import '../providers/shelf_activity.dart';
import '../providers/shelf_provider.dart';
import '../providers/weather_activity.dart';
import '../providers/weather_provider.dart';
import '../providers/wifi_connection_activity.dart';
import '../providers/wifi_connection_provider.dart';
import 'island_window_channel.dart';
import 'perimeter_timer.dart';
import 'motion.dart';
import 'motion_widgets.dart';
import 'pill_geometry.dart';
import 'hold_cue.dart';
import 'privacy_indicator.dart';
import 'spring_curve.dart';

/// Which of {Stopwatch, Timer, Now Playing} — if any — currently holds the
/// shared `clock` tier slot. See [resolveClockTierWinner] for the decision
/// and _IslandShellState._refreshClockTierActivity for how a winner turns
/// into an actual stack registration.
enum ClockTierWinner { stopwatch, timer, nowPlaying, none }

/// Pure decision function for [ClockTierWinner] — kept free of widgets and
/// state (just like clock_awareness_activity.dart's own
/// selectClockAwarenessView) so the exact user-confirmed algorithm is
/// unit-testable without pumping a widget tree.
///
/// The algorithm, verbatim from what was confirmed:
/// - Stopwatch running: Stopwatch wins, UNLESS a timer is running with
///   ≤10s left ([timerPreemptWindow] in clock_awareness_activity.dart) —
///   Now Playing is irrelevant in this entire branch, confirmed explicitly.
/// - Stopwatch not running: a timer with ≤1 minute left
///   ([timerVsNowPlayingPreemptWindow]) wins; else Now Playing wins if
///   visible; else an idle running timer still wins by default (nothing
///   else contesting); else no winner (Dashboard shows through).
ClockTierWinner resolveClockTierWinner({
  required bool hasStopwatch,
  required Duration? timerRemaining,
  required bool nowPlayingVisible,
}) {
  final hasTimer = timerRemaining != null;

  if (hasStopwatch) {
    final timerInPreemptWindow = hasTimer && timerRemaining <= timerPreemptWindow;
    return timerInPreemptWindow ? ClockTierWinner.timer : ClockTierWinner.stopwatch;
  }

  if (hasTimer && timerRemaining <= timerVsNowPlayingPreemptWindow) return ClockTierWinner.timer;
  if (nowPlayingVisible) return ClockTierWinner.nowPlaying;
  if (hasTimer) return ClockTierWinner.timer;
  return ClockTierWinner.none;
}

/// The Island itself: one collapsed↔hover↔expanded↔interactive↔collapse
/// state machine (§00), rendering whatever the Activity Stack's top entry
/// currently is. This is the Phase 1 spike target — proving the shell and
/// engine work end-to-end on fake activities before any real provider exists.
class IslandShell extends StatefulWidget {
  const IslandShell({super.key});

  @override
  State<IslandShell> createState() => _IslandShellState();
}

class _IslandShellState extends State<IslandShell> with TickerProviderStateMixin {
  static const Size _collapsedSize = Size(253, 41);
  // Now Playing's dense case (title + artist + audio route + controls, all
  // tightened as far as they comfortably go) needs 134 of this — a few px
  // of margin, not shaved down to exactly that, since real content varies
  // slightly from the one snapshot this was measured against.
  static const Size _expandedSize = Size(360, 136);

  static const Duration _autoCollapseDelay = Duration(seconds: 5);

  /// The screenshot's expanded card folds back sooner: it is a glance-and-grab card that is not worth keeping
  /// open once the pointer has left it.
  static const Duration _screenshotCollapseDelay = Duration(seconds: 2);

  /// How long the pointer has to stay on the Shelf or the screenshot before it opens, so a pointer that is only
  /// passing through (on its way to the menu bar) does not open it.
  static const Duration _hoverIntent = Duration(milliseconds: 110);
  Timer? _hoverIntentTimer;

  final ActivityStack _stack = ActivityStack();
  final FocusNode _focusNode = FocusNode(debugLabel: 'IslandShell');
  // Paused music or video stays on the dashboard for a minute before it goes.
  late final NowPlayingVisibilityGate _nowPlayingVisibility = NowPlayingVisibilityGate(
    hideAfterPaused: const Duration(seconds: 60),
    onHide: _refreshDashboardTasks,
  );

  // The native window resize follows an ease-out curve — fast growth early,
  // slow settle late — so deriving content opacity from the real, current
  // height (as this used to) made the cross-fade front-load into the first
  // fraction of the transition: it'd finish while the box was still gently
  // growing, reading as a fast, separate snap rather than one smooth motion.
  // An independently-clocked animation gives content its own paced fade.
  // Expanding and collapsing have their own durations (the collapse clock
  // includes the short lead-in before the window starts to contract), and
  // IslandMotion.expansionFades turns this one value into each layer's
  // opacity and glide for whichever direction it's travelling.
  late final AnimationController _contentTransition = AnimationController(
    vsync: this,
    duration: IslandMotion.expansionDuration,
    reverseDuration: IslandMotion.collapseLeadIn + IslandMotion.collapseDuration,
  );

  /// 0 when nothing but the battery fallback is showing (the dots' normal,
  /// vertically-centered home), 1 whenever anything else — Now Playing, a
  /// Bluetooth alert, even one of the privacy activities' own prominent
  /// banners — has taken the top slot instead, which is exactly when a
  /// centered dot would sit on top of that content's own elements. See
  /// _privacyDots().
  late final AnimationController _dotsCompactTransition = AnimationController(
    vsync: this,
    // Deliberately slower than the content cross-fade — explicitly asked
    // for as a slow, smooth shift, not something snappy enough to draw the
    // eye on its own.
    duration: const Duration(milliseconds: 500),
  );

  // Mic and camera both use the shared prominent-then-dot behavior (see
  // PrivacyIndicatorController) — each owns its own animation clock and
  // Activity Stack lifecycle, positioned side by side in build() below so
  // both dots can be visible at once without overlapping.
  late final PrivacyIndicatorController _microphoneIndicator = PrivacyIndicatorController(
    activityId: 'microphone-activity',
    buildActivity: buildMicrophoneActivity,
    stack: _stack,
    vsync: this,
  );
  late final PrivacyIndicatorController _cameraIndicator = PrivacyIndicatorController(
    activityId: 'camera-activity',
    buildActivity: buildCameraActivity,
    stack: _stack,
    vsync: this,
  );
  late final PrivacyIndicatorController _screenCaptureIndicator = PrivacyIndicatorController(
    activityId: 'screen-capture-activity',
    buildActivity: buildScreenCaptureActivity,
    stack: _stack,
    vsync: this,
    // A screenshot switches this on and off again at once: its banner stays until the screenshot pill takes
    // over (when macOS has written the file), instead of timing out first.
    momentaryWithin: const Duration(milliseconds: 400),
  );

  /// Calls and meetings from any app or browser tab: the one tier above every
  /// other, ringing timers included (see ActivityPriority.call).
  late final CallPillController _calls = CallPillController(stack: _stack);
  StreamSubscription<CallEvent>? _callSubscription;

  /// Everything the resting dashboard shows. Each provider updates its own
  /// part and re-registers the one 'dashboard' activity (same id, so it
  /// replaces itself in place).
  DashboardData _dashboardData = const DashboardData();

  void _updateDashboard(DashboardData Function(DashboardData current) change) {
    _dashboardData = change(_dashboardData);
    if (_dashboardData.isEmpty) {
      _stack.remove('dashboard');
    } else {
      _stack.register(buildDashboardActivity(_dashboardData));
    }
  }

  NotchGeometry? _screen;
  LifecycleState _state = LifecycleState.collapsed;
  Timer? _autoCollapseTimer;
  bool _isHovering = false;

  /// True from the moment a file lands on the Shelf until the pointer leaves
  /// the pill: the pointer is still sitting where it dropped, and that is not
  /// a hover. Only the next fresh hover opens the Shelf. It also expires on its
  /// own, in case the pointer's leaving was never reported.
  bool _shelfHoverGuard = false;
  Timer? _shelfHoverGuardTimer;

  /// The name of the item the Shelf last showed, so a new drop can be told
  /// from an update to the same item (copy progress, a drag-out starting).
  String? _shelfItemName;
  StreamSubscription<BatterySnapshot>? _batterySubscription;
  StreamSubscription<NowPlayingSnapshot?>? _nowPlayingSubscription;

  /// Feeds the lock-screen card the same Now Playing and output readings as the pill.
  final LockCardBridge _lockCard = LockCardBridge();
  StreamSubscription<AudioRouteSnapshot?>? _audioRouteSubscription;
  StreamSubscription<List<BluetoothDeviceBattery>>? _bluetoothBatterySubscription;

  /// Null until the first emission — that first one is the baseline of
  /// whatever's already connected when Islandia starts, not a batch of
  /// devices that all "just connected." Only emissions after that are
  /// diffed into connect/disconnect notifications.
  Set<String>? _lastBluetoothDeviceNames;
  StreamSubscription<BluetoothClassicEvent>? _bluetoothClassicSubscription;
  StreamSubscription<bool>? _microphoneActivitySubscription;
  StreamSubscription<bool>? _cameraActivitySubscription;
  StreamSubscription<bool>? _screenCaptureActivitySubscription;
  StreamSubscription<ClockAwarenessSnapshot>? _clockAwarenessSubscription;

  /// Null until the first snapshot arrives — lets the dashboard tasks be
  /// rebuilt from the latest Clock reading when something else (a Now
  /// Playing update, say) changes, without a fresh ClockAwarenessSnapshot of
  /// its own to hand in.
  ClockAwarenessSnapshot? _lastClockAwarenessSnapshot;

  /// Null until the first snapshot arrives — same guard shape as
  /// [_lastBluetoothDeviceNames]: the very first snapshot is Clock's own
  /// already-existing alarms, not a batch that all "just got created."
  /// Keyed on the full alarm, not just its id, so a deleted alarm's own
  /// title/time can still be reported (its own snapshot no longer has
  /// them; the previous one does).
  Map<String, ClockAlarm>? _lastAlarmsById;

  // ── Ongoing tasks the dashboard shows alongside the normal stats ─────────
  /// When the shell first saw each task — breaks ties so the most recently
  /// started one ranks first.
  final Map<String, DateTime> _taskFirstSeen = {};

  // ── Standalone cards ──────────────────────────────────────────────────────
  /// How long a thing that just started gets the whole pill to itself as its
  /// own standalone card, before the pill settles back to what was underneath
  /// (the Shelf if it holds an item, otherwise the dashboard that shows
  /// everything). Music gets 10 s; a timer, stopwatch or transfer 5 s. Changing
  /// the view (expanding or collapsing) or pressing one of the card's buttons
  /// restarts the clock, and so does the pointer resting on the pill.
  static const Duration _musicWindow = Duration(seconds: 10);
  static const Duration _taskWindow = Duration(seconds: 5);

  static Duration _windowFor(String taskId) => taskId == 'now-playing' ? _musicWindow : _taskWindow;

  /// Where the tile that opened a card sat; see [_focusTask].
  Rect? _morphFrom;
  Timer? _morphClear;

  /// The task whose own card was opened by clicking its tile on the
  /// dashboard. Its card stays up (whatever its window says) until the island
  /// collapses, which sends it straight back to the dashboard collapsed.
  String? _focusedTaskId;

  /// When each task's standalone window ends, keyed like [_taskFirstSeen].
  final Map<String, DateTime> _standaloneExpiry = {};
  Timer? _standaloneTimer;

  /// The old standalone timer card's pause hold (see _refreshStandalone).
  bool _timerHeldByPause = false;
  int _clockAwarenessViewGeneration = 0;
  ClockAwarenessView? _lastClockAwarenessView;

  /// The completed-download card currently on screen, kept so an interaction
  /// can re-register it and restart its own five seconds.
  Activity? _latestDownloadComplete;

  /// Timers the island's own Pause button paused. Clock stops listing a
  /// paused timer as running, so the tile is kept from this frozen copy until
  /// Clock lists it again (resumed), it is cancelled, or the card collapses.
  final Map<String, _PausedTimer> _pausedTimers = {};

  /// Finished transfers held for a few seconds with their Show in Finder
  /// button; each folds away on its own timer.
  final List<DownloadDoneTask> _doneDownloads = [];
  final Map<String, Timer> _doneTimers = {};

  /// When each finished tile's hold is due to end, so hovering it can pause the
  /// countdown and leaving it can resume with what was left.
  final Map<String, DateTime> _doneDeadlines = {};
  final Map<String, Duration> _doneRemainingWhileHovered = {};
  int _doneCounter = 0;
  static const Duration _downloadDoneHold = Duration(seconds: 5);
  StreamSubscription<WiFiConnectionEvent>? _wifiConnectionSubscription;
  StreamSubscription<WeatherSnapshot>? _weatherSubscription;
  StreamSubscription<CalamityAlert>? _calamityAlertSubscription;
  StreamSubscription<ShelfSnapshot>? _shelfSubscription;

  /// The screenshot pill: whether a screenshot is on it, which one (a new name is a new arrival that
  /// starts its time over) and how long it holds the surface (see [ScreenshotTiming]).
  StreamSubscription<ScreenshotSnapshot>? _screenshotSubscription;
  bool _screenshotHeld = false;

  /// The last live reading (what the closing beat is drawn from) and whether that beat is playing.
  ScreenshotSnapshot? _lastScreenshot;
  bool _screenshotExiting = false;
  String? _screenshotName;
  Duration _screenshotWindow = ScreenshotTiming.standalone;
  StreamSubscription<DownloadEvent>? _downloadSubscription;

  List<DownloadTransfer> _downloadTransfers = const [];

  /// USGS/GDACS keep an event in their own feed for a while (e.g. an
  /// earthquake stays in USGS's "past day" feed for 24h), so native
  /// re-emits the same event id on every poll tick it's still present —
  /// without this, the same earthquake would re-alert every 1-5 minutes
  /// for as long as it stays in the feed. Alert once per genuinely new id,
  /// same reasoning as _lastAlarmsById's own diffing, just a simpler Set
  /// since there's no "edited" or "removed" case here to track, only
  /// "have I already shown this."
  final Set<String> _seenCalamityAlertIds = {};

  /// Tracks only the severe/not-severe edge — the P2 alert should fire once
  /// on the transition into severe conditions, not every hourly poll tick
  /// for as long as it stays severe (which would just be the same
  /// notification repeating with nothing new to say). Null until the first
  /// reading arrives, so that first reading is captured as a baseline
  /// rather than treated as a transition even if it happens to already be
  /// severe — same "don't announce what was already true" rule
  /// WiFiConnectionChannel's lastKnownSSID follows.
  bool? _lastWeatherWasSevere;
  NowPlayingSnapshot? _lastNowPlaying;
  AudioRouteSnapshot? _lastAudioRoute;

  // _targetContentSize flips to _collapsedSize the instant _collapse() sets
  // _state to `collapsing` — synchronous, no animation. _contentTransition's
  // fade-out is not: it takes the whole collapse clock to reach 0. Using
  // _targetContentSize directly as the expanded overlay's box during that
  // window sized it for the *collapsed* pill while still trying to render
  // full expanded content — a RenderFlex overflow. This holds the last real
  // expanded/call size so the fading-out overlay keeps its correct canvas
  // until the fade (not just the state flag) actually finishes.
  Size _lastExpandedContentSize = _expandedSize;

  /// AnimatedSwitcher keys its transitioning children on the top activity's
  /// id (see _crossFadedContent) — but a `Timer`-driven activity that
  /// appears and disappears fast enough (a screenshot's screen-capture blip
  /// added/removed ~20ms apart, say) can make the *same* id reappear while
  /// the previous instance of that same id is still mid-exit from an earlier
  /// transition. AnimatedSwitcher ends up with two entries carrying the same
  /// key — "Duplicate keys found" — since it doesn't expect a key it's
  /// currently animating out to be handed back to it as a new child. Tagging
  /// each genuine identity change with an incrementing generation makes
  /// every entry's key unique regardless of how fast the same id cycles
  /// through, so there's never a collision to crash on.
  String? _lastTopId;
  ActivityPriority? _lastTopPriority;

  /// How the call pill is involved in the swap that is playing, if it is (see [_CallSwap]).
  _CallSwap _callSwap = _CallSwap.none;
  bool _lastCallEnded = false;

  /// The screenshot pill is handing back to what was under it: its content lifts away while that rises.
  bool _screenshotLeave = false;

  /// Whether the swap in flight covers what was showing (something more
  /// important arrived), uncovers it (that thing ended), or is a plain swap.
  _SwapKind _swapKind = _SwapKind.plain;
  int _topIdGeneration = 0;

  static const ActivitySurface _ringingSurface = ActivitySurface(background: ringingBackground, edge: ringingBorder);

  /// The last non-black surface, so the edge keeps its colour while it fades out.
  ActivitySurface _lastSurface = _ringingSurface;

  /// Starts true to match _dotsCompactTransition's own starting value (0,
  /// i.e. "home") — the battery fallback really is what's showing before
  /// anything else has ever registered, so there's nothing to animate on
  /// the very first build.
  bool _lastIsHomeState = true;

  @override
  void initState() {
    super.initState();
    _stack.addListener(_onStackChanged);
    // Any click that lands outside this window — the window IS the pill, so
    // that's any click elsewhere on the screen — should dismiss an
    // open-but-not-interactive pill, same as it timing out on its own.
    IslandWindowChannel.setOutsideClickHandler(_handleOutsideClick);
    // Connecting/disconnecting a display (notched MacBook <-> external
    // monitor) or a resolution change lands here live — no restart needed.
    IslandWindowChannel.setScreenChangeHandler(_handleScreenChange);
    // Hardware media keys, reported regardless of window focus (see
    // NowPlayingChannel.swift) — only acted on while Now Playing is
    // actually the visible activity; see _handleMediaKey.
    NowPlayingProvider.setMediaKeyHandler(_handleMediaKey);
    _bootstrap();
  }

  @override
  void dispose() {
    _stack.removeListener(_onStackChanged);
    IslandWindowChannel.setOutsideClickHandler(null);
    IslandWindowChannel.setScreenChangeHandler(null);
    NowPlayingProvider.setMediaKeyHandler(null);
    _focusNode.dispose();
    _contentTransition.dispose();
    _dotsCompactTransition.dispose();
    _microphoneIndicator.dispose();
    _cameraIndicator.dispose();
    _screenCaptureIndicator.dispose();
    _calls.dispose();
    _callSubscription?.cancel();
    CallSimulator.stop();
    _autoCollapseTimer?.cancel();
    _nowPlayingVisibility.dispose();
    _batterySubscription?.cancel();
    _nowPlayingSubscription?.cancel();
    _lockCard.dispose();
    _audioRouteSubscription?.cancel();
    _bluetoothBatterySubscription?.cancel();
    _bluetoothClassicSubscription?.cancel();
    _microphoneActivitySubscription?.cancel();
    _cameraActivitySubscription?.cancel();
    _screenCaptureActivitySubscription?.cancel();
    _clockAwarenessSubscription?.cancel();
    _wifiConnectionSubscription?.cancel();
    _weatherSubscription?.cancel();
    _calamityAlertSubscription?.cancel();
    _hoverIntentTimer?.cancel();
    _shelfHoverGuardTimer?.cancel();
    _shelfSubscription?.cancel();
    _screenshotSubscription?.cancel();
    _downloadSubscription?.cancel();
    for (final t in _doneTimers.values) {
      t.cancel();
    }
    _standaloneTimer?.cancel();
    _hoverHoldTimer?.cancel();
    _morphClear?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final screen = await IslandWindowChannel.notchGeometry();

    // Real Now Playing only appears once something is actually playing
    // somewhere — unlike Battery, there's no "always register a default"
    // case here, and no recency race to guard against: two real providers
    // trading the top slot by whichever last became relevant is the
    // intended behavior (§03), not a bug to defend against like the old
    // fake-demo-vs-Battery race was.
    _lockCard.start();
    _nowPlayingSubscription = NowPlayingProvider.updates.listen((snapshot) {
      _lastNowPlaying = snapshot;
      _lockCard.nowPlaying(snapshot);
      _refreshDashboardTasks();
    });
    // A second, independent provider (CoreAudio) — only relevant to
    // re-render Now Playing's "via AirPods Pro" line, never gates whether
    // Now Playing itself is registered.
    _audioRouteSubscription = AudioRouteProvider.updates.listen((route) {
      _lastAudioRoute = route;
      _lockCard.audioRoute(route);
      _refreshDashboardTasks();
    });

    _batterySubscription = BatteryProvider.updates.listen(
      (snapshot) => _updateDashboard((d) => d.copyWith(battery: snapshot)),
    );

    // Only the standard GATT Battery Service — an empty list (nothing
    // connected reports battery this way) is real and common, not an error;
    // same null/empty-means-absent gating as Now Playing above.
    _bluetoothBatterySubscription = BluetoothBatteryProvider.updates.listen((devices) {
      _updateDashboard((d) => d.copyWith(bluetooth: sortedByBatteryAscending(devices)));
      _detectBluetoothConnectionChanges(devices);
    });

    // Classic accessories (headphones, earbuds, speakers) never appear in
    // the CoreBluetooth-based stream above at all — see
    // BluetoothClassicChannel.swift for why. IOBluetooth hands over discrete
    // connect/disconnect events directly, so unlike the snapshot-diffing
    // above, this just forwards each one straight to the same notification
    // slot. Battery (see the provider and the native side for where it
    // actually comes from) rides along on the same event when a connect
    // happened to have one available.
    _bluetoothClassicSubscription = BluetoothClassicProvider.updates.listen((event) {
      _stack.register(
        buildBluetoothConnectionActivity(
          deviceName: event.name,
          connected: event.connected,
          batteryPercent: event.batteryPercent,
        ),
      );
    });

    _calls.onSessionsChanged = _refreshDashboardTasks;
    _callSubscription = CallProvider.updates.listen(_calls.handle);
    // Debug builds only: `curl 'localhost:48877/?state=incoming&name=Aarav Mehta&app=FaceTime'`
    // plays any call state without a real call (see call_simulator.dart).
    CallSimulator.start(
      _calls.handle,
      setView: _simulateView,
      onScreenshot: ScreenshotControl.ingest,
      setHover: (on) => on ? _handleHoverEnter() : _handleHoverExit(),
    );

    _microphoneActivitySubscription = MicrophoneActivityProvider.updates.listen(_microphoneIndicator.handle);
    _cameraActivitySubscription = CameraActivityProvider.updates.listen(_cameraIndicator.handle);
    _screenCaptureActivitySubscription = ScreenCaptureActivityProvider.updates.listen((active) {
      _screenCaptureIndicator.handle(active);
      // A capture may be a screenshot: its picture shows up in the screenshot folder a moment later.
      if (active) unawaited(ScreenshotControl.lookForNew());
    });

    _clockAwarenessSubscription = ClockAwarenessProvider.updates.listen((snapshot) {
      _lastClockAwarenessSnapshot = snapshot;
      _refreshRingingTimerActivity(snapshot);
      _detectAlarmChanges(snapshot.alarms);
      final nextAlarm = nextAlarmFrom(snapshot.alarms, DateTime.now());
      _updateDashboard((d) => d.copyWith(nextAlarm: nextAlarm, clearNextAlarm: nextAlarm == null));
      _refreshDashboardTasks();
    });

    // Same discrete-event shape as BluetoothClassicProvider above — native
    // already hands over distinct join/leave events, nothing to diff here.
    _wifiConnectionSubscription = WiFiConnectionProvider.updates.listen((event) {
      // A leave followed by a join is two events; the later one wins. A
      // network that was left with nothing joined after it reads as "No Wi-Fi".
      _updateDashboard(
        (d) => d.copyWith(
          wifi: DashboardWiFi(name: event.name, connected: event.connected),
        ),
      );
      // The state that already held at launch updates the dashboard quietly.
      if (event.isBaseline) return;
      _stack.register(buildWiFiConnectionActivity(networkName: event.name, connected: event.connected));
    });

    _weatherSubscription = WeatherProvider.updates.listen((snapshot) {
      _updateDashboard((d) => d.copyWith(weather: snapshot));
      final wasSevere = _lastWeatherWasSevere;
      _lastWeatherWasSevere = snapshot.isSevere;
      // Only the transition into severe fires the P2 alert — see
      // _lastWeatherWasSevere's own doc comment.
      if (snapshot.isSevere && wasSevere == false) {
        _stack.register(buildSevereWeatherAlertActivity(snapshot));
      }
    });

    // Native sends the complete in-flight list on every change. A finished
    // event always precedes the final empty list, so the completed card
    // registers first and the progress card leaves from beneath it.
    _downloadSubscription = DownloadProvider.updates.listen((event) {
      switch (event) {
        case DownloadsActive(:final transfers):
          _downloadTransfers = transfers;
          _refreshDashboardTasks();
        case DownloadFinished(
          :final name,
          :final operation,
          :final completed,
          :final path,
          :final sizeBytes,
          :final kind,
        ):
          if (completed) {
            _addDoneDownload(name: name, operation: operation, path: path, sizeBytes: sizeBytes, kind: kind);
          }
      }
    });

    _calamityAlertSubscription = CalamityAlertProvider.updates.listen((alert) {
      if (_seenCalamityAlertIds.add(alert.id)) {
        _stack.register(buildCalamityAlertActivity(alert));
      }
    });

    // Native already hands over one complete reading per state change (see
    // ShelfSnapshot's own doc comment) — nothing to diff, just register or
    // remove on every tick. `shelf` tier always wins outright, so there's
    // no priority contest to referee the way _refreshDashboardTasks
    // has to for the shared clock slot.
    //
    // An empty snapshot with a real ShelfEmptyReason (a successful
    // drag-out, or dropping the item back onto the island to delete it —
    // see ShelfSnapshot.emptyReason's own doc comment) does NOT remove the
    // activity immediately: shelf_activity.dart's own exit animation needs
    // to actually play against real, still-registered content first (see
    // buildShelfActivity's own doc comment for the full sequencing) — this
    // listener only calls _finishShelfExit (the actual removal + collapse)
    // once that animation's own onExitAnimationComplete callback fires. A
    // reason-less empty snapshot (launch, or an explicit ShelfControl.clear
    // with nothing worth animating) has nothing to wait on, so it still
    // removes immediately, same as before.
    _shelfSubscription = ShelfProvider.updates.listen((snapshot) {
      if (snapshot.isEmpty) {
        _shelfItemName = null;
      } else if (!snapshot.isDragging && !snapshot.pendingDelete && snapshot.displayName != _shelfItemName) {
        _shelfItemName = snapshot.displayName;
        _guardShelfHover();
      }
      if (snapshot.isEmpty && snapshot.emptyReason == null) {
        _finishShelfExit();
      } else {
        _stack.register(buildShelfActivity(snapshot, onExitAnimationComplete: _finishShelfExit));
      }
    });

    // A new screenshot covers whatever is up (the Shelf for 5 seconds if it is holding something, anything
    // else for 30) and the stack hands back afterwards; the copy it holds goes when it leaves (see
    // _onStackChanged). A drop back on the island or a drag-out ends it at once.
    _screenshotSubscription = ScreenshotProvider.updates.listen((snapshot) {
      if (snapshot.isNone) {
        // Handed to another app or deleted: the pill plays a short closing beat (a check, the bin closing)
        // before it goes; anything else (the time ran out, Show in Finder) just takes it off.
        final last = _lastScreenshot;
        final how = switch (snapshot.reason) {
          ScreenshotGoneReason.draggedOut => ScreenshotExit.draggedOut,
          ScreenshotGoneReason.deleted => ScreenshotExit.deleted,
          null => null,
        };
        if (how != null && last != null && _screenshotHeld) {
          _screenshotExiting = true;
          _stack.register(buildScreenshotActivity(last.leaving(how), window: ScreenshotTiming.standalone));
          return;
        }
        _dropScreenshot();
        return;
      }
      _lastScreenshot = snapshot;
      _screenshotExiting = false;
      if (!_screenshotHeld || snapshot.name != _screenshotName) {
        _screenshotHeld = true;
        _screenshotName = snapshot.name;
        _screenshotWindow = _shelfItemName != null ? ScreenshotTiming.overShelf : ScreenshotTiming.standalone;
      }
      _stack.register(buildScreenshotActivity(snapshot, window: _screenshotWindow));
      // The pill is up, covering the screen-capture banner: the banner is done (it does not come back when the
      // pill ends).
      _screenCaptureIndicator.release();
    });

    if (!mounted) return;
    setState(() => _screen = screen);
    await _applyFrame(animated: false);
  }

  /// The screenshot is gone (dragged out, deleted, or its copy cleared): take its pill off, and fold the
  /// island back if that pill was what it had open.
  void _dropScreenshot() {
    _screenshotExiting = false;
    _lastScreenshot = null;
    _screenshotHeld = false;
    _screenshotName = null;
    final wasShowing = _stack.top?.id == screenshotActivityId;
    _stack.remove(screenshotActivityId);
    if (wasShowing && (_state == LifecycleState.expanded || _state == LifecycleState.interactive)) {
      _collapse();
    }
  }

  /// The actual "the Shelf is really gone now" step — removes it from the
  /// stack and, if it was the thing actually expanded, collapses the
  /// island. Called either immediately (a reason-less empty snapshot has
  /// nothing to wait on) or once shelf_activity.dart's own exit animation
  /// finishes playing (see the Shelf listener's own doc comment, just
  /// above, for the full sequencing).
  ///
  /// Collapsing specifically on the Shelf emptying while it was expanded —
  /// a successful drag-out (the item just moved to wherever it was
  /// dropped) or a delete both mean there's nothing left worth looking at,
  /// so lingering expanded reads as stuck rather than intentional
  /// (confirmed live as a real gap). Guarded on the Shelf specifically
  /// still being _stack.top (not just "is the island expanded at all"):
  /// if something else already preempted the Shelf's own expanded view by
  /// the time this runs (in practice nothing outranks `shelf`, but a
  /// stale/out-of-order call racing a fresh drag-in is still worth not
  /// acting on blindly), this shouldn't collapse whatever's showing now on
  /// the Shelf's behalf.
  void _finishShelfExit() {
    final wasShowingShelf = _stack.top?.id == 'shelf';
    _stack.remove('shelf');
    if (wasShowingShelf && (_state == LifecycleState.expanded || _state == LifecycleState.interactive)) {
      _collapse();
    }
  }

  /// Diffs successive battery-list snapshots into connect/disconnect
  /// notifications — no separate native channel needed, since a device
  /// joining or leaving the tracked set is exactly what a name appearing or
  /// disappearing from this list means. If both happen in the same tick,
  /// the disconnect wins the (single, shared) notification slot — arbitrary,
  /// but a real simultaneous connect+disconnect is not a case worth
  /// engineering around.
  void _detectBluetoothConnectionChanges(List<BluetoothDeviceBattery> devices) {
    final currentNames = devices.map((d) => d.name).toSet();
    final previousNames = _lastBluetoothDeviceNames;
    _lastBluetoothDeviceNames = currentNames;
    if (previousNames == null) return;

    final disconnected = previousNames.difference(currentNames);
    if (disconnected.isNotEmpty) {
      _stack.register(buildBluetoothConnectionActivity(deviceName: disconnected.first, connected: false));
      return;
    }
    final connected = currentNames.difference(previousNames);
    if (connected.isNotEmpty) {
      final name = connected.first;
      // The device that just connected is in this same snapshot — its
      // current reading, not a lookup anywhere else.
      final percent = devices.where((d) => d.name == name).firstOrNull?.batteryPercent;
      _stack.register(buildBluetoothConnectionActivity(deviceName: name, connected: true, batteryPercent: percent));
    }
  }

  /// Diffs successive alarm-list snapshots into created/deleted/edited/
  /// enabled/disabled alerts — same shape as
  /// [_detectBluetoothConnectionChanges] above, for the same reason:
  /// there's no native push for "an alarm was just created," only polled
  /// snapshots of what currently exists (see
  /// ClockPreferencesReader.alarms()'s own doc comment). An edit or a
  /// toggle is its own case, not folded into created/deleted — confirmed
  /// live that changing an existing alarm's time (or flipping its
  /// enabled switch) keeps its own id unchanged, so either is invisible
  /// to a plain id-set difference; only comparing the two alarms *with
  /// the same id* field-by-field can catch either. The time-edit check is
  /// scoped to hour/minute specifically (explicitly requested as "just
  /// for time changes") — a title edit deliberately doesn't trigger it.
  ///
  /// The enabled/disabled check has one deliberate exclusion: a one-off
  /// (non-repeating) alarm auto-disables itself the instant it actually
  /// fires — confirmed live, MTAlarmEnabled flips straight from 1 to 0
  /// right as it rings — which would otherwise look identical to the
  /// user flipping the switch off themselves. [_looksLikeAutoDisable]
  /// filters that out by checking whether the disable landed within a
  /// minute of the alarm's own scheduled hour:minute — a real user
  /// toggle essentially never coincides with that exact window, so this
  /// is a safe (if not airtight) heuristic, not a guarantee.
  ///
  /// If more than one kind of change lands in the same poll tick, the
  /// single shared alert slot picks one in this priority order —
  /// deletion, then edit, then enabled/disabled, then creation — same
  /// arbitrary-but-acceptable tiebreak shape Bluetooth's own version
  /// already makes for a simultaneous connect+disconnect.
  void _detectAlarmChanges(List<ClockAlarm> alarms) {
    final currentById = {for (final alarm in alarms) alarm.id: alarm};
    final previousById = _lastAlarmsById;
    _lastAlarmsById = currentById;
    if (previousById == null) return;

    final deletedIds = previousById.keys.toSet().difference(currentById.keys.toSet());
    if (deletedIds.isNotEmpty) {
      _stack.register(buildAlarmAlertActivity(alarm: previousById[deletedIds.first]!, kind: AlarmChangeKind.deleted));
      return;
    }

    final sharedIds = currentById.keys.toSet().intersection(previousById.keys.toSet());
    for (final id in sharedIds) {
      final before = previousById[id]!;
      final after = currentById[id]!;
      if (before.hour != after.hour || before.minute != after.minute) {
        _stack.register(buildAlarmAlertActivity(alarm: after, kind: AlarmChangeKind.edited));
        return;
      }
    }
    for (final id in sharedIds) {
      final before = previousById[id]!;
      final after = currentById[id]!;
      if (before.enabled == after.enabled) continue;
      if (!after.enabled && _looksLikeAutoDisable(after)) continue;
      _stack.register(
        buildAlarmAlertActivity(alarm: after, kind: after.enabled ? AlarmChangeKind.enabled : AlarmChangeKind.disabled),
      );
      return;
    }

    final createdIds = currentById.keys.toSet().difference(previousById.keys.toSet());
    if (createdIds.isNotEmpty) {
      _stack.register(buildAlarmAlertActivity(alarm: currentById[createdIds.first]!, kind: AlarmChangeKind.created));
    }
  }

  /// Within a minute either side of the alarm's own scheduled time — see
  /// [_detectAlarmChanges]'s own doc comment for why this specific window
  /// (not "just disabled" alone) is what distinguishes Clock's own
  /// post-fire auto-disable from the user actually flipping the switch.
  static bool _looksLikeAutoDisable(ClockAlarm alarm) {
    final now = DateTime.now();
    final scheduledToday = DateTime(now.year, now.month, now.day, alarm.hour, alarm.minute);
    return now.difference(scheduledToday).abs() <= const Duration(minutes: 1);
  }

  /// A plain register/remove, not diffed against a remembered previous value
  /// the way _detectAlarmChanges is — buildAlarmRingingActivity and
  /// buildTimerRingingActivity both return the exact same fixed-id Activity
  /// every call, so registering one again on every snapshot while still
  /// ringing is an idempotent update (ActivityStack.register replaces in
  /// place on a matching id), not a repeated arrival the way a fresh
  /// alarm-alert id would be.
  ///
  /// Split out from the old _refreshClockAwarenessActivity specifically so
  /// a ringing timer registers at `ringingEvent` tier (see
  /// buildTimerRingingActivity's own doc comment for why) instead of being
  /// just another candidate in [_refreshDashboardTasks]'s
  /// Stopwatch/Timer/Now-Playing contest at the ordinary `clock` tier — a
  /// ringing timer should preempt an Alert or Now Playing outright, not win
  /// a popularity contest against them.
  void _refreshRingingTimerActivity(ClockAwarenessSnapshot snapshot) {
    if (snapshot.isAlarmRinging) {
      _stack.register(
        buildTimerRingingActivity(
          snapshot,
          onDismiss: () => ClockAwarenessControl.ringingAction('stop'),
          onRepeat: () => ClockAwarenessControl.ringingAction('repeat'),
        ),
      );
    } else {
      _stack.remove('timer-ringing');
    }

    // Restored: the refactor that split out timer-ringing dropped this
    // registration, so a ringing scheduled alarm never reached the pill.
    if (snapshot.isScheduledAlarmRinging) {
      _stack.register(
        buildAlarmRingingActivity(
          alarm: _alarmFiringNow(snapshot.alarms),
          now: DateTime.now(),
          onSnooze: () => ClockAwarenessControl.ringingAction('snooze'),
          onStop: () => ClockAwarenessControl.ringingAction('stop'),
        ),
      );
    } else {
      _stack.remove('alarm-ringing');
    }
  }

  /// The alarm scheduled for this minute, if any — the ringing log line
  /// carries no alarm id, but an alarm rings at its own scheduled time.
  static ClockAlarm? _alarmFiringNow(List<ClockAlarm> alarms) {
    final now = DateTime.now();
    for (final alarm in alarms) {
      final scheduled = DateTime(now.year, now.month, now.day, alarm.hour, alarm.minute);
      if (now.difference(scheduled).abs() <= const Duration(minutes: 1)) return alarm;
    }
    return null;
  }

  /// Rebuilds the dashboard's task list from every provider's latest value and
  /// pushes it. The dashboard shows them all at once; it ranks them (see
  /// [sortTasks]) rather than letting one replace the others.
  void _refreshDashboardTasks() {
    final snapshot = _lastClockAwarenessSnapshot;
    final live = snapshot?.timers ?? const <ClockRunningTimer>[];
    // Back in Clock's running list means it's running again: no longer held.
    _pausedTimers.removeWhere((id, _) => live.any((t) => t.id == id));

    DateTime seen(String id) => _taskFirstSeen.putIfAbsent(id, () {
      // The first time a thing shows up it gets its standalone window.
      _standaloneExpiry[id] = DateTime.now().add(_windowFor(id));
      return DateTime.now();
    });
    final tasks = <DashboardTask>[];

    final nowPlaying = _lastNowPlaying;
    _nowPlayingVisibility.update(isPlaying: nowPlaying?.isPlaying ?? false);
    if (nowPlaying != null && !_nowPlayingVisibility.isHidden) {
      tasks.add(NowPlayingTask(startedAt: seen('now-playing'), snapshot: nowPlaying, route: _lastAudioRoute));
    }
    for (final timer in live) {
      tasks.add(TimerTask(startedAt: seen('timer:${timer.id}'), timer: timer));
    }
    for (final entry in _pausedTimers.entries) {
      tasks.add(
        TimerTask(startedAt: seen('timer:${entry.key}'), timer: entry.value.timer, paused: !entry.value.resuming),
      );
    }
    final stopwatch = snapshot?.stopwatch;
    if (stopwatch != null) tasks.add(StopwatchTask(startedAt: seen('stopwatch'), stopwatch: stopwatch));
    for (final transfer in _downloadTransfers) {
      tasks.add(DownloadTask(startedAt: seen('download:${transfer.id}'), transfer: transfer));
    }
    tasks.addAll(_doneDownloads);
    // A call that is still going keeps a tile for as long as it lasts. Its brief
    // pill is the call pill's own business, so it never opens a standalone card.
    for (final call in _calls.liveCalls) {
      tasks.add(CallTask(startedAt: _taskFirstSeen.putIfAbsent('call:${call.id}', DateTime.now), event: call));
    }

    final ids = {for (final t in tasks) t.id};
    _taskFirstSeen.removeWhere((id, _) => !ids.contains(id));
    _standaloneExpiry.removeWhere((id, _) => !ids.contains(id));
    if (_focusedTaskId != null && !ids.contains(_focusedTaskId)) _focusedTaskId = null;
    _updateDashboard((d) => d.copyWith(tasks: tasks, actions: _dashboardActions));
    _refreshStandalone();
  }

  /// The old priority queue, with a time limit. Each ongoing thing is also
  /// registered as its own standalone card in its usual tier (transfers at the
  /// alert tier; music, a timer or a stopwatch at the clock tier, decided by
  /// [resolveClockTierWinner]) but only while its window is open. When no
  /// window is open the dashboard, registered at the lowest tier, is on top.
  void _refreshStandalone() {
    final now = DateTime.now();
    bool open(String id) => id == _focusedTaskId || (_standaloneExpiry[id]?.isAfter(now) ?? false);
    final snapshot = _lastClockAwarenessSnapshot;

    // Transfers.
    if (_downloadTransfers.any((t) => open('download:${t.id}'))) {
      _stack.register(buildDownloadActivity(_downloadTransfers, onControlPressed: _touchStandalone));
    } else {
      _stack.remove('downloads');
    }

    // Music / timer / stopwatch share the clock tier: one winner.
    final nowPlaying = _lastNowPlaying;
    final musicOpen = nowPlaying != null && !_nowPlayingVisibility.isHidden && open('now-playing');
    final timers = [
      for (final t in snapshot?.timers ?? const <ClockRunningTimer>[])
        if (open('timer:${t.id}')) t,
    ];
    final stopwatchOpen = snapshot?.stopwatch != null && open('stopwatch');
    final soonest = timers.isEmpty ? null : timers.first;
    final focusedWinner = switch (_focusedTaskId) {
      'now-playing' when musicOpen => ClockTierWinner.nowPlaying,
      'stopwatch' when stopwatchOpen => ClockTierWinner.stopwatch,
      final id? when id.startsWith('timer:') && soonest != null => ClockTierWinner.timer,
      _ => null,
    };
    final winner =
        focusedWinner ??
        (_timerHeldByPause && soonest != null
            ? ClockTierWinner.timer
            : resolveClockTierWinner(
                hasStopwatch: stopwatchOpen,
                timerRemaining: soonest?.remaining,
                nowPlayingVisible: musicOpen,
              ));

    switch (winner) {
      case ClockTierWinner.stopwatch:
      case ClockTierWinner.timer:
        final view = winner == ClockTierWinner.timer ? ClockAwarenessView.timer : ClockAwarenessView.stopwatch;
        if (view != _lastClockAwarenessView) _clockAwarenessViewGeneration++;
        _lastClockAwarenessView = view;
        _stack.remove('now-playing');
        final shown = ClockAwarenessSnapshot(
          isAlarmRinging: snapshot!.isAlarmRinging,
          timers: timers,
          stopwatch: stopwatchOpen ? snapshot.stopwatch : null,
          alarms: snapshot.alarms,
          isScheduledAlarmRinging: snapshot.isScheduledAlarmRinging,
        );
        _stack.register(
          buildClockAwarenessActivity(
            shown,
            view,
            generation: _clockAwarenessViewGeneration,
            onTimerPauseRequested: () {
              _timerHeldByPause = true;
              // So the dashboard keeps the paused timer too.
              if (soonest != null) {
                _pausedTimers[soonest.id] = _PausedTimer(
                  ClockRunningTimer(
                    id: soonest.id,
                    remaining: soonest.currentRemaining(),
                    title: soonest.title,
                    duration: soonest.duration,
                  ),
                );
              }
              _touchStandalone();
            },
            onTimerCancelRequested: () {
              _timerHeldByPause = false;
              if (soonest != null) _pausedTimers.remove(soonest.id);
              _touchStandalone();
            },
            onTimerResumeRequested: () {
              _timerHeldByPause = false;
              if (soonest != null) {
                final held = _pausedTimers[soonest.id];
                if (held != null) _pausedTimers[soonest.id] = _PausedTimer(held.timer, resuming: true);
              }
              _touchStandalone();
            },
          ),
        );
      case ClockTierWinner.nowPlaying:
        _lastClockAwarenessView = null;
        _stack.remove('clock-awareness-$_clockAwarenessViewGeneration');
        _stack.register(
          buildNowPlayingActivity(nowPlaying!, audioRoute: _lastAudioRoute, onControlPressed: _touchStandalone),
        );
      case ClockTierWinner.none:
        _lastClockAwarenessView = null;
        _stack.remove('clock-awareness-$_clockAwarenessViewGeneration');
        _stack.remove('now-playing');
    }
    _scheduleStandaloneTimer();
  }

  /// Wakes up when the next window closes, so the pill can shift to the
  /// dashboard. While the card is open (expanded) or being pointed at, the
  /// window is renewed instead, so it never changes under the user.
  void _scheduleStandaloneTimer() {
    _standaloneTimer?.cancel();
    final now = DateTime.now();
    DateTime? next;
    for (final expiry in _standaloneExpiry.values) {
      if (expiry.isAfter(now) && (next == null || expiry.isBefore(next))) next = expiry;
    }
    if (next == null) return;
    _standaloneTimer = Timer(next.difference(now) + const Duration(milliseconds: 30), () {
      if (!mounted) return;
      // Only the pointer resting on the pill holds a card past its window; an
      // expanded card that nobody is pointing at moves on like a collapsed one.
      final open = _isHovering;
      // This fires just after a window closed, so renew the ones that have only
      // just run out, not just those still open.
      if (open) _extendStandalone(grace: const Duration(seconds: 1));
      _refreshStandalone();
    });
  }

  /// Restarts the window of everything that is currently showing as a card
  /// (or ran out less than [grace] ago).
  void _extendStandalone({Duration grace = Duration.zero}) {
    final now = DateTime.now();
    for (final id in _standaloneExpiry.keys.toList()) {
      if (_standaloneExpiry[id]!.isAfter(now.subtract(grace))) _standaloneExpiry[id] = now.add(_windowFor(id));
    }
    final done = _latestDownloadComplete;
    if (done != null && _stack.top?.id == done.id) _stack.register(done);
    _scheduleStandaloneTimer();
  }

  /// A button press on a standalone card: restart its window and the island's
  /// auto-collapse countdown.
  void _touchStandalone() {
    _extendStandalone();
    _startAutoCollapseTimer();
  }

  /// A dashboard tile was clicked (not one of its buttons): open that task's
  /// own expanded card. It holds while the pointer is on it and for the usual
  /// idle time after, then the island collapses straight to the dashboard.
  void _focusTask(DashboardTask task, Rect tile) {
    // A call has no card of its own to open: a click on its tile opens the call's app.
    if (task is CallTask) {
      _callTileAction(task, CallAction.open);
      return;
    }
    _focusedTaskId = task.id;
    // The card grows out of the tile that was clicked (canvas → pill coordinates).
    _morphFrom = tile.shift(const Offset(6, 6));
    _morphClear?.cancel();
    _morphClear = Timer(IslandMotion.activitySwapDuration + const Duration(milliseconds: 80), () => _morphFrom = null);
    if (task is DownloadDoneTask) {
      final done = _latestDownloadComplete;
      if (done != null) _stack.register(done);
    }
    _refreshStandalone();
    _startAutoCollapseTimer();
  }

  void _callTileAction(CallTask task, CallAction action) {
    unawaited(_calls.press(task.event, action));
    _startAutoCollapseTimer();
  }

  late final DashboardActions _dashboardActions = DashboardActions(
    onInteraction: _startAutoCollapseTimer,
    onTimerPause: _pauseTimer,
    onTimerResume: _resumeTimer,
    onTimerCancel: _cancelTimer,
    onDownloadDoneHover: _hoverDone,
    onDownloadDoneDismiss: _dismissDone,
    onTaskTap: _focusTask,
    onCallAction: _callTileAction,
  );

  void _pauseTimer(TimerTask task) {
    final t = task.timer;
    // A genuine freeze: capture the remaining time as a plain value (no
    // `asOf`) so the countdown and bar hold still instead of extrapolating.
    _pausedTimers[t.id] = _PausedTimer(
      ClockRunningTimer(id: t.id, remaining: t.currentRemaining(), title: t.title, duration: t.duration),
    );
    ClockAwarenessControl.pauseTimer();
    _refreshDashboardTasks();
    _startAutoCollapseTimer();
  }

  void _resumeTimer(TimerTask task) {
    final id = task.timer.id;
    final held = _pausedTimers[id];
    if (held == null) return;
    // Clock's Pause button is a toggle. Keep the frozen tile (now showing
    // Pause) until Clock lists the timer as running again, or a few seconds
    // pass, so it never flashes away in between.
    _pausedTimers[id] = _PausedTimer(held.timer, resuming: true);
    ClockAwarenessControl.pauseTimer();
    Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_pausedTimers[id]?.resuming ?? false) {
        _pausedTimers.remove(id);
        _refreshDashboardTasks();
      }
    });
    _refreshDashboardTasks();
    _startAutoCollapseTimer();
  }

  void _cancelTimer(TimerTask task) {
    _pausedTimers.remove(task.timer.id);
    ClockAwarenessControl.cancelTimer();
    _refreshDashboardTasks();
    _startAutoCollapseTimer();
  }

  /// Collapsing ends every hold, so a timer paused here shows whatever Clock
  /// really says the next time the card opens.
  void _releasePausedTimers() {
    if (_pausedTimers.isEmpty) return;
    _pausedTimers.clear();
    _refreshDashboardTasks();
  }

  void _addDoneDownload({
    required String name,
    required TransferOperation operation,
    String? path,
    int? sizeBytes,
    String? kind,
  }) {
    final key = '${_doneCounter++}';
    _doneDownloads.add(
      DownloadDoneTask(
        startedAt: DateTime.now(),
        key: key,
        name: name,
        operation: operation,
        path: path,
        sizeBytes: sizeBytes,
        kindDescription: kind,
      ),
    );
    _startDoneTimer(key, _downloadDoneHold);
    _refreshDashboardTasks();
    // The standalone "complete" card, at the alert tier, as before. Pressing its Show in Finder ends it (and the
    // finished tile) a moment later, as for a screenshot: the user has gone to Finder.
    late final Activity card;
    card = buildDownloadCompleteActivity(
      name: name,
      operation: operation,
      path: path,
      sizeBytes: sizeBytes,
      kind: kind,
      onControlPressed: _touchStandalone,
      onRevealed: () {
        if (!mounted) return;
        _removeDone(key);
        final wasShowing = _stack.top?.id == card.id;
        _stack.remove(card.id);
        if (wasShowing && (_state == LifecycleState.expanded || _state == LifecycleState.interactive)) {
          _collapse();
        }
      },
    );
    _latestDownloadComplete = card;
    _stack.register(card);
  }

  void _startDoneTimer(String key, Duration hold) {
    _doneTimers[key]?.cancel();
    _doneDeadlines[key] = DateTime.now().add(hold);
    _doneTimers[key] = Timer(hold, () => _removeDone(key));
  }

  void _removeDone(String key) {
    _doneTimers.remove(key)?.cancel();
    _doneDeadlines.remove(key);
    _doneRemainingWhileHovered.remove(key);
    final had = _doneDownloads.any((t) => t.key == key);
    _doneDownloads.removeWhere((t) => t.key == key);
    if (had && mounted) _refreshDashboardTasks();
  }

  /// Over the finished tile the hold stands still; leaving it resumes with
  /// whatever was left (at least a moment, so it never vanishes under the
  /// pointer as it leaves).
  void _hoverDone(DownloadDoneTask task, bool hovering) {
    final key = task.key;
    if (!_doneDownloads.any((t) => t.key == key)) return;
    if (hovering) {
      final deadline = _doneDeadlines[key];
      if (deadline != null) _doneRemainingWhileHovered[key] = deadline.difference(DateTime.now());
      _doneTimers.remove(key)?.cancel();
    } else {
      final left = _doneRemainingWhileHovered.remove(key);
      if (left != null) {
        _startDoneTimer(key, left < const Duration(seconds: 1) ? const Duration(seconds: 1) : left);
      }
    }
  }

  /// "Show in Finder" was clicked: the tile has done its job.
  void _dismissDone(DownloadDoneTask task) => _removeDone(task.key);

  /// When the alert on top (if it is one) will age out; see [HoldCue].
  DateTime? _alertDeadline;

  /// The stack runs a brief pill's timer only while it is on top (registering it
  /// again, as the view changing does, starts it over); the countdown cue reads
  /// the same deadline so the two can never disagree.
  void _trackAlertDeadline() {
    final top = _stack.top;
    _alertDeadline = top == null ? null : _stack.deadlineOf(top.id);
  }

  /// When whatever is on top hands back to what is underneath, if it is on a
  /// timer (a brief alert or a standalone task card). Null otherwise: the
  /// dashboard, the Shelf, a ringing alarm, a card opened by clicking a tile.
  DateTime? _topDeadline(Activity top) {
    if (top.autoDismissAfter != null) return _alertDeadline;
    if (_focusedTaskId != null) return null;
    DateTime? latest(Iterable<MapEntry<String, DateTime>> entries) {
      DateTime? out;
      for (final e in entries) {
        if (out == null || e.value.isAfter(out)) out = e.value;
      }
      return out;
    }

    if (top.id == 'now-playing') return _standaloneExpiry['now-playing'];
    if (top.id == 'downloads') return latest(_standaloneExpiry.entries.where((e) => e.key.startsWith('download:')));
    if (top.id.startsWith('clock-awareness')) {
      return latest(_standaloneExpiry.entries.where((e) => e.key.startsWith('timer:') || e.key == 'stopwatch'));
    }
    return null;
  }

  void _onStackChanged() {
    _trackAlertDeadline();
    // The screenshot's time ran out: its copy is deleted. (A drag-out or a drop back already cleared it.)
    if (_screenshotHeld && !_stack.entries.any((a) => a.id == screenshotActivityId)) {
      _screenshotHeld = false;
      _screenshotExiting = false;
      _lastScreenshot = null;
      _screenshotName = null;
      unawaited(ScreenshotControl.clear());
    }
    setState(() {});
    // The Shelf coming back to the top under a pointer that never left (an
    // alert covering it just ended) opens it, as hovering would have.
    if (_stack.top?.id == 'shelf' &&
        _isHovering &&
        !_shelfHoverGuard &&
        (_state == LifecycleState.collapsed || _state == LifecycleState.hover)) {
      _expand();
    }
    // A glance-only pill (mic/camera/screen indicator) has no expanded view:
    // if one takes over while the island is open, fold back to the normal
    // size. When its banner times out the island shows whatever is underneath,
    // collapsed.
    if (_stack.top?.expandable == false &&
        (_state == LifecycleState.expanded || _state == LifecycleState.interactive)) {
      _collapse();
    }
  }

  void _handleScreenChange(NotchGeometry screen) {
    setState(() => _screen = screen);
    // A display swap isn't a UI-state transition — snap straight to the
    // correct spot rather than playing the expand/collapse motion for it.
    _applyFrame(animated: false);
  }

  // While collapsed, hover is cosmetic only — a mouse-over affordance, not
  // a trigger; expansion happens on click (see _handleTap). While expanded,
  // hover instead holds off the auto-collapse timer entirely (see
  // _startAutoCollapseTimer) for as long as the pointer stays over the
  // pill, so reading a longer countdown or scanning several lap rows never
  // gets cut off mid-read; leaving resumes the normal 5s countdown fresh,
  // same as any other "still relevant" interaction already does.
  //
  // The Shelf is the one exception, per the confirmed spec ("hovering over
  // the island will open the expanded view"): while it holds the top slot,
  // hover itself drives collapsed/hover straight to expanded — there is no
  // separate tap step (see _handleTap's own guard turning tap-to-expand off
  // entirely for this tier). Once expanded, it behaves exactly like every
  // other activity from here on: the same 5s-after-losing-hover
  // auto-collapse timer, the same instant-collapse on an outside click.
  void _handleHoverEnter() {
    _isHovering = true;
    _holdForPointer();
    if (_stack.top?.id == 'shelf') {
      if (!_shelfHoverGuard) _expandAfterHoverIntent('shelf');
      return;
    }
    // A screenshot opens the same way: pointing at it is enough, no click. (No guard is needed: it is
    // taken with the pointer somewhere else, unlike a drop onto the Shelf.)
    if (_stack.top?.id == screenshotActivityId) {
      _expandAfterHoverIntent(screenshotActivityId);
      return;
    }
    if (_state == LifecycleState.collapsed) {
      setState(() => _state = LifecycleState.hover);
    }
  }

  /// Opens the Shelf or the screenshot once the pointer has rested on it for [_hoverIntent]; leaving earlier
  /// cancels it.
  void _expandAfterHoverIntent(String id) {
    if (_state != LifecycleState.collapsed && _state != LifecycleState.hover) return;
    _hoverIntentTimer?.cancel();
    _hoverIntentTimer = Timer(_hoverIntent, () {
      _hoverIntentTimer = null;
      if (!mounted || !_isHovering || _stack.top?.id != id) return;
      if (id == 'shelf' && _shelfHoverGuard) return;
      if (_state == LifecycleState.collapsed || _state == LifecycleState.hover) _expand();
    });
  }

  /// A file has just landed: the pointer is already on the pill, so this
  /// arrival must not open the Shelf. See [_shelfHoverGuard].
  void _guardShelfHover() {
    _shelfHoverGuard = true;
    _shelfHoverGuardTimer?.cancel();
    _shelfHoverGuardTimer = Timer(const Duration(seconds: 10), () => _shelfHoverGuard = false);
  }

  void _handleHoverExit() {
    _hoverIntentTimer?.cancel();
    _hoverIntentTimer = null;
    _shelfHoverGuard = false;
    _shelfHoverGuardTimer?.cancel();
    _isHovering = false;
    _hoverHoldTimer?.cancel();
    _hoverHoldTimer = null;
    // Leaving starts every countdown over from full.
    _extendStandalone();
    _restartAlertClock();
    if (_state == LifecycleState.hover) {
      setState(() => _state = LifecycleState.collapsed);
    } else if (_state == LifecycleState.expanded) {
      _startAutoCollapseTimer();
    }
  }

  void _handleTap() {
    // Neither tier responds to the normal tap-to-expand gesture: a ringing
    // alarm/timer already owns the surface until the real external event
    // resolves (see clock_alarm_activity.dart's own doc comment), and the
    // Shelf has its own separate hover-to-see-detail / drag-to-remove
    // interaction model instead of tap-to-expand (see _handleHoverEnter and
    // ShelfChannel.swift).
    if (_stack.top?.id == 'shelf') return;
    if (_stack.top?.expandable == false) return;
    if (_state == LifecycleState.collapsed || _state == LifecycleState.hover) {
      _expand();
    }
  }

  /// The shared expand sequence — factored out of _handleTap so
  /// _handleHoverEnter's Shelf-only hover-to-expand case (see its own doc
  /// comment) can trigger the exact same transition without duplicating it.
  void _expand() {
    if (_stack.top?.expandable == false) return;
    setState(() => _state = LifecycleState.expanded);
    // Expanded is "deliberate enough" to take keyboard focus for its own
    // shortcuts (space, media keys) — .nonactivatingPanel means this still
    // never brings Islandia itself to the front over whatever app the
    // user was in.
    IslandWindowChannel.setInteractive(true);
    _focusNode.requestFocus();
    _contentTransition.forward();
    _applyFrame(animated: true);
    _startAutoCollapseTimer();
    // Opening a standalone card's expanded view restarts its window, and an
    // alert's own 3 s.
    _extendStandalone();
    _restartAlertClock(acknowledge: true);
  }

  /// Debug builds only: lets the call simulator open or close the island.
  void _simulateView(bool expanded) {
    if (expanded) {
      if (_state == LifecycleState.collapsed || _state == LifecycleState.hover) _expand();
    } else if (_state == LifecycleState.expanded || _state == LifecycleState.interactive) {
      _collapse();
    }
  }

  Timer? _hoverHoldTimer;

  /// Bumped when the view changes under a brief alert; see [_AlertNudge].
  int _alertNudge = 0;

  /// While the pointer rests on the pill nothing on it times out: the
  /// standalone windows and any brief alert start over now and keep starting
  /// over (once a second) until the pointer leaves.
  void _holdForPointer() {
    _extendStandalone();
    _restartAlertClock();
    _hoverHoldTimer?.cancel();
    _hoverHoldTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isHovering) return;
      _extendStandalone();
      _restartAlertClock();
    });
  }

  /// A brief alert (not a privacy banner, which has its own timing) counts
  /// its seconds again whenever the view changes while it is up.
  void _restartAlertClock({bool acknowledge = false}) {
    final top = _stack.top;
    if (top != null && top.autoDismissAfter != null) {
      // A screenshot's countdown runs on its own: neither opening or folding the card nor the pointer resting
      // on it or leaving it holds it or starts it over.
      if (top.id == screenshotActivityId) return;
      _stack.register(top);
      if (acknowledge) setState(() => _alertNudge++);
    }
  }

  void _handleOutsideClick() {
    if (_state == LifecycleState.expanded) {
      _collapse();
    }
  }

  /// A press that's relevant to whatever activity is currently showing
  /// (a playback control, cancelling a timer, a media key) — resets the
  /// auto-collapse clock, same as freshly expanding does. An irrelevant key
  /// (any regular letter) or a media key press while collapsed does not.
  ///
  /// If the pointer is still over the pill when this fires, collapsing is
  /// deferred rather than skipped outright — _handleHoverExit is what
  /// actually restarts a fresh countdown once the pointer leaves, but a
  /// short re-check here (rather than relying solely on that) means a
  /// timer already in flight when hovering begins still resolves itself
  /// correctly with nothing else needing to reschedule it in the meantime.
  void _startAutoCollapseTimer() {
    _autoCollapseTimer?.cancel();
    final delay = _stack.top?.id == screenshotActivityId ? _screenshotCollapseDelay : _autoCollapseDelay;
    _autoCollapseTimer = Timer(delay, () {
      if (_state != LifecycleState.expanded) return;
      if (_isHovering) {
        _startAutoCollapseTimer();
        return;
      }
      _collapse(automatic: true);
    });
  }

  /// Space toggles play/pause for Now Playing specifically — only reachable
  /// while this window is actually key (expanded/interactive; see
  /// _handleTap), so it can never compete with typing in another app the
  /// way a global keyboard monitor would.
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_stack.top?.id != 'now-playing') return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.space) return KeyEventResult.ignored;
    NowPlayingProvider.send(NowPlayingProvider.commandTogglePlayPause);
    _startAutoCollapseTimer();
    return KeyEventResult.handled;
  }

  /// Hardware media keys arrive here regardless of what's currently showing
  /// or focused (see NowPlayingChannel.swift). macOS already delivers the
  /// raw key press straight to whatever app owns the current Now Playing
  /// session — that's why F7/F8/F9 already control Spotify/Music/a browser
  /// tab with no Islandia involvement at all, on any Mac. Also calling
  /// NowPlayingProvider.send(...) here would issue a *second*, redundant
  /// command through MediaRemote on top of that — for a toggle, one that
  /// silently undoes itself (resume, then immediately re-pause), which is
  /// exactly the bug this replaced. So this only ever resets the
  /// auto-collapse clock — a real interaction, just not one Islandia needs
  /// to also act on — while Now Playing is actually the visible activity.
  void _handleMediaKey(String action) {
    if (_stack.top?.id != 'now-playing') return;
    if (_state != LifecycleState.expanded && _state != LifecycleState.interactive) return;
    _startAutoCollapseTimer();
  }

  /// [automatic] is the island folding away on its own after idling: unlike the
  /// user collapsing it, that does not start a brief pill's seconds over (an
  /// expanded call pill would otherwise last twice as long).
  void _collapse({bool automatic = false}) {
    _autoCollapseTimer?.cancel();
    IslandWindowChannel.setInteractive(false);
    _focusNode.unfocus();
    _contentTransition.reverse();
    // A timer held by pause only holds its tile for as long as the
    // expanded card stays open (see _pausedTimers' doc comment) —
    // collapsing, for any reason, is the one thing that unconditionally ends
    // the hold, letting whatever's actually true show once this expands again.
    _timerHeldByPause = false;
    // Collapsing closes a card opened from the dashboard: back to the
    // dashboard, collapsed.
    final hadFocus = _focusedTaskId != null;
    _focusedTaskId = null;
    _releasePausedTimers();
    if (hadFocus) _refreshStandalone();
    _extendStandalone();
    if (!automatic) _restartAlertClock(acknowledge: true);
    setState(() => _state = LifecycleState.collapsing);
    _applyFrame(animated: true, collapsing: true).then((_) {
      if (mounted) setState(() => _state = LifecycleState.collapsed);
    });
  }

  /// The size this state/activity combination is heading to (or already at).
  /// One fixed expanded size for every activity — a call, Now Playing,
  /// battery, a timer — rather than each activity picking its own; the pill
  /// never changes footprint just because a different activity took the top
  /// slot. Shared by [_applyFrame] (tells the native window what to animate
  /// to) and [build] (tells the content what canvas to lay itself out on) so
  /// the two can never disagree about what "expanded" currently means.
  Size get _targetContentSize {
    return switch (_state) {
      LifecycleState.collapsed || LifecycleState.hover || LifecycleState.collapsing => _collapsedSize,
      LifecycleState.expanded || LifecycleState.interactive => _expandedSize,
    };
  }

  Future<void> _applyFrame({required bool animated, bool collapsing = false}) async {
    // On collapse the content clears first; the window starts to contract a
    // beat later (see IslandMotion.collapseLeadIn).
    if (animated && collapsing) await Future<void>.delayed(IslandMotion.collapseLeadIn);
    if (!mounted) return;
    final screen = _screen;
    if (screen == null) return;
    final targetSize = _targetContentSize;
    final collapsed = collapsedFrame(screen, _collapsedSize);
    final frame = targetSize == _collapsedSize ? collapsed : expandedFrame(collapsed, targetSize);
    await IslandWindowChannel.animateToFrame(
      x: frame.left,
      y: frame.top,
      width: frame.width,
      height: frame.height,
      duration: !animated
          ? Duration.zero
          : (collapsing ? IslandMotion.collapseDuration : IslandMotion.expansionDuration),
      curve: collapsing ? IslandMotion.collapseCurvePoints : IslandMotion.expansionCurvePoints,
    );
  }

  /// A generic (not Now-Playing-specific) cross-fade for every activity, on
  /// two independent axes:
  ///  - collapsed↔expanded of the *same* activity, driven by [t]
  ///    (unchanged from before — elements exclusive to one side ease in/out
  ///    instead of expandedBuilder's full layout rendering at full opacity
  ///    the instant you tap, with only the growing clip mask gradually
  ///    *uncovering* already-finished content).
  ///  - one activity replacing another *while staying in the same state*
  ///    (Now Playing stopping and battery resuming its place, both
  ///    collapsed) — previously an instant swap, since nothing was watching
  ///    for the top activity's *identity* changing, only its lifecycle
  ///    state. AnimatedSwitcher, keyed on [top.id], fades that too.
  /// Not a true shared-element morph (the artwork doesn't slide/grow from
  /// its collapsed position to its expanded one, and swapping activities
  /// doesn't slide old content out while new content slides in — both would
  /// need every activity's content rewritten as one Stack with lerped
  /// Positioned geometry, a bigger follow-up), but it replaces every
  /// "sudden appearance" in the shell with an actual transition.
  Widget _crossFadedContent(BuildContext context, Activity top, Size contentSize) {
    final fades = IslandMotion.expansionFades(_contentTransition.value, _contentTransition.status);
    final showCollapsed = fades.collapsedOpacity > 0.0;
    final showExpanded = fades.expandedOpacity > 0.0;
    // See _topIdGeneration's doc comment — this, not top.id alone, is what
    // AnimatedSwitcher below keys its children on.
    final entryKey = ValueKey('${top.id}#$_topIdGeneration');
    // An activity whose two views are one layout that moves between them gets ONE layer for the whole
    // expand and collapse (see Activity.morphBuilder), eased like the expand itself.
    final morph = top.morphBuilder;
    if (morph != null) {
      final raw = _contentTransition.value;
      final eased = (_contentTransition.status == AnimationStatus.reverse ? kCurveCollapse : kCurveExpand).transform(
        raw,
      );
      return AnimatedSwitcher(
        duration: IslandMotion.activitySwapDuration,
        transitionBuilder: _swapTransitionBuilder,
        child: KeyedSubtree(key: entryKey, child: _sizedOverlay(morph(context, eased), _lastExpandedContentSize)),
      );
    }
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        if (showCollapsed)
          Transform.translate(
            offset: Offset(0, fades.collapsedDy),
            child: Opacity(
              opacity: fades.collapsedOpacity.clamp(0.0, 1.0),
              child: AnimatedSwitcher(
                duration: IslandMotion.activitySwapDuration,
                transitionBuilder: _swapTransitionBuilder,
                child: KeyedSubtree(
                  key: entryKey,
                  child: _sizedOverlay(top.collapsedBuilder(context, _state), _collapsedSize),
                ),
              ),
            ),
          ),
        if (showExpanded)
          Transform.translate(
            offset: Offset(0, fades.expandedDy),
            child: Opacity(
              opacity: fades.expandedOpacity.clamp(0.0, 1.0),
              child: AnimatedSwitcher(
                duration: IslandMotion.activitySwapDuration,
                transitionBuilder: _swapTransitionBuilder,
                child: KeyedSubtree(
                  key: entryKey,
                  child: _sizedOverlay(top.expandedBuilder(context, _state), contentSize),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// AnimatedSwitcher's own default transitionBuilder cross-fades: the
  /// outgoing and incoming child are both partially visible for the whole
  /// swap, opacities moving in opposite directions over the same window.
  /// That reads fine when the two look related (a number changing to a
  /// different number), but garbled when they're structurally unrelated —
  /// confirmed live specifically for the stopwatch↔timer handback (30/70
  /// lap-table layout vs. icon/countdown/bar layout), reported as visibly
  /// janky, not just a still-frame artifact.
  ///
  /// This instead fades each child within its own disjoint half of the
  /// animation: whichever one is *leaving* (its own AnimationStatus is
  /// reverse) fades out entirely across [0, 0.5], and whichever is
  /// *entering* (forward) fades in entirely across [0.5, 1] — so only one
  /// of the two is ever visibly non-zero-opacity at a time, a true
  /// sequential fade instead of a simultaneous cross-fade, at the same
  /// total IslandMotion.activitySwapDuration.
  ///
  /// Regression: AnimatedSwitcher calls transitionBuilder exactly once per
  /// entry, at creation — *before* it calls that entry's own
  /// controller.forward()/.reverse() (confirmed by reading
  /// animated_switcher.dart itself, then verifying empirically: a
  /// standalone probe of transitionBuilder's own `animation.status` at
  /// that single call showed AnimationStatus.dismissed for every entry,
  /// outgoing and incoming alike, every time, since neither call has run
  /// yet). Reading `animation.status` directly inside the builder body, as
  /// an earlier version of this did, therefore always saw `dismissed` and
  /// always misclassified the *incoming* child as outgoing — baked in
  /// permanently, since the builder body only runs that once and the
  /// CurvedAnimation it constructs is never rebuilt afterward. Confirmed
  /// live: tapping the island's own timer Pause button forced a
  /// same-instant view-generation bump, and the incoming entry — pinned to
  /// the wrong [0.5, 1] interval, starting from `dismissed` — froze at
  /// opacity 0 for the swap's entire first half, with the outgoing entry
  /// already gone, producing a solid black frame with nothing painted
  /// inside it. AnimatedBuilder here re-invokes this closure on every
  /// frame instead of once, so `animation.status` is read live as the
  /// controller actually ticks (genuinely `.forward`/`.reverse` by then,
  /// not the one-time pre-tick `.dismissed` snapshot).
  static const double _swapOutMs = 140;
  static const double _swapTotalMs = 360;

  /// The swap between two activities. Which way it plays depends on who is
  /// more important: a new arrival drops in over the old one, which recedes
  /// (scales back, dims); when it ends, it lifts away and what was under it
  /// rises forward again — a distinct return, not the arrival played
  /// backwards. Two things of equal rank just stow and return as before.
  Widget _swapTransitionBuilder(Widget child, Animation<double> animation) {
    final kind = _swapKind;
    final callSwap = _callSwap;
    final screenshotLeave = _screenshotLeave;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) return _sequentialFadeTransitionBuilder(child, animation);
    if (screenshotLeave) return _screenshotLeaveTransitionBuilder(child, animation);
    if (kind == _SwapKind.plain) {
      return _sequentialFadeTransitionBuilder(child, animation);
    }
    if (callSwap == _CallSwap.handoff || callSwap == _CallSwap.endedIn) {
      return _callFadeTransitionBuilder(child, animation, handoff: callSwap == _CallSwap.handoff);
    }
    // A call coming or going uses the call spec's numbers; everything else keeps the shell's own.
    final call = callSwap == _CallSwap.arrive || callSwap == _CallSwap.leave;
    final collapsedView = _state == LifecycleState.collapsed || _state == LifecycleState.hover;
    final coverSink = call ? 4.0 : 3.0, coverScale = call ? 0.06 : 0.07;
    final liftUp = call ? 8.0 : 7.0, liftScale = call ? 0.04 : 0.04;
    final dropFrom = call ? (collapsedView ? 6.0 : 10.0) : 9.0;
    final inStartCall = callSwap == _CallSwap.arrive
        ? 20 / _swapTotalMs
        : (callSwap == _CallSwap.leave ? 65 / _swapTotalMs : null);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        const outEnd = 0.40; // the outgoing layer is gone by 40% of the swap
        final inStart = inStartCall ?? 0.28; // the incoming layer starts just before that
        final outgoing = animation.status == AnimationStatus.reverse;
        if (outgoing) {
          final t = Curves.easeIn.transform(((1.0 - animation.value) / outEnd).clamp(0.0, 1.0));
          return Opacity(
            opacity: (1.0 - t).clamp(0.0, 1.0),
            child: Transform.translate(
              // The covered layer sinks a little; the cover lifts into the notch.
              offset: Offset(0, kind == _SwapKind.cover ? coverSink * t : -liftUp * t),
              child: Transform.scale(
                scale: kind == _SwapKind.cover ? 1.0 - coverScale * t : 1.0 - liftScale * t,
                child: child,
              ),
            ),
          );
        }
        final t = ((animation.value - inStart) / (1.0 - inStart)).clamp(0.0, 1.0);
        final move = Curves.easeOutCubic.transform(t);
        final fade = Curves.easeOut.transform((t / 0.6).clamp(0.0, 1.0));
        final from = kind == _SwapKind.cover ? _morphFrom : null;
        if (from != null) {
          // Grow out of the clicked tile: scale and slide from its rectangle
          // to the full card, fading in quickly so the stretch is never seen.
          final sx = from.width / _expandedSize.width, sy = from.height / _expandedSize.height;
          final e = SpringCurve.glide.transform(t);
          return Opacity(
            opacity: Curves.easeOut.transform((t / 0.4).clamp(0.0, 1.0)),
            child: Transform(
              alignment: Alignment.topLeft,
              transform: Matrix4.identity()
                ..translateByDouble(from.left * (1 - e), from.top * (1 - e), 0, 1)
                ..scaleByDouble(sx + (1 - sx) * e, sy + (1 - sy) * e, 1, 1),
              child: child,
            ),
          );
        }
        return Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(0, kind == _SwapKind.cover ? -dropFrom * (1.0 - move) : 4.0 * (1.0 - move)),
            child: Transform.scale(
              scale: kind == _SwapKind.cover ? 0.96 + 0.04 * move : (call ? 0.94 : 0.93) + (call ? 0.06 : 0.07) * move,
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// The screenshot pill handing back: its content lifts up and away (8 px, a little smaller, fading in 150 ms)
  /// while what was under it rises from slightly behind (from 55 ms, over 240 ms, no bounce).
  Widget _screenshotLeaveTransitionBuilder(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        if (animation.status == AnimationStatus.reverse) {
          final t = kCurveCollapse.transform((((1.0 - animation.value) * _swapTotalMs) / 150).clamp(0.0, 1.0));
          return Opacity(
            opacity: 1.0 - t,
            child: Transform.translate(
              offset: Offset(0, -8 * t),
              child: Transform.scale(scale: 1.0 - 0.04 * t, child: child),
            ),
          );
        }
        final p = ((animation.value * _swapTotalMs - 55) / 240).clamp(0.0, 1.0);
        final rise = kCurveExpand.transform(p);
        return Opacity(
          opacity: p,
          child: Transform.translate(
            offset: Offset(0, 4 * (1 - rise)),
            child: Transform.scale(scale: 0.94 + 0.06 * rise, child: child),
          ),
        );
      },
    );
  }

  /// A call's piece handing over to the dashboard (the joined pill's 5 s are up) or the dashboard giving
  /// way to the closing "Call ended" pill: plain fades, no drop and no lift. The outgoing piece clears
  /// in its first 120 ms (settling 4 px on a handoff); the incoming one fades in 50 ms (handoff) or 40 ms
  /// (ended) later over 200 ms, so the two are never both solid.
  Widget _callFadeTransitionBuilder(Widget child, Animation<double> animation, {required bool handoff}) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        if (animation.status == AnimationStatus.reverse) {
          final t = kCurveCollapse.transform((((1.0 - animation.value) * _swapTotalMs) / 120).clamp(0.0, 1.0));
          return Opacity(
            opacity: 1.0 - t,
            child: Transform.translate(offset: Offset(0, handoff ? 4.0 * t : 0.0), child: child),
          );
        }
        final start = handoff ? 50 : 40;
        final t = kCurveExpand.transform(((animation.value * _swapTotalMs - start) / 200).clamp(0.0, 1.0));
        return Opacity(opacity: t, child: child);
      },
    );
  }

  static Widget _sequentialFadeTransitionBuilder(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        // One activity tucks up into the notch while it fades out (first
        // 140ms, ease-in); the next slides down into place while it fades in
        // (remaining 220ms, ease-out) — a stow-and-return, not a cross-fade.
        final isOutgoing = animation.status == AnimationStatus.reverse;
        final outEnd = _swapOutMs / _swapTotalMs;
        final double progress;
        if (isOutgoing) {
          // Reverse: the controller runs 1 → 0; the outgoing child leaves
          // over its own first 140ms, i.e. while the value is 1 → (1 − outEnd).
          progress = Curves.easeIn.transform(((1.0 - animation.value) / outEnd).clamp(0.0, 1.0));
          return Opacity(
            opacity: (1.0 - progress).clamp(0.0, 1.0),
            child: Transform.translate(offset: Offset(0, -6.0 * progress), child: child),
          );
        }
        progress = Curves.easeOutCubic.transform(((animation.value - outEnd) / (1.0 - outEnd)).clamp(0.0, 1.0));
        return Opacity(
          opacity: progress.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, -6.0 * (1.0 - progress)), child: child),
        );
      },
    );
  }

  /// Packed contiguously from the pill's right edge inward, in this fixed
  /// priority order (mic, camera, screen capture) — skipping a slot for
  /// whichever indicators are currently invisible rather than reserving
  /// fixed slots for all three regardless of how many are actually
  /// showing. Fixed slots meant mic + screen-capture with camera off left
  /// a visibly empty gap between the two dots that were actually there,
  /// where camera's reserved (but unused) slot used to sit.
  ///
  /// [forceCompact] renders over an activity's own expanded content (see the
  /// call site in `build`) rather than the collapsed pill: there's no "home
  /// state, dots centered" concept once something else's real content is
  /// showing — the dots always sit top-right compact here, same corner
  /// treatment as compact-state on the collapsed pill just against that
  /// box's own, different corner radius (24px, fixed, vs. the collapsed
  /// pill's ~20px — see `build`'s own `radius` calc), so the clearance
  /// constant is its own number, not reused from the collapsed case.
  Widget _privacyDots({bool forceCompact = false}) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        _microphoneIndicator.dotTransition,
        _cameraIndicator.dotTransition,
        _screenCaptureIndicator.dotTransition,
        _dotsCompactTransition,
      ]),
      builder: (context, _) {
        final compactT = forceCompact ? 1.0 : Curves.easeInOut.transform(_dotsCompactTransition.value);
        // Home-state (compactT: 0) spacing between dots — unaffected by any
        // of what follows, still the original 12px per slot. Unused when
        // forceCompact, since compactT is pinned to 1 the whole time there.
        const homeSpacing = 12.0;
        // Compact-state horizontal spacing is a separate, smaller number
        // (halving read right once the dots had also shrunk) — but the
        // *closest* dot additionally needs enough total clearance from the
        // right edge to clear the pill's own rounded corner (ClipRRect,
        // ~20px radius at this collapsed size) — 9px was the bare minimum
        // measured to do that at all, but still read as too tight against
        // the border in practice; 13 leaves real breathing room beyond
        // "not clipped," while still clearing content the same way (see
        // PrivacyIndicatorDot's own doc comment for why this is no longer
        // the same number as the vertical inset).
        const compactCornerOffset = 13.0;
        // The expanded card's corner is a fixed, larger 24px radius (vs. the
        // collapsed pill's own ~20px this constant was measured against) —
        // not yet independently verified live against that exact radius;
        // starts from the same value and is the first thing to adjust if it
        // reads clipped or too tight once actually seen expanded.
        const expandedCompactCornerOffset = 13.0;
        const compactInterDotGap = 6.0;
        const compactTopInset = 4.0;
        final effectiveCornerOffset = forceCompact ? expandedCompactCornerOffset : compactCornerOffset;
        final indicators = [
          (_microphoneIndicator, const Color(0xFFFF9F0A), 'Microphone in use.'),
          (_cameraIndicator, const Color(0xFF32D74B), 'Camera in use.'),
          (_screenCaptureIndicator, const Color(0xFFBF5AF2), 'Screen Recording.'),
        ];
        var slot = 0;
        final dots = <Widget>[];
        for (final (indicator, color, label) in indicators) {
          if (indicator.dotTransition.value <= 0) continue;
          slot++;
          dots.add(
            PrivacyIndicatorDot(
              transition: indicator.dotTransition,
              color: color,
              label: label,
              rightOffset: homeSpacing * slot,
              compactRightOffset: effectiveCornerOffset + (slot - 1) * compactInterDotGap,
              compactTopInset: compactTopInset,
              compactT: compactT,
            ),
          );
        }
        return Stack(children: dots);
      },
    );
  }

  // The window (the ClipRRect's actual size in `build`) is mid-resize for
  // the whole duration of a transition — anywhere from collapsed size up to
  // `contentSize`. Content still needs to be laid out at its full, correct
  // size the entire time, or a Column with a Spacer() gets asked to fit
  // into a box smaller than its own children and throws. OverflowBox gives
  // it that full canvas regardless of the current (smaller) window size.
  Widget _sizedOverlay(Widget child, Size size) {
    return OverflowBox(
      alignment: Alignment.topCenter,
      minWidth: 0,
      minHeight: 0,
      maxWidth: size.width,
      maxHeight: size.height,
      child: SizedBox(width: size.width, height: size.height, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = _stack.top;
    if (top?.id != _lastTopId) {
      final before = _lastTopPriority;
      _swapKind = before == null || top == null
          ? _SwapKind.plain
          : top.priority.index < before.index
          ? _SwapKind.cover
          : top.priority.index > before.index
          ? _SwapKind.uncover
          : _SwapKind.plain;
      final wasCall = _lastTopId == callActivityId;
      final nowCall = top?.id == callActivityId;
      _screenshotLeave = _lastTopId == screenshotActivityId && top?.id != screenshotActivityId && top != null;
      _callSwap = _CallSwap.none;
      if (wasCall && !nowCall && top != null) {
        _callSwap = _lastCallEnded ? _CallSwap.leave : _CallSwap.handoff;
      } else if (!wasCall && nowCall && before != null) {
        _callSwap = _calls.displayedIsEnded ? _CallSwap.endedIn : _CallSwap.arrive;
      }
      _lastTopId = top?.id;
      _topIdGeneration++;
    }
    if (top?.id == callActivityId) _lastCallEnded = _calls.displayedIsEnded;
    _lastTopPriority = top?.priority;
    // Only an empty pill (nothing registered at all) has room for the dots'
    // centered position. Every real activity — the dashboard included, whose
    // battery and Wi-Fi sit on the right — has its own elements roughly where
    // a centered dot would sit, so the dots tuck into the top-right corner.
    final isHomeState = top == null;
    if (isHomeState != _lastIsHomeState) {
      _lastIsHomeState = isHomeState;
      if (isHomeState) {
        _dotsCompactTransition.reverse();
      } else {
        _dotsCompactTransition.forward();
      }
    }
    // The pill's own fill and edge: a ringing timer/alarm is red; everything else
    // is plain black.
    final surface = top?.surface ?? (top?.priority == ActivityPriority.ringingEvent ? _ringingSurface : null);
    if (surface != null) _lastSurface = surface;
    final canExpandOnTap = _state == LifecycleState.collapsed || _state == LifecycleState.hover;
    final targetSize = _targetContentSize;
    if (targetSize != _collapsedSize) _lastExpandedContentSize = targetSize;
    final contentSize = _lastExpandedContentSize;
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        onEnter: (_) => _handleHoverEnter(),
        onExit: (_) => _handleHoverExit(),
        child: Semantics(
          hint: canExpandOnTap ? 'Double tap to expand' : null,
          child: GestureDetector(
            onTap: _handleTap,
            // The native window resize IS the size animation (see
            // MainFlutterWindow.setPillFrame) — it has its own clock and
            // curve. Animating the corner radius on a *second*, independent
            // Flutter-side clock let the two drift relative to each other
            // mid-transition (a visibly square box whose corners rounded off a
            // beat late), so ClipRRect's radius is still computed straight
            // from the real, current constraints every frame, never tweened.
            // Content opacity is different: deriving it from the box's real
            // (ease-out-curved) height made the cross-fade front-load into
            // the first fraction of the transition and finish early — a
            // *geometry* mismatch there caused a visible layout bug, but a
            // *pacing* mismatch is much more forgiving, so content gets its
            // own independently-clocked animation instead (_contentTransition),
            // same as the color tint below already had.
            child: LayoutBuilder(
              builder: (context, constraints) {
                final radius = math.min(24.0, math.min(constraints.maxWidth, constraints.maxHeight) / 2);
                return ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Stack(
                    children: [
                      AnimatedBuilder(
                        animation: _contentTransition,
                        builder: (context, _) {
                          return AnimatedContainer(
                            // The ringing tint comes and goes over 220ms,
                            // independent of the resize.
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            color:
                                (_state == LifecycleState.expanded || _state == LifecycleState.interactive
                                    ? surface?.expandedBackground
                                    : null) ??
                                surface?.background ??
                                Colors.black,
                            alignment: Alignment.topCenter,
                            child: top == null
                                ? const SizedBox.shrink()
                                : IslandExpansion(
                                    animation: _contentTransition,
                                    child: _AlertNudge(
                                      trigger: _alertNudge,
                                      child: _crossFadedContent(context, top, contentSize),
                                    ),
                                  ),
                          );
                        },
                      ),
                      // Time-left / held hairline in the bottom edge.
                      if (top != null && top.priority != ActivityPriority.ringingEvent && top.holdCue)
                        Positioned.fill(
                          child: HoldCue(
                            deadline: _topDeadline(top),
                            held: _isHovering,
                            compact:
                                _state == LifecycleState.collapsed ||
                                _state == LifecycleState.hover ||
                                _state == LifecycleState.collapsing,
                            style: top.holdCueStyle,
                            span:
                                top.holdCueStyle.span ??
                                (top.autoDismissAfter != null && top.autoDismissAfter! <= const Duration(seconds: 3)
                                    ? top.autoDismissAfter
                                    : null),
                          ),
                        ),
                      // The screenshot's countdown: a line round the pill's border that shrinks with its time (it keeps
                      // draining while the pointer is on the pill; absent during a drag, which stops the clock).
                      if (top != null &&
                          top.id == screenshotActivityId &&
                          top.autoDismissAfter != null &&
                          !_screenshotExiting)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: PerimeterTimer(deadline: _alertDeadline, total: top.autoDismissAfter!, held: false),
                          ),
                        ),
                      // A ringing timer/alarm gets a thin red
                      // edge — the collapsed pill's is brighter, like a glow.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: surface != null ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(radius),
                                border: Border.all(
                                  color: (surface ?? _lastSurface).edge.withValues(
                                    alpha: _state == LifecycleState.expanded || _state == LifecycleState.interactive
                                        ? (surface ?? _lastSurface).edgeExpanded
                                        : (surface ?? _lastSurface).edgeCollapsed,
                                  ),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // The privacy dots overlay whatever's currently
                      // showing, collapsed or expanded — something as
                      // privacy-sensitive as "is my mic/camera/screen
                      // currently active" shouldn't be able to go invisible
                      // just because the island happens to be expanded to
                      // some other activity's detail view at the time.
                      if (_state == LifecycleState.collapsed ||
                          _state == LifecycleState.hover ||
                          _state == LifecycleState.collapsing)
                        _privacyDots()
                      else
                        _privacyDots(forceCompact: true),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A timer the island paused, kept so its tile survives Clock no longer
/// listing it as running. [resuming] is set once Resume is tapped, until Clock
/// lists it again.
class _PausedTimer {
  const _PausedTimer(this.timer, {this.resuming = false});

  final ClockRunningTimer timer;
  final bool resuming;
}

/// See [_IslandShellState._swapKind].
enum _SwapKind { plain, cover, uncover }

/// Which part the call pill plays in a swap: it arrives (over the dashboard, music, a timer...), hands over
/// to the dashboard after its 5 s, the dashboard gives way to the ended pill, or the ended pill leaves.
enum _CallSwap { none, arrive, handoff, endedIn, leave }

/// A small acknowledgement that a brief alert's countdown just started over
/// (the view changed under it): the content settles from 97.5% to full size
/// once. No flash, no colour change.
class _AlertNudge extends StatefulWidget {
  const _AlertNudge({required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  State<_AlertNudge> createState() => _AlertNudgeState();
}

class _AlertNudgeState extends State<_AlertNudge> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _AlertNudge old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      // Starts after the view change's own motion is mostly done.
      Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (mounted) _controller.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final v = _controller.value;
        if (v >= 1) return child!;
        return Transform.scale(scale: 0.975 + 0.025 * Curves.easeOutBack.transform(v), child: child);
      },
    );
  }
}
