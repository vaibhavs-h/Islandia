import 'package:flutter/widgets.dart';

import 'motion.dart';

/// Hands the shell's expand/collapse clock down to whatever activity is on
/// screen, so an expanded card can stagger its own parts (icon, text, hint)
/// instead of appearing as one block. Absent in isolation (tests, the
/// gallery), where [ExpansionStaged] simply shows its child fully in.
class IslandExpansion extends InheritedWidget {
  const IslandExpansion({super.key, required this.animation, required super.child});

  /// 0 collapsed → 1 expanded.
  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<IslandExpansion>()?.animation;

  @override
  bool updateShouldNotify(IslandExpansion oldWidget) => animation != oldWidget.animation;
}

/// One staggered part of an expanded card: scales up from [scaleFrom] and/or
/// glides down from [dy] px above, and fades in, over the window
/// [startMs]…[startMs + durationMs] of the expand clock. See
/// [IslandMotion.expansionStage]. Only animates while expanding.
class ExpansionStaged extends StatelessWidget {
  const ExpansionStaged({
    super.key,
    required this.startMs,
    required this.durationMs,
    required this.child,
    this.scaleFrom = 1.0,
    this.dy = 0.0,
    this.fade = true,
  });

  final int startMs;
  final int durationMs;
  final double scaleFrom;
  final double dy;
  final bool fade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = IslandExpansion.maybeOf(context);
    if (animation == null) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final p = IslandMotion.expansionStage(animation, startMs: startMs, durationMs: durationMs);
        Widget result = child!;
        if (scaleFrom != 1.0) result = Transform.scale(scale: scaleFrom + (1.0 - scaleFrom) * p, child: result);
        if (dy != 0.0) result = Transform.translate(offset: Offset(0, dy * (1.0 - p)), child: result);
        if (fade && p < 1.0) result = Opacity(opacity: p, child: result);
        return result;
      },
    );
  }
}

/// A checkmark whose stroke draws on as [progress] goes 0 → 1.
class DrawnCheck extends StatelessWidget {
  const DrawnCheck({super.key, required this.progress, required this.color, required this.size, this.strokeWidth});

  final double progress;
  final Color color;
  final double size;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _CheckPainter(progress: progress, color: color, strokeWidth: strokeWidth ?? size * 0.12),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({required this.progress, required this.color, required this.strokeWidth});

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.24, size.height * 0.53)
      ..lineTo(size.width * 0.43, size.height * 0.72)
      ..lineTo(size.width * 0.77, size.height * 0.33);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0)), paint);
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.progress != progress || old.color != color || old.strokeWidth != strokeWidth;
}

/// A circle that pops in with a touch of overshoot while its checkmark draws
/// on — the shared "this succeeded" moment (a download finishing, a drag-out
/// landing). Plays once when first built.
class CheckPop extends StatefulWidget {
  const CheckPop({
    super.key,
    required this.size,
    required this.circleColor,
    required this.checkColor,
    this.border,
    this.delay = Duration.zero,
  });

  final double size;
  final Color circleColor;
  final Color checkColor;
  final BoxBorder? border;
  final Duration delay;

  @override
  State<CheckPop> createState() => _CheckPopState();
}

class _CheckPopState extends State<CheckPop> with SingleTickerProviderStateMixin {
  static const int _popMs = 190;
  static const int _drawStartMs = 40;
  static const int _drawMs = 170;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _drawStartMs + _drawMs),
  );

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _controller.forward();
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
    final total = (_drawStartMs + _drawMs).toDouble();
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final e = _controller.value * total;
        final pop = IslandMotion.popCurve.transform((e / _popMs).clamp(0.0, 1.0));
        final draw = Curves.easeOutCubic.transform(((e - _drawStartMs) / _drawMs).clamp(0.0, 1.0));
        return Opacity(
          opacity: pop.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.72 + 0.28 * pop,
            child: Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(color: widget.circleColor, shape: BoxShape.circle, border: widget.border),
              alignment: Alignment.center,
              child: DrawnCheck(progress: draw, color: widget.checkColor, size: widget.size * 0.62),
            ),
          ),
        );
      },
    );
  }
}

/// The three beats every expanded card staggers its parts on, so all the
/// cards read as one family. Wrap the leading icon/artwork in [StagedIcon],
/// the title/body text in [StagedText], and any secondary line or controls in
/// [StagedControls]. Each only animates while the card is expanding (see
/// [ExpansionStaged]); collapsing fades the whole layer together.
class StagedIcon extends StatelessWidget {
  const StagedIcon({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ExpansionStaged(startMs: IslandMotion.expandedInStartMs, durationMs: 240, scaleFrom: 0.86, child: child);
}

class StagedText extends StatelessWidget {
  const StagedText({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ExpansionStaged(startMs: 100, durationMs: 220, dy: -5, child: child);
}

class StagedControls extends StatelessWidget {
  const StagedControls({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ExpansionStaged(startMs: 140, durationMs: 180, child: child);
}

/// Press and hover feedback for a button: it nudges to [pressedScale] while
/// pressed (80ms in, 120ms back) and picks up a faint white wash (120ms) under
/// the pointer. Wrap the whole button; taps pass straight through to it. Pass
/// the button's own [borderRadius] so the wash matches its shape.
class PressFeedback extends StatefulWidget {
  const PressFeedback({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.pressedScale = 0.96,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double pressedScale;

  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? widget.pressedScale : 1.0,
          duration: Duration(milliseconds: _pressed ? 80 : 120),
          curve: Curves.easeOut,
          child: Stack(
            children: [
              widget.child,
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOut,
                    decoration: BoxDecoration(
                      color: Color.fromRGBO(255, 255, 255, _hovered ? 0.1 : 0.0),
                      borderRadius: widget.borderRadius,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A number that rolls when it changes: the old value slides 4 px out and
/// fades while the new one slides in from the same side (180 ms,
/// easeOutCubic). An increase rolls upward, a decrease downward. Static
/// otherwise — pass [value] (the number behind [text]) so the direction is
/// known; without it the roll always runs upward.
class RollingText extends StatefulWidget {
  const RollingText({super.key, required this.text, required this.style, this.value});

  final String text;
  final TextStyle style;
  final num? value;

  @override
  State<RollingText> createState() => _RollingTextState();
}

class _RollingTextState extends State<RollingText> {
  int _direction = 1;

  @override
  void didUpdateWidget(covariant RollingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.value;
    final before = oldWidget.value;
    if (now != null && before != null && now != before) _direction = now > before ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final currentKey = ValueKey<String>(widget.text);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final incoming = child.key == currentKey;
        return FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (incoming ? _direction : -_direction) * 4.0 * (1 - animation.value)),
              child: child,
            ),
          ),
        );
      },
      child: Text(widget.text, key: currentKey, style: widget.style, maxLines: 1),
    );
  }
}
