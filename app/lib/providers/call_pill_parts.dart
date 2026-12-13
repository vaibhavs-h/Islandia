import 'dart:async';

import 'package:flutter/material.dart';

import 'call_layouts.dart';
import 'call_marks.dart';
import 'call_motion.dart';
import 'call_pill_tokens.dart';
import 'call_provider.dart';
import 'duration_format.dart';

/// How an app shows on a call pill: a small tile in its colour with its logo or a glyph. Anything
/// else falls back to the app's own icon (native sends it) or a plain phone.
class CallBrand {
  const CallBrand({required this.tile, required this.glyph, required this.glyphColor, this.logo, this.gradient});

  final Color tile;
  final IconData glyph;
  final Color glyphColor;

  /// A drawn logo that replaces the glyph (Google Meet, Teams, Zoom), given the tile's side.
  final Widget Function(double size)? logo;

  /// A tile that is a gradient rather than a flat colour.
  final Gradient? gradient;

  static final Map<String, CallBrand> _known = {
    'facetime': const CallBrand(tile: Color(0xFF30D158), glyph: Icons.videocam_rounded, glyphColor: Colors.white),
    'whatsapp': const CallBrand(tile: Color(0xFF25D366), glyph: Icons.call_rounded, glyphColor: Colors.white),
    'zoom': CallBrand(
      tile: const Color(0xFF0B5CFF),
      glyph: Icons.videocam_rounded,
      glyphColor: Colors.white,
      logo: (size) => ZoomWordmark(size: size),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2F7DFF), Color(0xFF0B5CFF)],
      ),
    ),
    'teams': CallBrand(
      tile: CallPillTokens.brandLightTile,
      glyph: Icons.groups_rounded,
      glyphColor: const Color(0xFF5059C9),
      logo: (size) => TeamsLogo(size: size),
    ),
    'discord': const CallBrand(tile: Color(0xFF5865F2), glyph: Icons.headset_mic_rounded, glyphColor: Colors.white),
    'slack': const CallBrand(
      tile: CallPillTokens.brandLightTile,
      glyph: Icons.tag_rounded,
      glyphColor: Color(0xFF611F69),
    ),
    'meet': CallBrand(
      tile: CallPillTokens.brandLightTile,
      glyph: Icons.videocam_rounded,
      glyphColor: const Color(0xFF00832D),
      logo: (size) => GoogleMeetLogo(size: size),
    ),
    'telegram': const CallBrand(tile: Color(0xFF229ED9), glyph: Icons.send_rounded, glyphColor: Colors.white),
    'skype': const CallBrand(tile: Color(0xFF00AFF0), glyph: Icons.call_rounded, glyphColor: Colors.white),
    'webex': const CallBrand(tile: Color(0xFF07C160), glyph: Icons.videocam_rounded, glyphColor: Colors.white),
    'signal': const CallBrand(tile: Color(0xFF3A76F0), glyph: Icons.chat_bubble_rounded, glyphColor: Colors.white),
  };

  /// The brand for an app or service name ("Google Meet", "Microsoft Teams"), or null when it is
  /// not one the designs draw.
  static CallBrand? of(String appName) {
    final name = appName.toLowerCase();
    for (final entry in _known.entries) {
      if (name.contains(entry.key)) return entry.value;
    }
    return null;
  }
}

/// A line of text as its layout places it: one line, ellipsised, vertically centred in [t]'s box.
/// [fill] false lets the text take only the room it needs (to sit beside an icon).
Widget callTextBox(CallText t, String text, Color color, {bool fill = true}) {
  final label = Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: color, fontSize: t.size, fontWeight: t.weight, letterSpacing: t.letterSpacing, height: 1.2),
  );
  return fill ? Align(alignment: Alignment.centerLeft, child: label) : label;
}

/// The running length as its layout places it: left-aligned and vertically centred in the box, in
/// the layout's size and weight; [ended] greys it.
Widget callDurationBox(CallText t, {DateTime? since, Duration? fixed, bool ended = false, Color? color}) {
  // Its own repaint boundary: the once-a-second roll never repaints the card around it.
  return RepaintBoundary(
    key: const ValueKey('call-duration'),
    child: Align(
      alignment: Alignment.centerLeft,
      child: RollingDuration(
        since: since,
        fixed: fixed,
        style: TextStyle(
          color: color ?? (ended ? CallPillTokens.endedDuration : CallPillTokens.textPrimary),
          fontSize: t.size,
          fontWeight: t.weight,
          letterSpacing: t.letterSpacing,
          height: 1.2,
        ),
      ),
    ),
  );
}

/// The collapsed pill's right-hand end: the live dot or the ended handset, then the length, packed
/// against the right edge so a call of any length (past an hour too) stays inside the rounded end.
/// [leadSlot] is the room the dot or handset takes with its gap.
Widget callCollapsedTail({required Widget? lead, required double leadSlot, required Widget duration}) {
  return Positioned.fill(
    child: Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lead != null) SizedBox(width: leadSlot, child: Align(alignment: Alignment.centerLeft, child: lead)),
            duration,
          ],
        ),
      ),
    ),
  );
}

bool _reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

// ─────────────────────────────────────────────────────────────────────────────
// The app's mark
// ─────────────────────────────────────────────────────────────────────────────

/// The app's mark in one continuous squircle (radius = size × 0.28) with a 1 px inner rim, so a
/// dark icon and a bright one hold the same shape: a brand tile with its glyph, the app's own
/// icon on a neutral tile, or a phone for an app nobody knows. [dim] is the ended look (72%).
class CallMarkSquircle extends StatelessWidget {
  const CallMarkSquircle({super.key, required this.event, required this.size, this.dim = false, this.circular = false});

  final CallEvent event;
  final double size;
  final bool dim;

  /// A full circle instead of the squircle: the collapsed pill's ends are round, and Now Playing's
  /// artwork there is a circle too.
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final radius = size * CallPillTokens.markRadiusFactor;
    final ShapeBorder shape = circular
        ? const CircleBorder()
        : RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));
    final app = event.appName.trim();
    final brand = app.isEmpty ? null : CallBrand.of(app);
    final icon = event.icon;
    // A native app's own icon is its real logo (Discord, FaceTime, Zoom...), so it wins over a drawn
    // tile. A web call's icon is the browser's, which says nothing about the service: those keep the
    // service's tile.
    final ownIcon = icon != null && !_isBrowser(event.appId);

    final Color fill;
    Gradient? gradient;
    final Widget content;
    if (ownIcon) {
      // The icon macOS gives for an app has its own squircle inside transparent padding (about
      // a fifth of the canvas), so it is scaled up to fill the mark the way the sheet draws it.
      final image = SizedBox(
        width: size,
        height: size,
        child: Transform.scale(
          scale: _iconFill,
          child: Image.memory(icon, width: size, height: size, fit: BoxFit.contain, gaplessPlayback: true),
        ),
      );
      return _dimmed(circular ? ClipOval(child: image) : image);
    }
    if (brand != null) {
      fill = brand.tile;
      gradient = brand.gradient;
      content = brand.logo != null ? (circular ? Transform.scale(scale: 0.8, child: brand.logo!(size)) : brand.logo!(size)) : Icon(brand.glyph, size: size * 0.6, color: brand.glyphColor);
    } else {
      fill = CallPillTokens.markUnknownBg;
      content = Icon(event.isVideo ? Icons.videocam_rounded : Icons.phone, size: size * 0.5, color: Colors.white);
    }

    final mark = SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: gradient == null ? fill : null, gradient: gradient, shape: shape),
        position: DecorationPosition.background,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: circular
                ? const CircleBorder(side: BorderSide(color: CallPillTokens.markInnerRim))
                : RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(radius),
                    side: const BorderSide(color: CallPillTokens.markInnerRim),
                  ),
          ),
          position: DecorationPosition.foreground,
          child: Center(child: content),
        ),
      ),
    );
    return _dimmed(circular ? ClipOval(child: mark) : mark);
  }

  /// How much a native icon is enlarged to cover its own transparent margin.
  static const double _iconFill = 1.18;

  Widget _dimmed(Widget mark) => dim ? Opacity(opacity: 0.72, child: mark) : mark;

  static const _browserIds = [
    'com.brave.Browser',
    'com.google.Chrome',
    'com.microsoft.edgemac',
    'company.thebrowser.Browser',
    'com.apple.Safari',
    'org.mozilla.firefox',
    'com.vivaldi.Vivaldi',
    'com.operasoftware.Opera',
  ];

  static bool _isBrowser(String? appId) => appId != null && _browserIds.any(appId.startsWith);
}

/// The app's mark at [size]: what the dashboard's call tile uses for the call.
class CallAppMark extends StatelessWidget {
  const CallAppMark({super.key, required this.event, required this.size, this.dim = false});

  final CallEvent event;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) => CallMarkSquircle(event: event, size: size, dim: dim);
}

// ─────────────────────────────────────────────────────────────────────────────
// The live dot
// ─────────────────────────────────────────────────────────────────────────────

/// The green dot that says a call is live: it breathes slowly (2400 ms, ping-pong) and stands
/// perfectly still under Reduce Motion.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.size = 6});

  final double size;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: CallMotion.breathe);
  late final Animation<double> _curve = CurvedAnimation(parent: _controller, curve: kCurveBreath);
  late final Animation<double> _opacity = Tween<double>(begin: 0.45, end: 1.0).animate(_curve);
  late final Animation<double> _scale = Tween<double>(begin: 0.88, end: 1.10).animate(_curve);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = DecoratedBox(
      decoration: const BoxDecoration(color: CallPillTokens.liveGreen, shape: BoxShape.circle),
      child: SizedBox(width: widget.size, height: widget.size),
    );
    // Its own tiny repaint boundary: the breathing never repaints the card around it. Still, at full
    // brightness, under Reduce Motion.
    return RepaintBoundary(
      key: const ValueKey('live-dot'),
      child: _reduceMotion(context)
          ? dot
          : FadeTransition(
              opacity: _opacity,
              child: ScaleTransition(scale: _scale, child: dot),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The running length
// ─────────────────────────────────────────────────────────────────────────────

/// A call's length, `mm:ss` (`h:mm:ss` past an hour), in tabular figures. With [since] it counts
/// up every second and only the digits that change roll (the old one lifts out, the new one
/// rises in) so nothing around it moves; with [fixed] it is a still number (a call that ended).
/// Under Reduce Motion a changed digit simply swaps.
class RollingDuration extends StatefulWidget {
  const RollingDuration({super.key, this.since, this.fixed, required this.style, this.now = DateTime.now})
    : assert(since != null || fixed != null, 'give it a start time or a fixed length');

  /// When the call connected. Null with [fixed] set means the length is not moving.
  final DateTime? since;
  final Duration? fixed;
  final TextStyle style;

  /// The clock, for tests.
  final DateTime Function() now;

  @override
  State<RollingDuration> createState() => _RollingDurationState();
}

class _RollingDurationState extends State<RollingDuration> with SingleTickerProviderStateMixin {
  /// The roll: the old digit leaves in 110 ms, the new one arrives 20 ms later over 160 ms.
  static const Duration _rollTime = Duration(milliseconds: CallMotion.rollInDelayMs + CallMotion.rollInMs);

  late final AnimationController _roll = AnimationController(vsync: this, duration: _rollTime);
  Timer? _timer;
  late String _text = _format();
  String _previous = '';
  bool _rolling = false;

  bool get _counts => widget.since != null && widget.fixed == null;

  String _format() {
    final fixed = widget.fixed;
    if (fixed != null) return formatDuration(fixed);
    final since = widget.since;
    if (since == null) return formatDuration(Duration.zero);
    final d = widget.now().difference(since);
    return formatDuration(d.isNegative ? Duration.zero : d);
  }

  @override
  void initState() {
    super.initState();
    _roll.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) setState(() => _rolling = false);
    });
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant RollingDuration old) {
    super.didUpdateWidget(old);
    _syncTimer();
    _update(animate: false);
  }

  void _syncTimer() {
    if (_counts && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) _update(animate: true);
      });
    } else if (!_counts) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _update({required bool animate}) {
    final next = _format();
    if (next == _text) return;
    if (!animate) {
      // A new start time or length from outside: just show it (this runs during a build).
      _roll.stop();
      _text = next;
      _rolling = false;
      return;
    }
    final canRoll = !_reduceMotion(context) && next.length == _text.length;
    setState(() {
      _previous = _text;
      _text = next;
      _rolling = canRoll;
    });
    if (canRoll) _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style.copyWith(fontFeatures: CallPillTokens.tabular);
    if (!_rolling) return Text(_text, maxLines: 1, softWrap: false, style: style);
    return AnimatedBuilder(
      animation: _roll,
      builder: (context, _) {
        final ms = _roll.value * (CallMotion.rollInDelayMs + CallMotion.rollInMs);
        final out = kCurveCollapse.transform((ms / CallMotion.rollOutMs).clamp(0.0, 1.0));
        final into = kCurveExpand.transform(((ms - CallMotion.rollInDelayMs) / CallMotion.rollInMs).clamp(0.0, 1.0));
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _text.length; i++)
              if (_text[i] == _previous[i])
                Text(_text[i], style: style)
              else
                ClipRect(
                  child: Stack(
                    children: [
                      Opacity(
                        opacity: into,
                        child: Transform.translate(
                          offset: Offset(0, 6 * (1 - into)),
                          child: Text(_text[i], style: style),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        top: 0,
                        child: Opacity(
                          opacity: 1 - out,
                          child: Transform.translate(
                            offset: Offset(0, -6 * out),
                            child: Text(_previous[i], style: style),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The Open capsule
// ─────────────────────────────────────────────────────────────────────────────

/// "Open ↗": the only button on a call. A dark capsule with a top-lit rim; hovering lightens it
/// and nudges the arrow, pressing dips it. Under Reduce Motion only the colour changes.
class OpenCapsule extends StatefulWidget {
  const OpenCapsule({super.key, required this.label, required this.onTap, this.compact = false});

  /// What a screen reader says, e.g. "Open Google Meet".
  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<OpenCapsule> createState() => _OpenCapsuleState();
}

class _OpenCapsuleState extends State<OpenCapsule> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion(context);
    // The sheet draws one capsule everywhere (64 × 24): the compact flag no longer changes it.
    const height = CallPillTokens.openHeight;
    final radius = BorderRadius.circular(height / 2);
    final fill = _pressed
        ? CallPillTokens.controlBgPress
        : (_hovered ? CallPillTokens.controlBgHover : CallPillTokens.controlBg);
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedOpacity(
            // Reduce Motion: pressing dims the capsule instead of squeezing it.
            opacity: _pressed && reduce ? 0.84 : 1.0,
            duration: CallMotion.pressDown,
            child: AnimatedScale(
              scale: _pressed && !reduce ? 0.96 : 1.0,
              duration: _pressed ? CallMotion.pressDown : CallMotion.release,
              curve: _pressed ? kCurveExpand : kCurvePop,
              child: CustomPaint(
                foregroundPainter: _RimPainter(radius: radius),
                child: AnimatedContainer(
                  duration: CallMotion.hover,
                  curve: kCurveExpand,
                  width: CallPillTokens.openWidth,
                  height: height,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: fill, borderRadius: radius),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text('Open', maxLines: 1, style: CallPillTokens.openLabel),
                        const SizedBox(width: 6),
                        AnimatedSlide(
                          offset: _hovered && !reduce ? const Offset(1.5 / 11, -1.5 / 11) : Offset.zero,
                          duration: CallMotion.hover,
                          curve: kCurveExpand,
                          child: const Icon(Icons.north_east_rounded, size: 11, color: CallPillTokens.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RimPainter extends CustomPainter {
  const _RimPainter({required this.radius});

  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [CallPillTokens.controlRimTop, CallPillTokens.controlRimBottom],
      ).createShader(rect);
    canvas.drawRRect(radius.toRRect(rect).deflate(0.5), paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
}
