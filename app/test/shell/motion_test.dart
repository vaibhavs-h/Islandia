import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/shell/motion.dart';
import 'package:islandia/shell/motion_widgets.dart';

void main() {
  group('expansionFades', () {
    test('at rest: collapsed fully showing, expanded gone', () {
      final f = IslandMotion.expansionFades(0.0, AnimationStatus.dismissed);
      expect(f.collapsedOpacity, 1.0);
      expect(f.expandedOpacity, 0.0);
    });

    test('fully expanded: only the expanded layer, no leftover glide', () {
      final f = IslandMotion.expansionFades(1.0, AnimationStatus.completed);
      expect(f.collapsedOpacity, 0.0);
      expect(f.expandedOpacity, 1.0);
      expect(f.expandedDy, 0.0);
    });

    test('expanding: the collapsed row clears first, then the expanded layer fades in below it', () {
      const total = 340;
      // 110ms in: the collapsed row is gone; the expanded layer has barely begun.
      final early = IslandMotion.expansionFades(110 / total, AnimationStatus.forward);
      expect(early.collapsedOpacity, closeTo(0.0, 0.001));
      expect(early.collapsedDy, closeTo(-4.0, 0.001));
      expect(early.expandedOpacity, lessThan(0.5));
      // 320ms: the expanded layer has fully arrived, glide finished.
      final late = IslandMotion.expansionFades(320 / total, AnimationStatus.forward);
      expect(late.expandedOpacity, closeTo(1.0, 0.001));
      expect(late.expandedDy, closeTo(0.0, 0.001));
      // The expanded layer never shows before its 70ms start.
      expect(IslandMotion.expansionFades(60 / total, AnimationStatus.forward).expandedOpacity, 0.0);
    });

    test('collapsing: the expanded layer clears in 100ms, then the collapsed row settles back', () {
      const total = 280; // 30ms lead-in + 250ms
      // t runs 1 → 0, so elapsed ms = (1 − t) × total.
      final cleared = IslandMotion.expansionFades(1 - 100 / total, AnimationStatus.reverse);
      expect(cleared.expandedOpacity, closeTo(0.0, 0.001));
      expect(cleared.collapsedOpacity, 0.0, reason: 'the collapsed row waits until 110ms');
      final back = IslandMotion.expansionFades(1 - 270 / total, AnimationStatus.reverse);
      expect(back.collapsedOpacity, closeTo(1.0, 0.001));
      expect(back.collapsedDy, closeTo(0.0, 0.001));
    });

    test('the two layers are never both mostly visible at once (no garbled overlap)', () {
      for (final status in [AnimationStatus.forward, AnimationStatus.reverse]) {
        for (var i = 1; i < 100; i++) {
          final f = IslandMotion.expansionFades(i / 100, status);
          expect(f.collapsedOpacity + f.expandedOpacity, lessThanOrEqualTo(1.05), reason: '$status @ ${i / 100}');
        }
      }
    });
  });

  group('timings', () {
    test('expand is quicker than the old 700ms; collapse is quicker still', () {
      expect(IslandMotion.expansionDuration, const Duration(milliseconds: 340));
      expect(IslandMotion.collapseDuration, const Duration(milliseconds: 250));
      expect(IslandMotion.collapseDuration, lessThan(IslandMotion.expansionDuration));
    });

    test('the native curve points match the Dart curves', () {
      expect(IslandMotion.expansionCurvePoints, [0.16, 1.0, 0.3, 1.0]);
      expect(IslandMotion.collapseCurvePoints, [0.32, 0.0, 0.2, 1.0]);
    });

    test('the shell itself never overshoots; only the pop curve does', () {
      for (final curve in [IslandMotion.expansionCurve, IslandMotion.collapseCurve]) {
        for (var i = 0; i <= 100; i++) {
          expect(curve.transform(i / 100), lessThanOrEqualTo(1.0));
        }
      }
      expect(IslandMotion.popCurve.transform(0.6), greaterThan(1.0));
    });
  });

  group('expansionStage', () {
    testWidgets('stages parts of an expanding card, and reads fully in otherwise', (tester) async {
      final controller = AnimationController(vsync: const TestVSync(), duration: IslandMotion.expansionDuration);
      addTearDown(controller.dispose);
      double stage() => IslandMotion.expansionStage(controller, startMs: 100, durationMs: 220);

      expect(stage(), 0.0, reason: 'dismissed: not yet in');
      controller.forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(stage(), 0.0, reason: 'before its start');
      await tester.pump(const Duration(milliseconds: 150));
      expect(stage(), inExclusiveRange(0.0, 1.0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(stage(), 1.0, reason: 'completed');
      controller.reverse();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(stage(), 1.0, reason: 'collapsing fades the layer as one, parts stay in');
      controller.stop();
    });

    testWidgets('ExpansionStaged shows its child untouched without a shell above it', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: ExpansionStaged(startMs: 100, durationMs: 100, dy: -5, child: Text('hello')),
        ),
      );
      expect(find.text('hello'), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
    });
  });

  testWidgets('CheckPop pops in, draws its tick, then rests with nothing left running', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: CheckPop(size: 32, circleColor: Color(0xFF30D158), checkColor: Color(0xFFFFFFFF)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byType(CheckPop), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('PressFeedback', () {
    Future<void> pump(WidgetTester tester, VoidCallback onTap) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: PressFeedback(
            child: GestureDetector(
              onTap: onTap,
              child: const SizedBox(width: 80, height: 30, child: Text('Go')),
            ),
          ),
        ),
      ),
    );

    testWidgets('nudges to 96% while pressed, restores on release, and still delivers the tap', (tester) async {
      var taps = 0;
      await pump(tester, () => taps++);
      double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

      expect(scale(), 1.0);
      final gesture = await tester.startGesture(tester.getCenter(find.text('Go')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(scale(), 0.96);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), 1.0);
      expect(taps, 1);
    });

    testWidgets('washes lighter under the pointer and clears when it leaves', (tester) async {
      await pump(tester, () {});
      double alpha() {
        final box = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
        return (box.decoration! as BoxDecoration).color!.a;
      }

      expect(alpha(), 0.0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Go')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(alpha(), greaterThan(0.0));
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
      expect(alpha(), 0.0);
    });
  });
}
