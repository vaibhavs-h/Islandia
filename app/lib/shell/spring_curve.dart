import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// A spring as an animation [Curve], so implicit animations (AnimatedPositioned,
/// TweenAnimationBuilder…) can move with spring physics over a fixed duration.
/// The spring is simulated from 0 to 1 at rest; [settle] is how much simulated
/// time the curve's 0 → 1 spans, so choose it near the spring's real settling
/// time and give the animation that same duration.
class SpringCurve extends Curve {
  SpringCurve({double stiffness = 340, double damping = 36, double mass = 1, this.settle = const Duration(milliseconds: 260)})
    : _simulation = SpringSimulation(SpringDescription(mass: mass, stiffness: stiffness, damping: damping), 0, 1, 0);

  final SpringSimulation _simulation;
  final Duration settle;

  @override
  double transformInternal(double t) => _simulation.x(t * settle.inMicroseconds / Duration.microsecondsPerSecond);

  /// Critically damped (no overshoot): tiles gliding to a new slot.
  static final SpringCurve glide = SpringCurve(stiffness: 340, damping: 36, settle: const Duration(milliseconds: 280));

  /// Lightly under-damped (one small overshoot): things arriving.
  static final SpringCurve arrive = SpringCurve(stiffness: 380, damping: 30, settle: const Duration(milliseconds: 300));
}
