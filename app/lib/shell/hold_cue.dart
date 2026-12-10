import 'dart:async';

import 'package:flutter/material.dart';

/// A very quiet cue that whatever is on the pill will hand back soon, and that
/// the pointer is holding it open.
///
/// A hairline in the unused bottom edge of the pill. For the last [span] before
/// [deadline] it fades in and shrinks symmetrically towards the centre; while
/// [held] (the pointer is on the pill) it stays full, a little wider and
/// brighter, and nothing ticks. It is invisible the rest of the time and costs
/// nothing then: no ticker runs until the last [span] begins.
class HoldCue extends StatefulWidget {
  const HoldCue({super.key, required this.deadline, required this.held, required this.compact, this.span});

  /// When the card hands back; null for "never" (nothing is counting down).
  final DateTime? deadline;

  /// The pointer is on the pill, so the countdown is paused.
  final bool held;

  /// True for the collapsed pill (a shorter line), false for the expanded one.
  final bool compact;

  /// How long before [deadline] the cue shows. Defaults to two seconds.
  final Duration? span;

  @override
  State<HoldCue> createState() => _HoldCueState();
}

class _HoldCueState extends State<HoldCue> with SingleTickerProviderStateMixin {
  static const Duration _defaultSpan = Duration(seconds: 2);

  late final AnimationController _drain = AnimationController(vsync: this);
  Timer? _arm;

  Duration get _span => widget.span ?? _defaultSpan;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(HoldCue old) {
    super.didUpdateWidget(old);
    if (old.deadline != widget.deadline || old.held != widget.held || old.span != widget.span) _schedule();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deadline = widget.deadline;
    if (deadline == null) return const SizedBox.shrink();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final base = widget.compact ? 32.0 : 52.0;
    if (widget.held) {
      return _line(width: base + 8, opacity: 0.40, scaleX: 1);
    }
    final remaining = deadline.difference(DateTime.now());
    if (remaining > _span) return const SizedBox.shrink();
    if (reduce) return _line(width: 24, opacity: 0.18, scaleX: 1);
    return AnimatedBuilder(
      animation: _drain,
      builder: (context, _) {
        final t = _drain.value.clamp(0.0, 1.0);
        // Fade in over the first 200 ms of the span and out over the last 250.
        final fadeIn = ((1.0 - t) * _span.inMilliseconds / 200).clamp(0.0, 1.0);
        final fadeOut = (t * _span.inMilliseconds / 250).clamp(0.0, 1.0);
        return _line(width: base, opacity: 0.20 * fadeIn * fadeOut, scaleX: t);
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
