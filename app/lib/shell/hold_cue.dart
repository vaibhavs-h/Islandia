import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import 'spring_curve.dart';

/// A very quiet cue that whatever is on the pill will hand back soon, and that
/// the pointer is holding it open.
///
/// A hairline in the unused bottom edge of the pill. For the last [span] before
/// [deadline] it fades in and shrinks symmetrically towards the centre; while
/// [held] (the pointer is on the pill) it stays full, a little wider and
/// brighter, and nothing ticks. It is invisible the rest of the time and costs
/// nothing then: no ticker runs until the last [span] begins. A [HoldCueStyle]
/// sets its lengths, brightness and how it springs in and out of the held state.
class HoldCue extends StatefulWidget {
  const HoldCue({
    super.key,
    required this.deadline,
    required this.held,
    required this.compact,
    this.span,
    this.style = HoldCueStyle.standard,
  });

  /// When the card hands back; null for "never" (nothing is counting down).
  final DateTime? deadline;

  /// The pointer is on the pill, so the countdown is paused.
  final bool held;

  /// True for the collapsed pill (a shorter line), false for the expanded one.
  final bool compact;

  /// How long before [deadline] the cue shows. Defaults to the style's span, then two seconds.
  final Duration? span;

  final HoldCueStyle style;

  @override
  State<HoldCue> createState() => _HoldCueState();
}

class _HoldCueState extends State<HoldCue> with TickerProviderStateMixin {
  static const Duration _defaultSpan = Duration(seconds: 2);

  late final AnimationController _drain = AnimationController(vsync: this);

  /// 0 while the pointer is away, 1 while it holds the pill; eased by the style's spring in and
  /// fade out.
  late final AnimationController _hold = AnimationController(vsync: this, value: widget.held ? 1 : 0);
  Timer? _arm;

  Duration get _span => widget.span ?? widget.style.span ?? _defaultSpan;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(HoldCue old) {
    super.didUpdateWidget(old);
    if (old.held != widget.held) _moveHold();
    if (old.deadline != widget.deadline || old.held != widget.held || old.span != widget.span) _schedule();
  }

  void _moveHold() {
    final style = widget.style;
    if (widget.held) {
      final duration = style.holdIn;
      if (duration == null) {
        _hold.value = 1;
      } else {
        _hold.animateTo(
          1,
          duration: duration,
          curve: SpringCurve(settle: duration),
        );
      }
    } else {
      final duration = style.exitFade;
      if (duration == null) {
        _hold.value = 0;
      } else {
        _hold.animateTo(0, duration: duration, curve: Curves.easeOut);
      }
    }
  }

  void _schedule() {
    _arm?.cancel();
    _drain.stop();
    final deadline = widget.deadline;
    if (deadline == null || widget.held) {
      setState(() {});
      return;
    }
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _drain.value = 0;
      setState(() {});
      return;
    }
    if (remaining <= _span) {
      _startDrain(remaining);
    } else {
      // Nothing to draw yet: wake up when the last span begins.
      _drain.value = 1;
      _arm = Timer(remaining - _span, () {
        if (mounted) _startDrain(_span);
      });
    }
    setState(() {});
  }

  void _startDrain(Duration remaining) {
    _drain.duration = remaining;
    _drain.value = remaining.inMicroseconds / _span.inMicroseconds;
    _drain.reverse();
  }

  @override
  void dispose() {
    _arm?.cancel();
    _drain.dispose();
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deadline = widget.deadline;
    if (deadline == null) return const SizedBox.shrink();
    final style = widget.style;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final base = widget.compact ? style.widthCompact : style.widthExpanded;
    final heldWidth = base * style.heldFactor + style.heldExtra;

    // Reduce Motion: no shrinking bar. A still dash for the last stretch (and brighter while held).
    if (reduce && style.reduceHeldOpacity != null) {
      return AnimatedBuilder(
        animation: _hold,
        builder: (context, _) {
          final counting = deadline.difference(DateTime.now()) <= _span;
          if (!counting && _hold.value == 0) return const SizedBox.shrink();
          final rest = counting ? style.reduceOpacity : 0.0;
          final opacity = rest + (style.reduceHeldOpacity! - rest) * _hold.value;
          return _line(width: style.reduceDash, opacity: opacity, scaleX: 1);
        },
      );
    }
    if (widget.held && style.holdIn == null) {
      return _line(width: heldWidth, opacity: style.heldOpacity, scaleX: 1);
    }
    if (reduce && !widget.held) {
      if (deadline.difference(DateTime.now()) > _span) return const SizedBox.shrink();
      return _line(width: style.reduceDash, opacity: style.reduceOpacity, scaleX: 1);
    }
    return AnimatedBuilder(
      animation: Listenable.merge([_drain, _hold]),
      builder: (context, _) {
        final h = _hold.value;
        final counting = deadline.difference(DateTime.now()) <= _span;
        if (!counting && h == 0 && !widget.held) return const SizedBox.shrink();
        final t = _drain.value.clamp(0.0, 1.0);
        // Fade in over the first part of the span and out over the last.
        final fadeIn = ((1.0 - t) * _span.inMilliseconds / style.fadeIn.inMilliseconds).clamp(0.0, 1.0);
        final fadeOut = (t * _span.inMilliseconds / style.tail.inMilliseconds).clamp(0.0, 1.0);
        final drainOpacity = counting ? style.restingOpacity * fadeIn * fadeOut : 0.0;
        final drainScale = counting ? t : 0.0;
        // Held: the line is full and a little longer and brighter; it eases there and back.
        final width = base + (heldWidth - base) * h;
        final scaleX = drainScale + (1.0 - drainScale) * h;
        final opacity = drainOpacity + (style.heldOpacity - drainOpacity) * h;
        return _line(width: width, opacity: opacity, scaleX: scaleX);
      },
    );
  }

  Widget _line({required double width, required double opacity, required double scaleX}) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: widget.compact ? 2 : 2.5),
          child: RepaintBoundary(
            child: Transform.scale(
              scaleX: scaleX,
              child: Container(
                width: width,
                height: 1.5,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: opacity.clamp(0.0, 1.0)),
                  borderRadius: BorderRadius.circular(0.75),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
