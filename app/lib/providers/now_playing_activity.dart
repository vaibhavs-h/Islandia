import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';
import 'audio_route_provider.dart';
import 'duration_format.dart';
import 'now_playing_provider.dart';

/// Real Now Playing (§04/§05, alpha): Spotify, Apple Music, a browser tab —
/// all the same [Activity], regardless of source, per §04's whole point.
/// [audioRoute] is a second, independent CoreAudio-backed provider — only
/// surfaced here when it's something the user deliberately switched to
/// (AirPods, a HomePod, AirPlay), not the boring built-in-speakers default.
/// [onControlPressed] fires after every control button tap (not just
/// send()) so the shell can reset its auto-collapse clock — a press that
/// actually changes playback is a relevant interaction, not idle hovering.
///
/// `clock` tier, not `dashboard` — sits in the same band as the Clock's
/// own timer/stopwatch live view, one level above Weather/Battery/Wi-Fi/
/// Bluetooth. This band isn't a flat tier on its own: island_shell.dart's
/// own resolveClockTierWinner/_refreshClockTierActivity decides which ONE
/// of {this, a running stopwatch, a running timer} actually gets
/// registered at `clock` on any given tick — see that resolver's own doc
/// comment for the exact ordering (a timer close to completing can
/// outrank both a running stopwatch and this).
Activity buildNowPlayingActivity(
  NowPlayingSnapshot snapshot, {
  AudioRouteSnapshot? audioRoute,
  required VoidCallback onControlPressed,
}) {
  Widget card(double t) =>
      _NowPlayingCard(snapshot: snapshot, audioRoute: audioRoute, onControlPressed: onControlPressed, t: t);
  return Activity(
    id: 'now-playing',
    priority: ActivityPriority.clock,
    collapsedBuilder: (context, state) => card(0),
    expandedBuilder: (context, state) => card(1),
    // The two views are one layout that moves between them: the artwork, the title and the bars glide from
    // the pill to the card, and the rest of the card comes in as it opens.
    morphBuilder: (context, t) => card(t),
  );
}

/// Podcast and audiobook apps: their card shows 15 second skips and a speed control in place of the
/// previous / next track buttons. MediaRemote does not say what kind of media it is playing (a podcast
/// reads as plain audio), so this goes by the app.
const Set<String> spokenWordApps = {
  'com.apple.podcasts',
  'com.apple.iBooksX',
  'com.apple.Books',
  'au.com.shiftyjelly.podcasts',
  'com.overcast.Overcast',
  'com.audible.mac',
};

bool isSpokenWord(NowPlayingSnapshot snapshot) => spokenWordApps.contains(snapshot.bundleIdentifier);

class _Artwork extends StatelessWidget {
  const _Artwork({required this.snapshot, required this.size, this.radius, this.rim = false});

  final NowPlayingSnapshot snapshot;
  final double size;

  /// The corner radius of the rounded square (a fifth of the size by default).
  final double? radius;

  /// A 1 px white 12% rim round the picture.
  final bool rim;

  @override
  Widget build(BuildContext context) {
    final bytes = snapshot.artworkBytes;
    final content = SizedBox(
      width: size,
      height: size,
      child: bytes == null
          ? ColoredBox(
              color: const Color(0xFF18181B),
              child: Icon(Icons.music_note, color: Colors.white38, size: size * 0.55),
            )
          : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
    );
    final borderRadius = BorderRadius.circular(radius ?? size / 5);
    final clipped = ClipRRect(borderRadius: borderRadius, child: content);
    if (!rim) return clipped;
    return Stack(
      children: [
        clipped,
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NowPlayingCard extends StatefulWidget {
  const _NowPlayingCard({required this.snapshot, this.audioRoute, required this.onControlPressed, required this.t});

  final NowPlayingSnapshot snapshot;
  final AudioRouteSnapshot? audioRoute;
  final VoidCallback onControlPressed;

  /// 0 collapsed (the 253 x 41 pill), 1 expanded (the 360 x 136 card); in between while it opens or folds.
  final double t;

  @override
  State<_NowPlayingCard> createState() => _NowPlayingCardState();
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// 0..1 progress of [t] through the window [from]..[to].
double _window(double t, double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

String _trackKey(NowPlayingSnapshot s) => '${s.bundleIdentifier}|${s.title}|${s.artist}';

enum _SwitchState { idle, connecting, failed }

/// Colours and sizes of the expanded card (from the approved design sheet).
abstract final class NowPlayingTokens {
  static const Color live = Color(0xFF30D158);
  static const Color pickerCheck = Color(0xFF0A84FF);
  static const Color warn = Color(0xFFFF9F0A);
  static const Color warnBg = Color(0xFF1C1A16);
  static const Color warnCopy = Color(0xFFF2D7A8);
  static const Color artFallback = Color(0xFF18181B);

  /// How long the picker stays open untouched.
  static const Duration pickerIdle = Duration(seconds: 8);

  /// How long a switch may take before it counts as failed.
  static const Duration switchTimeout = Duration(seconds: 3);
  static const Duration failureHold = Duration(milliseconds: 2500);
}

class _NowPlayingCardState extends State<_NowPlayingCard> {
  Timer? _ticker;

  // ── the output picker ──
  bool _pickerOpen = false;
  List<AudioOutputDevice> _devices = const [];
  _SwitchState _switch = _SwitchState.idle;
  AudioOutputDevice? _target;
  Timer? _idleTimer;
  Timer? _switchTimer;
  Timer? _failTimer;
  Timer? _closeTimer;

  // ── seeking ──
  /// Where the progress bar is being dragged to (0..1), while it is.
  double? _scrub;

  /// Where a seek was just sent: shown until the player reports it (or 2 seconds), so the bar does not jump back.
  Duration? _seekTo;
  Timer? _seekHold;

  // ── podcast speed ──
  static const List<double> _speeds = [1.0, 1.25, 1.5, 2.0, 0.75];
  int _speedIndex = 0;

  // ── track change ──
  /// Which way the last track change slid: +1 after Next, -1 after Previous, 0 for anything else.
  int _slide = 0;
  int _lastPress = 0;
  DateTime? _lastPressAt;

  @override
  void initState() {
    super.initState();
    _startTickerIfPlaying();
  }

  @override
  void didUpdateWidget(covariant _NowPlayingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _startTickerIfPlaying();
    // The sound has moved to the device that was picked: it is connected.
    final target = _target;
    if (_switch == _SwitchState.connecting && target != null && widget.audioRoute?.name == target.name) {
      _switchTimer?.cancel();
      _switch = _SwitchState.idle;
      _devices = [
        for (final d in _devices)
          AudioOutputDevice(id: d.id, name: d.name, isBuiltIn: d.isBuiltIn, isCurrent: d.id == target.id),
      ];
      // The check holds a moment, then the picker closes.
      _closeTimer?.cancel();
      _closeTimer = Timer(const Duration(milliseconds: 260), _closePicker);
    }
    // Folding the card closes the picker.
    if (_pickerOpen && widget.t < 0.6) _resetPicker();
    // A different track: it slides in from the side the press came from.
    if (_trackKey(widget.snapshot) != _trackKey(oldWidget.snapshot)) {
      final recent = _lastPressAt != null && DateTime.now().difference(_lastPressAt!) < const Duration(seconds: 3);
      _slide = recent ? _lastPress : 0;
      _lastPressAt = null;
      _seekTo = null;
      _scrub = null;
    }
    // The player has reported the seek.
    final seekTo = _seekTo;
    if (seekTo != null && (widget.snapshot.currentElapsed() - seekTo).abs() < const Duration(milliseconds: 1500)) {
      _seekHold?.cancel();
      _seekTo = null;
    }
  }

  // MediaRemote pushes on real events (play/pause/seek/track change), not
  // once a second — a smoothly advancing progress readout has to come from
  // a local ticker recomputing NowPlayingSnapshot.currentElapsed(), not from
  // waiting on more pushes that aren't coming.
  void _startTickerIfPlaying() {
    final shouldTick = widget.snapshot.isPlaying;
    if (shouldTick && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else if (!shouldTick && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _idleTimer?.cancel();
    _switchTimer?.cancel();
    _failTimer?.cancel();
    _closeTimer?.cancel();
    _seekHold?.cancel();
    super.dispose();
  }

  void _activateSourceApp() {
    NowPlayingProvider.activateSourceApp(widget.snapshot.bundleIdentifier);
    widget.onControlPressed();
  }

  void _send(int command) {
    if (command == NowPlayingProvider.commandNextTrack || command == NowPlayingProvider.commandPreviousTrack) {
      _lastPress = command == NowPlayingProvider.commandNextTrack ? 1 : -1;
      _lastPressAt = DateTime.now();
    }
    NowPlayingProvider.send(command);
    widget.onControlPressed();
  }

  // ── seeking ───────────────────────────────────────────────────────────────────────────────────

  void _seek(Duration position) {
    NowPlayingProvider.seek(position);
    widget.onControlPressed();
    setState(() => _seekTo = position);
    _seekHold?.cancel();
    _seekHold = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _seekTo = null);
    });
  }

  /// Podcast skips: 15 seconds back or forward from where it is now.
  void _skip(int seconds) {
    final duration = widget.snapshot.duration;
    final from = _seekTo ?? widget.snapshot.currentElapsed();
    var to = from + Duration(seconds: seconds);
    if (to.isNegative) to = Duration.zero;
    if (duration != null && to > duration) to = duration;
    _seek(to);
  }

  void _cycleSpeed() {
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    NowPlayingProvider.setSpeed(_speeds[_speedIndex]);
    widget.onControlPressed();
  }

  // ── the output picker ─────────────────────────────────────────────────────────────────────────

  void _armIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(NowPlayingTokens.pickerIdle, _closePicker);
  }

  Future<void> _openPicker() async {
    widget.onControlPressed();
    final devices = await AudioOutputControl.list();
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _pickerOpen = true;
      _switch = _SwitchState.idle;
    });
    _armIdle();
  }

  /// Closes the picker without asking for a rebuild (for use while one is already under way).
  void _resetPicker() {
    _idleTimer?.cancel();
    _switchTimer?.cancel();
    _failTimer?.cancel();
    _closeTimer?.cancel();
    _pickerOpen = false;
    _switch = _SwitchState.idle;
    _target = null;
  }

  void _closePicker() {
    if (!mounted) return;
    setState(_resetPicker);
  }

  Future<void> _select(AudioOutputDevice device) async {
    widget.onControlPressed();
    _armIdle();
    if (device.isCurrent) {
      _closePicker();
      return;
    }
    _failTimer?.cancel();
    setState(() {
      _target = device;
      _switch = _SwitchState.connecting;
    });
    final ok = await AudioOutputControl.select(device.id);
    if (!mounted || _target != device) return;
    if (!ok) {
      _fail();
      return;
    }
    // The system accepted it; the new route arrives as an update (see didUpdateWidget).
    _switchTimer?.cancel();
    _switchTimer = Timer(NowPlayingTokens.switchTimeout, _fail);
  }

  void _fail() {
    if (!mounted || _switch != _SwitchState.connecting) return;
    setState(() => _switch = _SwitchState.failed);
    _failTimer?.cancel();
    _failTimer = Timer(NowPlayingTokens.failureHold, () {
      if (mounted && _switch == _SwitchState.failed) setState(() => _switch = _SwitchState.idle);
    });
  }

  // ── the card ──────────────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final t = widget.t.clamp(0.0, 1.0);
    final size = Size(_lerp(253, 360, t), _lerp(41, 136, t));
    final showPicker = _pickerOpen && t > 0.9;
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Semantics(
          label: '${widget.snapshot.isPlaying ? "Playing" : "Paused"}.',
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: reduce ? 130 : 200),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut,
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: reduce
                  ? child
                  : ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(animation), child: child),
            ),
            child: showPicker
                ? _OutputPicker(
                    key: const ValueKey('picker'),
                    devices: _devices,
                    fallbackName: widget.audioRoute?.name,
                    switchState: _switch,
                    target: _target,
                    onBack: _closePicker,
                    onSelect: _select,
                    onRetry: () {
                      final target = _target;
                      if (target != null) _select(target);
                    },
                  )
                : _player(t, size),
          ),
        ),
      ),
    );
  }

  /// A part of the card that comes in as it opens: invisible (and not even built) until [t] reaches [from], fully
  /// there at [to], settling 4 pt down into place.
  Widget _rev(double t, double from, double to, Widget child) {
    final p = _window(t, from, to);
    if (p <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: p < 0.6,
      child: Opacity(
        opacity: p,
        child: Transform.translate(offset: Offset(0, -4 * (1 - p)), child: child),
      ),
    );
  }

  Widget _player(double t, Size size) {
    final snapshot = widget.snapshot;
    final duration = snapshot.duration;
    final hasDuration = duration != null && duration.inMilliseconds > 0;
    final live = _seekTo ?? snapshot.currentElapsed();
    final scrubbing = _scrub != null && hasDuration;
    final shownElapsed = scrubbing ? Duration(milliseconds: (duration.inMilliseconds * _scrub!).round()) : live;
    final progress = hasDuration ? (shownElapsed.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0) : null;
    final paused = !snapshot.isPlaying;
    final hasArtist = snapshot.artist != null && snapshot.artist!.isNotEmpty;
    final podcast = isSpokenWord(snapshot);
    final trackKey = _trackKey(snapshot);
    // With no progress bar (a live stream) the transport row moves up to fill its place.
    final controlsTop = progress != null ? 95.0 : 88.0;
    const timeStyle = TextStyle(
      color: Color(0x99FFFFFF),
      fontSize: 11,
      fontWeight: FontWeight.w500,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    // The shared elements: the artwork, the title and the bars glide between the pill and the card.
    final artRect = Rect.lerp(const Rect.fromLTWH(8, 7.5, 26, 26), const Rect.fromLTWH(16, 14, 56, 56), t)!;
    final titleLeft = _lerp(43, 84, t);
    final titleTop = _lerp(13, hasArtist ? 19 : 22.5, t);
    final titleWidth = math.max(0.0, size.width - titleLeft - _lerp(36, 58, t));
    final titleStyle = TextStyle(
      color: Colors.white,
      fontSize: _lerp(14, 15, t),
      fontWeight: FontWeight.lerp(FontWeight.w400, FontWeight.w600, t),
      letterSpacing: _lerp(0, -0.2, t),
      height: 1.27,
    );
    final indicatorRect = Rect.fromLTWH(
      size.width - _lerp(30, 46, t),
      _lerp(13, 26, t),
      _lerp(22, 16, t),
      _lerp(15, 12, t),
    );
    final interactive = t > 0.95;

    return Stack(
      key: const ValueKey('player'),
      fit: StackFit.expand,
      children: [
        Positioned.fromRect(
          rect: artRect,
          child: Semantics(
            button: true,
            label: 'Open ${snapshot.title} in its app',
            onTap: _activateSourceApp,
            excludeSemantics: true,
            child: IgnorePointer(
              ignoring: !interactive,
              child: PressFeedback(
                borderRadius: BorderRadius.circular(_lerp(13, 12, t)),
                pressedScale: 0.98,
                child: GestureDetector(
                  key: const ValueKey('now-playing-artwork'),
                  onTap: _activateSourceApp,
                  child: _SlideSwap(
                    trackKey: trackKey,
                    direction: _slide,
                    art: true,
                    child: _PausedTint(
                      paused: paused,
                      child: _Artwork(snapshot: snapshot, size: artRect.width, radius: _lerp(13, 12, t), rim: t > 0.05),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: titleLeft,
          top: titleTop,
          width: titleWidth,
          height: _lerp(15, 19, t),
          child: Semantics(
            button: true,
            label: 'Open ${snapshot.title} in its app',
            onTap: _activateSourceApp,
            excludeSemantics: true,
            // Only a link on the open card: on the small pill a click on the title must reach the pill, which opens.
            child: IgnorePointer(
              ignoring: !interactive,
              child: _SlideSwap(
                trackKey: trackKey,
                direction: _slide,
                child: _TitleLink(
                  title: snapshot.title,
                  style: titleStyle,
                  enabled: interactive,
                  onTap: _activateSourceApp,
                ),
              ),
            ),
          ),
        ),
        // Green bars while it plays (white on the pill); a play glyph on the pill / four still dots on the card
        // when paused. Clear of the capture dot's corner.
        Positioned.fromRect(
          rect: indicatorRect,
          child: _MorphIndicator(playing: !paused, t: t),
        ),
        if (hasArtist)
          Positioned(
            left: 84,
            top: 41,
            width: 218,
            child: _rev(
              t,
              0.30,
              0.65,
              _SlideSwap(
                trackKey: trackKey,
                direction: _slide,
                child: Row(
                  children: [
                    Flexible(
                      child: _MarqueeText(
                        text: snapshot.artist!,
                        style: const TextStyle(color: Colors.white60, fontSize: 13, letterSpacing: -0.1, height: 1.25),
                      ),
                    ),
                    if (podcast) ...[
                      const SizedBox(width: 6),
                      _SpeedCapsule(label: _speedLabel(_speeds[_speedIndex]), onTap: _cycleSpeed),
                    ],
                  ],
                ),
              ),
            ),
          ),
        if (progress != null) ...[
          Positioned(
            left: 16,
            top: 76,
            width: 36,
            child: _rev(t, 0.40, 0.75, Text(formatDuration(shownElapsed), style: timeStyle, maxLines: 1)),
          ),
          Positioned(
            left: 56,
            top: 73,
            width: 248,
            height: 18,
            child: _rev(
              t,
              0.40,
              0.75,
              _ScrubTrack(
                fraction: progress,
                paused: paused,
                onScrub: (fraction) => setState(() => _scrub = fraction),
                onCommit: (fraction) {
                  setState(() => _scrub = null);
                  _seek(Duration(milliseconds: (duration!.inMilliseconds * fraction).round()));
                },
              ),
            ),
          ),
          Positioned(
            left: 308,
            top: 76,
            width: 36,
            child: _rev(
              t,
              0.40,
              0.75,
              Text(formatDuration(duration!), style: timeStyle, maxLines: 1, textAlign: TextAlign.right),
            ),
          ),
          // While dragging, the time left floats above the bar, following the pointer.
          if (scrubbing)
            Positioned(
              left: (56 + _scrub! * 248 - 23).clamp(56.0, 56.0 + 248 - 46),
              top: 52,
              child: _ScrubTooltip(text: '-${formatDuration(duration - shownElapsed)}'),
            ),
        ],
        Positioned(
          left: 16,
          top: controlsTop + 2,
          child: _rev(t, 0.55, 0.9, _VolumeControl(routeName: widget.audioRoute?.name)),
        ),
        Positioned(
          left: 122,
          top: controlsTop + 2,
          child: _rev(
            t,
            0.50,
            0.85,
            podcast
                ? _CtlButton(
                    icon: CupertinoIcons.gobackward_15,
                    label: 'Back 15 seconds',
                    size: 28,
                    onTap: () => _skip(-15),
                  )
                : _CtlButton(
                    icon: CupertinoIcons.backward_fill,
                    label: 'Previous track',
                    size: 28,
                    onTap: () => _send(NowPlayingProvider.commandPreviousTrack),
                  ),
          ),
        ),
        Positioned(
          left: 164,
          top: controlsTop,
          child: _rev(
            t,
            0.50,
            0.85,
            _CtlButton(
              icon: paused ? CupertinoIcons.play_arrow_solid : CupertinoIcons.pause_solid,
              label: paused ? 'Play' : 'Pause',
              size: 32,
              filled: true,
              onTap: () => _send(NowPlayingProvider.commandTogglePlayPause),
            ),
          ),
        ),
        Positioned(
          left: 210,
          top: controlsTop + 2,
          child: _rev(
            t,
            0.50,
            0.85,
            podcast
                ? _CtlButton(
                    icon: CupertinoIcons.goforward_15,
                    label: 'Forward 15 seconds',
                    size: 28,
                    onTap: () => _skip(15),
                  )
                : _CtlButton(
                    icon: CupertinoIcons.forward_fill,
                    label: 'Next track',
                    size: 28,
                    onTap: () => _send(NowPlayingProvider.commandNextTrack),
                  ),
          ),
        ),
        Positioned(
          right: 16,
          top: controlsTop + 2,
          child: _rev(t, 0.55, 0.9, _OutputButton(route: widget.audioRoute, paused: paused, onTap: _openPicker)),
        ),
      ],
    );
  }

  static String _speedLabel(double rate) => rate == rate.roundToDouble() ? '${rate.toStringAsFixed(1)}x' : '${rate}x';
}

class _PausedTint extends StatelessWidget {
  const _PausedTint({required this.paused, required this.child});

  final bool paused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: paused ? 1.0 : 0.0),
      duration: Duration(milliseconds: reduce ? 130 : 260),
      curve: Curves.easeInOut,
      builder: (context, t, child) {
        if (t == 0) return child!;
        final s = 1 - 0.85 * t; // saturation
        final b = 1 - 0.22 * t; // brightness
        const r = 0.2126, g = 0.7152, bl = 0.0722;
        final m = <double>[
          (r * (1 - s) + s) * b, g * (1 - s) * b, bl * (1 - s) * b, 0, 0, //
          r * (1 - s) * b, (g * (1 - s) + s) * b, bl * (1 - s) * b, 0, 0,
          r * (1 - s) * b, g * (1 - s) * b, (bl * (1 - s) + s) * b, 0, 0,
          0, 0, 0, 1, 0,
        ];
        return ColorFiltered(colorFilter: ColorFilter.matrix(m), child: child);
      },
      child: child,
    );
  }
}

/// The track title: clicking it opens the music app. Hovering fades a small arrow in after it (no underline).

/// The track title: clicking it opens the music app. Hovering underlines it and fades an arrow in after it.
class _TitleLink extends StatefulWidget {
  const _TitleLink({required this.title, required this.style, required this.enabled, required this.onTap});

  final String title;
  final TextStyle style;

  /// False while the card is still opening (or is the small pill): it is only a link on the open card.
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_TitleLink> createState() => _TitleLinkState();
}

class _TitleLinkState extends State<_TitleLink> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final hovered = _hovered && widget.enabled;
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedOpacity(
          opacity: _pressed && widget.enabled ? 0.72 : 1,
          duration: const Duration(milliseconds: 75),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: _MarqueeText(text: widget.title, style: widget.style),
                ),
                AnimatedOpacity(
                  opacity: hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.north_east_rounded, size: 10, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of text. When it does not fit it fades out at its end (20 pt); resting the pointer on it for 650 ms
/// scrolls it once to show the end (32 pt a second), holds 0.8 s, and scrolls back. With Reduce Motion it does
/// not scroll: the full text shows in a tooltip instead.
class _MarqueeText extends StatefulWidget {
  const _MarqueeText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _scroll = AnimationController(vsync: this);
  Timer? _dwell;
  Timer? _hold;

  @override
  void dispose() {
    _dwell?.cancel();
    _hold?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _startDwell(double overflow) {
    _dwell?.cancel();
    _dwell = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      _scroll.duration = Duration(milliseconds: (overflow / 32 * 1000).round().clamp(300, 20000));
      _scroll.forward().whenComplete(() {
        _hold = Timer(const Duration(milliseconds: 800), () {
          if (!mounted) return;
          _scroll.duration = const Duration(milliseconds: 360);
          _scroll.reverse();
        });
      });
    });
  }

  void _reset() {
    _dwell?.cancel();
    _hold?.cancel();
    if (_scroll.value > 0) {
      _scroll.duration = const Duration(milliseconds: 200);
      _scroll.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();
        final overflow = painter.width - constraints.maxWidth;
        if (!constraints.hasBoundedWidth || overflow <= 0.5) {
          return Text(widget.text, style: widget.style, maxLines: 1, softWrap: false, overflow: TextOverflow.clip);
        }
        Widget masked(double offset) {
          final left = offset > 0.5 ? 14.0 : 0.0;
          final right = offset < overflow - 0.5 ? 20.0 : 0.0;
          final w = constraints.maxWidth;
          return SizedBox(
            height: painter.height,
            child: ClipRect(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  colors: [
                    if (left > 0) Colors.transparent else Colors.white,
                    Colors.white,
                    Colors.white,
                    if (right > 0) Colors.transparent else Colors.white,
                  ],
                  stops: [0, left / w, 1 - right / w, 1],
                ).createShader(rect),
                child: Transform.translate(
                  offset: Offset(-offset, 0),
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: painter.width,
                    maxWidth: painter.width,
                    child: Text(
                      widget.text,
                      style: widget.style,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        if (reduce) {
          return Tooltip(message: widget.text, waitDuration: const Duration(milliseconds: 650), child: masked(0));
        }
        return MouseRegion(
          onEnter: (_) => _startDwell(overflow),
          onExit: (_) => _reset(),
          child: AnimatedBuilder(animation: _scroll, builder: (context, _) => masked(_scroll.value * overflow)),
        );
      },
    );
  }
}

/// A track change: the old title / artist (or artwork) leaves and the new one arrives. Text slides in from the
/// side the press came from (Next from the right, Previous from the left; from just below when it was not a
/// press); artwork fades and settles. With Reduce Motion it is a plain cross-fade.
class _SlideSwap extends StatefulWidget {
  const _SlideSwap({required this.trackKey, required this.direction, required this.child, this.art = false});

  final String trackKey;
  final int direction;
  final Widget child;
  final bool art;

  @override
  State<_SlideSwap> createState() => _SlideSwapState();
}

class _SlideSwapState extends State<_SlideSwap> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );
  Widget? _old;
  int _dir = 0;

  @override
  void didUpdateWidget(covariant _SlideSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackKey == widget.trackKey) return;
    _old = oldWidget.child;
    _dir = widget.direction;
    _ctl.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _old = null);
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    if (old == null) return widget.child;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _ctl,
      builder: (context, _) {
        final ms = _ctl.value * 300;
        if (reduce) {
          final p = (ms / 140).clamp(0.0, 1.0);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Opacity(opacity: 1 - p, child: old),
              Opacity(opacity: p, child: widget.child),
            ],
          );
        }
        final out = Curves.easeIn.transform((ms / (widget.art ? 140 : 100)).clamp(0.0, 1.0));
        final into = Curves.easeOutCubic.transform(
          ((ms - (widget.art ? 35 : 55)) / (widget.art ? 240 : 200)).clamp(0.0, 1.0),
        );
        if (widget.art) {
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Opacity(
                opacity: 1 - out,
                child: Transform.scale(scale: 1 - 0.05 * out, child: old),
              ),
              Opacity(
                opacity: into,
                child: Transform.scale(scale: 0.95 + 0.05 * into, child: widget.child),
              ),
            ],
          );
        }
        // Next slides the old out to the left and the new in from the right; Previous the other way.
        final oldOffset = Offset(-10.0 * _dir * out, 0);
        final newOffset = _dir == 0 ? Offset(0, 4 * (1 - into)) : Offset(10.0 * _dir * (1 - into), 0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: 1 - out,
              child: Transform.translate(offset: oldOffset, child: old),
            ),
            Opacity(
              opacity: into,
              child: Transform.translate(offset: newOffset, child: widget.child),
            ),
          ],
        );
      },
    );
  }
}

/// The progress bar: a 3.5 pt track (88% white fill, 42% when paused) that advances smoothly. After a moment
/// under the pointer it thickens to 5.5 pt and brightens; dragging shows a white tick, and letting go seeks.
/// A tap seeks there too.
class _ScrubTrack extends StatefulWidget {
  const _ScrubTrack({required this.fraction, required this.paused, required this.onScrub, required this.onCommit});

  final double fraction;
  final bool paused;

  /// The position being dragged to (0..1), or null when the drag ends.
  final ValueChanged<double?> onScrub;

  /// Where to seek to (0..1).
  final ValueChanged<double> onCommit;

  @override
  State<_ScrubTrack> createState() => _ScrubTrackState();
}

class _ScrubTrackState extends State<_ScrubTrack> {
  bool _engaged = false;
  bool _dragging = false;
  double _dragFraction = 0;
  double _width = 248;
  Timer? _dwell;

  @override
  void dispose() {
    _dwell?.cancel();
    super.dispose();
  }

  double _fx(double dx) => (dx / _width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final engaged = _engaged || _dragging;
    final height = engaged ? 5.5 : 3.5;
    final fraction = _dragging ? _dragFraction : widget.fraction;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth.isFinite ? constraints.maxWidth : 248;
        return MouseRegion(
          onEnter: (_) {
            _dwell?.cancel();
            _dwell = Timer(const Duration(milliseconds: 120), () {
              if (mounted) setState(() => _engaged = true);
            });
          },
          onExit: (_) {
            _dwell?.cancel();
            if (_engaged) setState(() => _engaged = false);
          },
          child: GestureDetector(
            key: const ValueKey('scrub-track'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              setState(() {
                _dragging = true;
                _dragFraction = _fx(d.localPosition.dx);
              });
              widget.onScrub(_dragFraction);
            },
            onHorizontalDragUpdate: (d) {
              setState(() => _dragFraction = _fx(d.localPosition.dx));
              widget.onScrub(_dragFraction);
            },
            onHorizontalDragEnd: (_) {
              final f = _dragFraction;
              setState(() => _dragging = false);
              widget.onCommit(f);
            },
            onHorizontalDragCancel: () {
              setState(() => _dragging = false);
              widget.onScrub(null);
            },
            onTapUp: (d) => widget.onCommit(_fx(d.localPosition.dx)),
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: Duration(milliseconds: reduce ? 100 : 160),
                  curve: Curves.easeOut,
                  height: height,
                  width: double.infinity,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: const Color(0x29FFFFFF),
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: fraction,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: engaged ? 1 : (widget.paused ? 0.42 : 0.88)),
                        borderRadius: BorderRadius.circular(height / 2),
                      ),
                    ),
                  ),
                ),
                if (_dragging)
                  Positioned(
                    left: fraction * _width - 1.25,
                    child: Container(
                      key: const ValueKey('scrub-tick'),
                      width: 2.5,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(1.25),
                        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The time left, floating above the progress bar while it is dragged.
class _ScrubTooltip extends StatelessWidget {
  const _ScrubTooltip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('scrub-tooltip'),
      constraints: const BoxConstraints(minWidth: 46, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C20),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// The playing indicator, as one thing that moves between the pill and the card: four bars that rise and fall
/// (white and 22 x 15 on the pill, live green and 16 x 12 on the card); paused, a play glyph on the pill and
/// four still dots on the card. The bars only tick while playing.
class _MorphIndicator extends StatefulWidget {
  const _MorphIndicator({required this.playing, required this.t});

  final bool playing;
  final double t;

  @override
  State<_MorphIndicator> createState() => _MorphIndicatorState();
}

class _MorphIndicatorState extends State<_MorphIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 960));

  static const _amplitudes = [0.72, 1.0, 0.86, 0.58];
  static const _phases = [0.0, 0.22, 0.46, 0.14];

  @override
  void initState() {
    super.initState();
    if (widget.playing) _loop.repeat();
  }

  @override
  void didUpdateWidget(covariant _MorphIndicator old) {
    super.didUpdateWidget(old);
    if (widget.playing == old.playing) return;
    widget.playing ? _loop.repeat() : _loop.stop();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final t = widget.t;
    final Widget child;
    if (!widget.playing) {
      child = Stack(
        key: const ValueKey('paused'),
        alignment: Alignment.center,
        children: [
          if (t < 1)
            Opacity(
              opacity: 1 - t,
              child: const Icon(Icons.play_arrow, color: Colors.white70, size: 15),
            ),
          if (t > 0)
            Opacity(
              opacity: t,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Container(
                      width: 2.5,
                      height: 2.5,
                      decoration: const BoxDecoration(color: Color(0x57FFFFFF), shape: BoxShape.circle),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    } else {
      final color = Color.lerp(const Color(0xD9FFFFFF), NowPlayingTokens.live.withValues(alpha: 0.88), t)!;
      final barWidth = _lerp(2.5, 2.2, t);
      final gap = _lerp(2.5, 2.4, t);
      final range = _lerp(11, 9, t);
      List<Widget> bars(double Function(int i) level) => [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Container(
            width: barWidth,
            height: 3 + range * level(i),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(barWidth / 2)),
          ),
        ],
      ];
      child = reduce
          ? Row(
              key: const ValueKey('bars'),
              mainAxisSize: MainAxisSize.min,
              children: bars((i) => const [0.45, 1.0, 0.7, 0.3][i]),
            )
          : AnimatedBuilder(
              key: const ValueKey('bars'),
              animation: _loop,
              builder: (context, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: bars((i) {
                  final phase = (_loop.value - _phases[i]) % 1.0;
                  return _amplitudes[i] * (0.5 - 0.5 * math.cos(phase * 2 * math.pi));
                }),
              ),
            );
    }
    return Center(
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 160), child: child),
    );
  }
}

/// The podcast speed control beside the show name: it shows the speed and cycles 1.0x, 1.25x, 1.5x, 2.0x, 0.75x.
class _SpeedCapsule extends StatelessWidget {
  const _SpeedCapsule({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Playback speed $label',
      excludeSemantics: true,
      onTap: onTap,
      child: PressFeedback(
        borderRadius: BorderRadius.circular(9),
        pressedScale: 0.94,
        child: GestureDetector(
          key: const ValueKey('speed-capsule'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 18),
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(9)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                label,
                key: ValueKey(label),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The inline volume at the bottom left: a speaker (press it to mute) and a 60 pt slider. It is the volume of
/// the output in use; it is left out for an output that sets its own volume.
class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.routeName});

  final String? routeName;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  AudioVolume? _volume;
  bool _hovered = false;
  bool _dragging = false;
  double _level = 0;
  bool _muted = false;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _VolumeControl old) {
    super.didUpdateWidget(old);
    if (old.routeName != widget.routeName) _load();
  }

  Future<void> _load() async {
    final volume = await AudioVolumeControl.read();
    if (!mounted) return;
    setState(() {
      _volume = volume;
      _level = volume.volume;
      _muted = volume.muted;
    });
  }

  void _set(double level, {bool force = false}) {
    setState(() {
      _level = level.clamp(0.0, 1.0);
      _muted = false;
    });
    final now = DateTime.now();
    if (force || now.difference(_lastSent) > const Duration(milliseconds: 40)) {
      _lastSent = now;
      AudioVolumeControl.setVolume(_level);
    }
  }

  IconData get _icon {
    if (_muted || _level <= 0.01) return Icons.volume_off_rounded;
    if (_level < 0.34) return Icons.volume_mute_rounded;
    if (_level < 0.67) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final volume = _volume;
    if (volume == null || !volume.supported) return const SizedBox.shrink();
    final shown = _muted ? 0.0 : _level;
    final engaged = _hovered || _dragging;
    final trackHeight = engaged ? 4.5 : 3.0;
    final thumb = _dragging ? 10.0 : 8.0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: _muted ? 'Unmute' : 'Mute',
            excludeSemantics: true,
            onTap: _toggleMute,
            child: PressFeedback(
              borderRadius: BorderRadius.circular(8),
              pressedScale: 0.88,
              child: GestureDetector(
                key: const ValueKey('volume-mute'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleMute,
                child: SizedBox(
                  width: 22,
                  height: 28,
                  child: Icon(_icon, size: 13, color: Colors.white.withValues(alpha: engaged ? 1 : 0.6)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          SizedBox(
            width: 60,
            height: 28,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                double fx(double dx) => (dx / width).clamp(0.0, 1.0);
                return GestureDetector(
                  key: const ValueKey('volume-slider'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) {
                    setState(() => _dragging = true);
                    _set(fx(d.localPosition.dx));
                  },
                  onHorizontalDragUpdate: (d) => _set(fx(d.localPosition.dx)),
                  onHorizontalDragEnd: (_) {
                    setState(() => _dragging = false);
                    _set(_level, force: true);
                  },
                  onTapUp: (d) => _set(fx(d.localPosition.dx), force: true),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        height: trackHeight,
                        width: double.infinity,
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: const Color(0x2EFFFFFF),
                          borderRadius: BorderRadius.circular(trackHeight / 2),
                        ),
                        child: FractionallySizedBox(
                          widthFactor: shown,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(trackHeight / 2),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: (shown * width - thumb / 2).clamp(0.0, width - thumb),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: thumb,
                          height: thumb,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: engaged ? 1 : 0.9),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _toggleMute() {
    final next = !_muted;
    setState(() => _muted = next);
    AudioVolumeControl.setMuted(next);
  }
}

class _CtlButton extends StatelessWidget {
  const _CtlButton({
    required this.icon,
    required this.label,
    required this.size,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: PressFeedback(
        borderRadius: BorderRadius.circular(size / 2),
        pressedScale: filled ? 0.92 : 0.9,
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            color: filled ? Colors.white : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: Icon(
                  icon,
                  color: filled ? Colors.black : Colors.white.withValues(alpha: 0.95),
                  size: filled ? 18 : 15,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _glyphFor(AudioOutputKind kind) => switch (kind) {
  AudioOutputKind.laptop => Icons.laptop_mac_rounded,
  AudioOutputKind.earbuds => Icons.earbuds_rounded,
  AudioOutputKind.headphones => Icons.headphones_rounded,
  AudioOutputKind.speaker => Icons.speaker_rounded,
};

/// The trailing output control: a 28 pt laptop button for the built-in speakers, a capsule with the device's
/// glyph and name for anything else. Pressing it opens the output picker; resting on it names the device.
class _OutputButton extends StatelessWidget {
  const _OutputButton({required this.route, required this.paused, required this.onTap});

  final AudioRouteSnapshot? route;
  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final builtIn = route == null || route!.isBuiltIn;
    final name = builtIn ? 'This Mac' : route!.name;
    final kind = builtIn ? AudioOutputKind.laptop : audioOutputKindFor(route!.name, isBuiltIn: false);
    final glyphAlpha = paused ? 0.36 : 0.6;
    return Semantics(
      button: true,
      label: 'Audio Output: $name',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: name,
        waitDuration: const Duration(milliseconds: 450),
        child: PressFeedback(
          borderRadius: BorderRadius.circular(14),
          pressedScale: builtIn ? 0.94 : 0.95,
          child: GestureDetector(
            key: const ValueKey('output-button'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: builtIn
                ? SizedBox(
                    width: 28,
                    height: 28,
                    child: Center(
                      child: Icon(_glyphFor(kind), size: 15, color: Colors.white.withValues(alpha: glyphAlpha)),
                    ),
                  )
                : Container(
                    constraints: const BoxConstraints(maxWidth: 110, minHeight: 28, maxHeight: 28),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_glyphFor(kind), size: 13, color: Colors.white.withValues(alpha: paused ? 0.5 : 1)),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            route!.name,
                            style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 11, fontWeight: FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The in-card output picker (it takes the card over): a header with a way back, one row per output with a
/// check on the one in use, a spinner on the one being connected, and a failure banner with Retry.
class _OutputPicker extends StatelessWidget {
  const _OutputPicker({
    super.key,
    required this.devices,
    required this.fallbackName,
    required this.switchState,
    required this.target,
    required this.onBack,
    required this.onSelect,
    required this.onRetry,
  });

  final List<AudioOutputDevice> devices;
  final String? fallbackName;
  final _SwitchState switchState;
  final AudioOutputDevice? target;
  final VoidCallback onBack;
  final ValueChanged<AudioOutputDevice> onSelect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = switchState == _SwitchState.failed;
    // The list never comes back empty: at worst it is the output in use.
    final rows = devices.isNotEmpty
        ? devices
        : [
            AudioOutputDevice(
              id: -1,
              name: fallbackName ?? 'This Mac',
              isBuiltIn: fallbackName == null,
              isCurrent: true,
            ),
          ];
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 12,
          top: 6,
          child: Semantics(
            button: true,
            label: 'Back',
            excludeSemantics: true,
            onTap: onBack,
            child: PressFeedback(
              borderRadius: BorderRadius.circular(12),
              child: GestureDetector(
                key: const ValueKey('picker-back'),
                behavior: HitTestBehavior.opaque,
                onTap: onBack,
                child: const SizedBox(
                  width: 24,
                  height: 24,
                  child: Icon(Icons.chevron_left_rounded, size: 20, color: Colors.white70),
                ),
              ),
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 32,
          child: Center(
            child: Text(
              'Audio Output',
              style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: -0.1),
            ),
          ),
        ),
        const Positioned(left: 0, right: 0, top: 32, height: 1, child: ColoredBox(color: Color(0x14FFFFFF))),
        Positioned(
          left: 12,
          right: 12,
          top: 36,
          height: failed ? 58 : 94,
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final d in rows) ...[
                  _PickerRow(
                    device: d,
                    connecting: switchState == _SwitchState.connecting && target?.id == d.id,
                    dimCheck: switchState == _SwitchState.connecting,
                    onTap: () => onSelect(d),
                  ),
                  const SizedBox(height: 4),
                ],
                if (rows.length <= 1)
                  const Padding(
                    padding: EdgeInsets.only(left: 10, top: 2),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'No other audio devices found',
                        style: TextStyle(color: Color(0x80FFFFFF), fontSize: 11, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (failed)
          Positioned(
            left: 12,
            right: 12,
            top: 98,
            height: 28,
            child: Container(
              padding: const EdgeInsets.only(left: 9, right: 4),
              decoration: BoxDecoration(
                color: NowPlayingTokens.warnBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: NowPlayingTokens.warn.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 12, color: NowPlayingTokens.warn),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      "Couldn't connect to ${target?.name ?? 'the device'}",
                      style: const TextStyle(color: NowPlayingTokens.warnCopy, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  PressFeedback(
                    borderRadius: BorderRadius.circular(6),
                    pressedScale: 0.94,
                    child: GestureDetector(
                      key: const ValueKey('picker-retry'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onRetry,
                      child: Container(
                        width: 44,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: NowPlayingTokens.warn.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Retry',
                          style: TextStyle(color: NowPlayingTokens.warn, fontSize: 10.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({required this.device, required this.connecting, required this.dimCheck, required this.onTap});

  final AudioOutputDevice device;
  final bool connecting;
  final bool dimCheck;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: device.isCurrent ? '${device.name}, in use' : device.name,
      excludeSemantics: true,
      onTap: onTap,
      child: PressFeedback(
        borderRadius: BorderRadius.circular(8),
        pressedScale: 0.985,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 28,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(
                    _glyphFor(device.kind),
                    size: 14,
                    color: Colors.white.withValues(alpha: device.isCurrent ? 1 : 0.8),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          device.name,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: device.isCurrent ? FontWeight.w600 : FontWeight.w400,
                            height: 1.15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (connecting)
                          const Text(
                            'Connecting…',
                            style: TextStyle(color: Color(0x80FFFFFF), fontSize: 10.5, height: 1.1),
                          ),
                      ],
                    ),
                  ),
                  if (connecting)
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.5, color: Colors.white70),
                    )
                  else if (device.isCurrent)
                    Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: NowPlayingTokens.pickerCheck.withValues(alpha: dimCheck ? 0.45 : 1),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
