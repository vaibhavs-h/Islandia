import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The screenshot pill's countdown: a whitish line along the pill's border that shrinks as its
/// time runs out. It is drawn symmetrically: at the start it wraps the whole outline, then it opens at
/// 12 o'clock (under the notch) and both ends travel round to 6 o'clock, where the last of it
/// disappears. Held (the pointer rests on the pill) it stays whole and a little brighter; in the last
/// two seconds it brightens and thickens a touch.
///
/// [deadline] is when the pill hands back and [total] how long it was given; the line is
/// `(deadline - now) / total`. Nothing runs while [held].
class PerimeterTimer extends StatefulWidget {
  const PerimeterTimer({super.key, required this.deadline, required this.total, required this.held, this.now = DateTime.now});

  final DateTime? deadline;
  final Duration total;
  final bool held;

  /// The clock, for tests.
  final DateTime Function() now;

  @override
  State<PerimeterTimer> createState() => _PerimeterTimerState();
}

class _PerimeterTimerState extends State<PerimeterTimer> with TickerProviderStateMixin {
  late final AnimationController _tick = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  /// 0 while it counts down, 1 while held: the line refills and brightens as it goes up.
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: widget.held ? 1 : 0,
  );

  /// A refill after a new screenshot took over (200 ms), with a brief brightening as it tops up.
  late final AnimationController _refill = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  double _refillFrom = 1;

  /// The line draws in as the pill arrives.
  late final AnimationController _appear = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..forward();

  @override
  void initState() {
    super.initState();
    _syncTick();
  }

  @override
  void didUpdateWidget(covariant PerimeterTimer old) {
    super.didUpdateWidget(old);
    if (old.held != widget.held) {
      widget.held ? _hold.forward() : _hold.reverse();
    }
    // The time started over while nobody was holding it (a second screenshot arrived): the line refills
    // smoothly instead of jumping.
    if (!widget.held && !old.held && !MediaQuery.maybeDisableAnimationsOf(context).orFalse) {
      final before = _fractionOf(old.deadline, old.total);
      final after = _fractionOf(widget.deadline, widget.total);
      if (after - before > 0.08) {
        _refillFrom = before;
        _refill.forward(from: 0);
      }
    }
    _syncTick();
  }

  double _fractionOf(DateTime? deadline, Duration total) {
    final totalMs = total.inMilliseconds;
    final leftMs = deadline == null ? totalMs : deadline.difference(widget.now()).inMilliseconds.clamp(0, totalMs);
    return totalMs <= 0 ? 1.0 : leftMs / totalMs;
  }

  void _syncTick() {
    if (widget.held && _hold.value >= 1) {
      _tick.stop();
    } else if (!_tick.isAnimating) {
      _tick.repeat();
    }
  }

  @override
  void dispose() {
    _tick.dispose();
    _hold.dispose();
    _appear.dispose();
    _refill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: Listenable.merge([_tick, _hold, _appear, _refill]),
      builder: (context, _) {
        // Keep the clock running until the refill has finished.
        if (widget.held && _hold.value >= 1 && _tick.isAnimating) _tick.stop();
        final deadline = widget.deadline;
        final totalMs = widget.total.inMilliseconds;
        final leftMs = deadline == null ? totalMs : deadline.difference(widget.now()).inMilliseconds.clamp(0, totalMs);
        var fraction = totalMs <= 0 ? 1.0 : leftMs / totalMs;
        var crest = 0.0;
        if (_refill.isAnimating) {
          fraction = _refillFrom + (fraction - _refillFrom) * Curves.easeOutCubic.transform(_refill.value);
          crest = 1 - _refill.value;
        }
        return CustomPaint(
          painter: PerimeterTimerPainter(
            crest: crest,
            fraction: fraction,
            held: reduce ? (widget.held ? 1 : 0) : _hold.value,
            secondsLeft: leftMs / 1000,
            appear: reduce ? 1 : Curves.easeOut.transform(_appear.value),
            reduceMotion: reduce,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class PerimeterTimerPainter extends CustomPainter {
  const PerimeterTimerPainter({
    required this.fraction,
    required this.held,
    required this.secondsLeft,
    required this.appear,
    required this.reduceMotion,
    this.crest = 0,
  });

  /// 0..1: the brief brightening while the line refills after a new screenshot.
  final double crest;

  /// How much of the outline is left (1 = all of it).
  final double fraction;

  /// 0..1: how held it is (refilled and brighter).
  final double held;
  final double secondsLeft;
  final double appear;
  final bool reduceMotion;

  /// The line is 4 pt thick (5 in the last two seconds) and its outer edge sits 1.5 pt in from the pill's edge,
  /// so its centre is 3.5 pt in.
  static const double baseWidth = 4;
  static const double inset = 1.5 + baseWidth / 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(inset);
    final radius = math.min(24.0, size.height / 2) - inset;
    final path = outline(rect, radius);
    final metric = path.computeMetrics().first;
    final length = metric.length;

    // Held refills the line; counting down it is what is left, centred on 6 o'clock.
    final shown = (fraction + (1 - fraction) * held).clamp(0.0, 1.0);
    if (shown <= 0) return;

    // The last two seconds: brighter and a touch thicker (a step, not a flash), over 220 ms.
    final emphasis = held >= 1 ? 0.0 : ((2.0 - secondsLeft) / 0.22).clamp(0.0, 1.0);
    final baseAlpha = 0.34 + (0.46 - 0.34) * held;
    final alpha = ((baseAlpha + (0.62 - baseAlpha) * emphasis) + 0.18 * crest).clamp(0.0, 1.0) * appear;
    final width = baseWidth + 1.0 * emphasis;

    final half = length * shown / 2;
    final centre = length / 2; // 6 o'clock
    final segment = metric.extractPath(math.max(0, centre - half), math.min(length, centre + half));

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = Colors.white.withValues(alpha: alpha);
    if (emphasis > 0 && !reduceMotion) {
      canvas.drawPath(
        segment,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width + 4
          ..color = Colors.white.withValues(alpha: 0.18 * emphasis * appear)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawPath(segment, paint);
  }

  /// The rounded outline, clockwise from 12 o'clock (so the 6 o'clock point is exactly half way round).
  static Path outline(Rect rect, double r) {
    final path = Path()..moveTo(rect.center.dx, rect.top);
    path.lineTo(rect.right - r, rect.top);
    path.arcToPoint(Offset(rect.right, rect.top + r), radius: Radius.circular(r));
    path.lineTo(rect.right, rect.bottom - r);
    path.arcToPoint(Offset(rect.right - r, rect.bottom), radius: Radius.circular(r));
    path.lineTo(rect.left + r, rect.bottom);
    path.arcToPoint(Offset(rect.left, rect.bottom - r), radius: Radius.circular(r));
    path.lineTo(rect.left, rect.top + r);
    path.arcToPoint(Offset(rect.left + r, rect.top), radius: Radius.circular(r));
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(PerimeterTimerPainter old) =>
      old.fraction != fraction ||
      old.held != held ||
      old.secondsLeft != secondsLeft ||
      old.appear != appear ||
      old.crest != crest ||
      old.reduceMotion != reduceMotion;
}

extension on bool? {
  bool get orFalse => this ?? false;
}
