import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/shell/hold_cue.dart';
import 'package:islandia/shell/spring_curve.dart';

Widget _host({required DateTime? deadline, bool held = false, bool compact = true}) => MaterialApp(
  home: SizedBox(
    width: 253,
    height: 41,
    child: Stack(children: [Positioned.fill(child: HoldCue(deadline: deadline, held: held, compact: compact))]),
  ),
);

Finder get _line => find.byWidgetPredicate((w) => w is Container && w.constraints?.maxHeight == 1.5);

void main() {
  testWidgets('shows nothing without a deadline, or while the deadline is far off', (tester) async {
    await tester.pumpWidget(_host(deadline: null));
    expect(_line, findsNothing);
    await tester.pumpWidget(_host(deadline: DateTime.now().add(const Duration(seconds: 30))));
    expect(_line, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('in its last two seconds it draws, shrinking towards the centre', (tester) async {
    await tester.pumpWidget(_host(deadline: DateTime.now().add(const Duration(milliseconds: 1500))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_line, findsOneWidget);
    final early = tester.getSize(find.byType(Transform).last).width;
    await tester.pump(const Duration(milliseconds: 900));
    final late = tester.getSize(find.byType(Transform).last).width;
    expect(late, lessThan(early + 0.01));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('held by the pointer it stays full, wider and still', (tester) async {
    await tester.pumpWidget(_host(deadline: DateTime.now().add(const Duration(milliseconds: 600)), held: true));
    await tester.pump(const Duration(milliseconds: 800));
    expect(_line, findsOneWidget);
    expect(tester.getSize(_line).width, 40, reason: '32 px line + 8 while held');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('SpringCurve starts at 0, ends at 1 and settles without wild overshoot', () {
    final c = SpringCurve.glide;
    expect(c.transform(0), 0);
    expect(c.transform(1), 1);
    for (var t = 0.0; t <= 1.0; t += 0.05) {
      expect(c.transform(t), inInclusiveRange(-0.001, 1.05));
    }
    expect(SpringCurve.arrive.transform(0.5), greaterThan(0.5));
  });
}
