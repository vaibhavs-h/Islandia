import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

import '../shell/motion.dart';
import '../shell/spring_curve.dart';

/// The call pills' motion vocabulary: five named curves/springs and the timings of the approved
/// motion spec (its master timing table), as constants, so every part of the call family — and the
/// transitions between its pieces — moves with the same few curves.
///
/// Hard rule of the spec: only transform, opacity and colour animate; a pill's own size never
/// animates between states of the same view.

/// Crisp entrances, the divider draw-in, digit roll-in, hover and press-down. The app's own expand
/// curve (340 ms).
const Curve kCurveExpand = IslandMotion.expansionCurve;

/// Clean exits, receding layers, fast clear-aways. The app's own collapse curve (250 ms).
const Curve kCurveCollapse = IslandMotion.collapseCurve;

/// Small foreground objects only (a mark landing, a chip popping, Open's release). Never a shell or
/// a card.
const Curve kCurvePop = IslandMotion.popCurve;

/// Critically damped (no overshoot, ~280–340 ms): reflows, shared-element glides, the countdown
/// hold, what rises back underneath.
const SpringDescription kSpringSettle = SpringDescription(mass: 1, stiffness: 340, damping: 36);

/// [kSpringSettle] as a [Curve] over [CallMotion.settle], for implicit animations.
final Curve kCurveSettle = SpringCurve(stiffness: 340, damping: 36, settle: CallMotion.settle);

/// A symmetric S-curve: the live dot's breathing and the calm green-to-grey settle.
const Curve kCurveBreath = Cubic(0.45, 0.05, 0.55, 0.95);

/// Animates [controller] to [target] on [kSpringSettle], keeping its current velocity so an
/// interruption never jumps.
TickerFuture animateSettle(AnimationController controller, double target) {
  final simulation = SpringSimulation(kSpringSettle, controller.value, target, controller.velocity);
  return controller.animateWith(simulation);
}

/// The spec's timings (milliseconds unless noted).
abstract final class CallMotion {
  // ── #02 joined entrance stagger (one 300 ms clock; each part has a start and a length) ─────────
  static const int staggerMs = 300;
  static const int markStart = 20, markMs = 230;
  static const int titleStart = 45, titleMs = 180;
  static const int dividerStart = 75, dividerMs = 190;
  static const int rowStart = 95, rowMs = 190;
  static const int openStart = 125, openMs = 170;

  /// Collapsed joined row (#01): the row drops in, the mark pops a beat later.
  static const int collapsedRowStart = 25, collapsedRowMs = 220;
  static const int collapsedMarkStart = 35, collapsedMarkMs = 220;

  /// Reduce Motion: everything appears together.
  static const int reducedMs = 150;

  // ── #03 countdown hairline ─────────────────────────────────────────────────────────────────────
  /// Unmounted until this far into the 5 s window; then it drains over the last [hairlineDrain].
  static const Duration hairlineSpan = Duration(milliseconds: 2000);
  static const Duration endedHairlineSpan = Duration(milliseconds: 1500);
  static const Duration hairlineFadeIn = Duration(milliseconds: 180);
  static const Duration hairlineTail = Duration(milliseconds: 200);
  static const Duration hairlineHold = Duration(milliseconds: 190);
  static const Duration hairlineExit = Duration(milliseconds: 160);

  // ── #06 live dot and digit roll ────────────────────────────────────────────────────────────────
  static const Duration breathe = Duration(milliseconds: 2400);
  static const int rollOutMs = 110, rollInMs = 160, rollInDelayMs = 20;

  // ── #08 hover and press ────────────────────────────────────────────────────────────────────────
  static const Duration hover = Duration(milliseconds: 120);
  static const Duration pressDown = Duration(milliseconds: 75);
  static const Duration release = Duration(milliseconds: 140);

  // ── #09/#11/#13 inside the same card: ongoing/joined → ended ───────────────────────────────────
  static const int endMs = 340;
  static const int endDotMs = 100;
  static const int endOpenMs = 100;
  static const int endMarkMs = 240;
  static const int endTitleMs = 240;
  static const int endDurationMs = 260;
  static const int endSubtitleMs = 160;
  static const int endSettleMs = 325;

  /// Where the handset and "✓ Ended" come in: after an in-place morph (+90 ms / 150 ms), or on a
  /// pill that arrives already ended (+130 / 190 ms and +150 / 180 ms).
  static const int endedGlyphStart = 90, endedGlyphMs = 150;
  static const int endedFreshGlyphStart = 130, endedFreshGlyphMs = 190;
  static const int endedFreshLabelStart = 150, endedFreshLabelMs = 180;
  static const int endedCollapsedGlyphStart = 110, endedCollapsedGlyphMs = 170;

  /// The in-card Reduce Motion cross-fade into the ended look.
  static const int endReducedMs = 160;

  /// The spring's settling time as a duration (for [kCurveSettle]).
  static const Duration settle = Duration(milliseconds: 280);
}

/// 0..1 progress of a part that starts [startMs] into a clock of [totalMs] and lasts [durationMs].
double stageProgress(double clock, int totalMs, int startMs, int durationMs) =>
    ((clock * totalMs - startMs) / durationMs).clamp(0.0, 1.0);
