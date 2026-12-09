import 'package:flutter/animation.dart';

/// §02/§13's shared motion primitives. One set of constants, used by every
/// activity — no activity hand-rolls its own animation.
class IslandMotion {
  IslandMotion._();

  /// Expanding (hover or tap). Shared by the native window-frame animation
  /// (MainFlutterWindow.setPillFrame's CAMediaTimingFunction — keep the two in
  /// sync if either changes) and every Dart-side transition, so chrome and
  /// content move as one surface. 340ms with a fast out-curve reads as
  /// attentive; the old 700ms felt sluggish for a hover-triggered utility.
  static const Duration expansionDuration = Duration(milliseconds: 340);

  /// Collapsing is deliberately quicker and calmer than expanding: tidy, not
  /// theatrical. The content leaves first ([collapseLeadIn] before the
  /// window starts to contract), then the shell follows.
  static const Duration collapseDuration = Duration(milliseconds: 250);
  static const Duration collapseLeadIn = Duration(milliseconds: 30);

  /// Pure ease-out, no overshoot — a bounce is itself a small reversal in
  /// velocity, which reads as "snappy," not "smooth." The native side uses
  /// the same four control points ([expansionCurvePoints]).
  static const Curve expansionCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const List<double> expansionCurvePoints = [0.16, 1.0, 0.3, 1.0];

  /// Collapse: starts firmly, settles with no overshoot.
  static const Curve collapseCurve = Cubic(0.32, 0.0, 0.2, 1.0);
  static const List<double> collapseCurvePoints = [0.32, 0.0, 0.2, 1.0];

  /// A touch of overshoot, for small foreground objects only (an icon
  /// landing, a checkmark popping in) — never for the shell itself.
  static const Curve popCurve = Cubic(0.175, 0.885, 0.32, 1.14);

  /// A *different* activity taking the top slot (Now Playing stopping,
  /// battery resuming its place; a Bluetooth notification arriving over
  /// whatever was showing) — no box resize is usually involved, just a
  /// content swap, so this is its own, shorter fade rather than reusing
  /// [expansionDuration]. See IslandShell._crossFadedContent.
  static const Duration activitySwapDuration = Duration(milliseconds: 360);

  /// The Shelf's own arrival entrance (scale-and-settle) — see
  /// shelf_activity.dart's _ArrivalAnimated. Deliberately allowed a touch of
  /// overshoot ([shelfArrivalCurve]), unlike every other motion constant
  /// here: an item *landing* with a little weight reads as more premium
  /// than a plain ease-in, and this is the one Shelf moment confirmed as
  /// wanting exactly that (a scale-up-then-settle, not a flat fade) rather
  /// than matching the rest of the app's deliberately bounce-free house
  /// style.
  static const Duration shelfArrivalDuration = Duration(milliseconds: 450);
  static const Curve shelfArrivalCurve = Curves.easeOutBack;

  /// The Shelf's two exit transitions — a successful drag-out (calmer,
  /// confirms with a brief checkmark) vs. a delete (snappier, sharper) —
  /// see shelf_activity.dart's _ShelfExitAnimated. island_shell.dart's own
  /// Shelf listener waits exactly one of these durations (matching
  /// [emptyReason]) before actually removing the activity from the stack,
  /// so the animation has time to play out on real, still-registered
  /// content instead of being cut off by an immediate removal.
  static const Duration shelfDragOutExitDuration = Duration(milliseconds: 550);
  static const Duration shelfDeleteExitDuration = Duration(milliseconds: 260);
  static const Curve shelfExitCurve = Curves.easeInCubic;

  /// Where each part of the expanded content sits on the expand clock, in
  /// ms. The shell uses these for the generic fades; activities use
  /// [expansionStage] for their own finer stagger.
  static const int collapsedOutMs = 110;
  static const int expandedInStartMs = 70;
  static const int expandedInMs = 250;
  static const int collapsingOutMs = 100;
  static const int collapsedBackStartMs = 110;
  static const int collapsedBackMs = 160;

  /// Opacity and vertical glide (logical px) of the collapsed and expanded
  /// layers at controller value [t] (0 collapsed, 1 expanded), in whichever
  /// direction [status] says the controller is travelling.
  ///
  /// Expanding: the collapsed row clears in 110ms, then the expanded layer
  /// glides down and fades in. Collapsing: the expanded layer clears first in
  /// 100ms (ease-in), then the collapsed row settles back in.
  static ExpansionFades expansionFades(double t, AnimationStatus status) {
    if (status == AnimationStatus.completed || t >= 1.0) return const ExpansionFades(0, 0, 1, 0);
    if (status == AnimationStatus.dismissed || t <= 0.0) return const ExpansionFades(1, 0, 0, 0);
    if (status == AnimationStatus.reverse) {
      final e = (1.0 - t) * (collapseLeadIn + collapseDuration).inMilliseconds;
      final out = Curves.easeIn.transform((e / collapsingOutMs).clamp(0.0, 1.0));
      final back = Curves.easeOutCubic.transform(((e - collapsedBackStartMs) / collapsedBackMs).clamp(0.0, 1.0));
      return ExpansionFades(back, 3.0 * (1.0 - back), 1.0 - out, -4.0 * out);
    }
    final e = t * expansionDuration.inMilliseconds;
    final out = Curves.easeOut.transform((e / collapsedOutMs).clamp(0.0, 1.0));
    final inn = Curves.easeOutCubic.transform(((e - expandedInStartMs) / expandedInMs).clamp(0.0, 1.0));
    return ExpansionFades(1.0 - out, -4.0 * out, inn, -5.0 * (1.0 - inn));
  }

  /// 0..1 progress of the window [startMs, startMs + durationMs] on the
  /// expand clock, for staggering parts of an expanded card. Only the forward
  /// (expanding) direction is staged: collapsing fades the whole layer
  /// together, so parts report fully in.
  static double expansionStage(
    Animation<double> animation, {
    required int startMs,
    required int durationMs,
    Curve curve = Curves.easeOutCubic,
  }) {
    if (animation.status != AnimationStatus.forward) return animation.status == AnimationStatus.dismissed ? 0.0 : 1.0;
    final e = animation.value * expansionDuration.inMilliseconds;
    return curve.transform(((e - startMs) / durationMs).clamp(0.0, 1.0));
  }
}

/// See [IslandMotion.expansionFades]. `collapsedDy` / `expandedDy` are the
/// layers' vertical offsets in logical px.
class ExpansionFades {
  const ExpansionFades(this.collapsedOpacity, this.collapsedDy, this.expandedOpacity, this.expandedDy);

  final double collapsedOpacity;
  final double collapsedDy;
  final double expandedOpacity;
  final double expandedDy;
}
