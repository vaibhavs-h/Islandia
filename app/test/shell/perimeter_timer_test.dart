import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/shell/perimeter_timer.dart';

void main() {
  final start = DateTime(2026, 12, 14, 10);

  Future<void> pump(WidgetTester tester, {required DateTime? deadline, required Duration total, bool held = false, DateTime? now}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 136,
            child: PerimeterTimer(deadline: deadline, total: total, held: held, now: () => now ?? start),
          ),
        ),
      ),
    );
  }

  PerimeterTimerPainter painter(WidgetTester tester) => tester
      .widget<CustomPaint>(find.descendant(of: find.byType(PerimeterTimer), matching: find.byType(CustomPaint)))
      .painter! as PerimeterTimerPainter;

  testWidgets('the line is the share of the time still left', (tester) async {
    await pump(tester, deadline: start.add(const Duration(seconds: 15)), total: const Duration(seconds: 30));
    expect(painter(tester).fraction, closeTo(0.5, 0.001));
    await pump(tester, deadline: start.add(const Duration(seconds: 3)), total: const Duration(seconds: 30));
    expect(painter(tester).fraction, closeTo(0.1, 0.001));
    await pump(tester, deadline: start.add(const Duration(seconds: 3)), total: const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 250)); // it refills from the 10% it was at
    expect(painter(tester).fraction, closeTo(0.6, 0.001), reason: 'the same look at 5 seconds, just faster');
  });

  testWidgets('a new screenshot refills the line smoothly instead of jumping', (tester) async {
    await pump(tester, deadline: start.add(const Duration(seconds: 3)), total: const Duration(seconds: 30));
    expect(painter(tester).fraction, closeTo(0.1, 0.001));
    await pump(tester, deadline: start.add(const Duration(seconds: 30)), total: const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 60));
    expect(painter(tester).fraction, inExclusiveRange(0.1, 1.0), reason: 'part way up');
    expect(painter(tester).crest, greaterThan(0), reason: 'brighter while it tops up');
    await tester.pump(const Duration(milliseconds: 250));
    expect(painter(tester).fraction, closeTo(1.0, 0.001));
    expect(painter(tester).crest, 0);
  });

  testWidgets('with no deadline yet it is whole', (tester) async {
    await pump(tester, deadline: null, total: const Duration(seconds: 30));
    expect(painter(tester).fraction, 1);
  });

  testWidgets('the last two seconds are reported to the painter', (tester) async {
    await pump(tester, deadline: start.add(const Duration(milliseconds: 1500)), total: const Duration(seconds: 30));
    expect(painter(tester).secondsLeft, closeTo(1.5, 0.001));
  });

  testWidgets('held: it refills and brightens, then nothing keeps ticking', (tester) async {
    await pump(tester, deadline: start.add(const Duration(seconds: 6)), total: const Duration(seconds: 30));
    expect(painter(tester).held, 0);
    await pump(tester, deadline: start.add(const Duration(seconds: 6)), total: const Duration(seconds: 30), held: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter(tester).held, inExclusiveRange(0, 1), reason: 'refilling');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(painter(tester).held, 1);
    // Nothing is scheduled any more once it is fully held, so the test can settle.
    await tester.pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
  });

  test('the outline starts at 12 o\'clock and 6 o\'clock is exactly half way round', () {
    const rect = Rect.fromLTWH(1.5, 1.5, 357, 133);
    final metric = PerimeterTimerPainter.outline(rect, 22.5).computeMetrics().first;
    final top = metric.getTangentForOffset(0)!.position;
    expect(top.dx, closeTo(rect.center.dx, 0.01));
    expect(top.dy, closeTo(rect.top, 0.01));
    final bottom = metric.getTangentForOffset(metric.length / 2)!.position;
    expect(bottom.dx, closeTo(rect.center.dx, 0.5));
    expect(bottom.dy, closeTo(rect.bottom, 0.01));
  });
}
