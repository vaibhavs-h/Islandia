import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/clock_alarm_activity.dart';
import 'package:islandia/providers/clock_awareness_activity.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';

void main() {
  Future<void> pumpPill(WidgetTester tester, Activity activity, {required bool expanded}) {
    final size = expanded ? const Size(360, 136) : const Size(253, 41);
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: Builder(
                builder: (context) => expanded
                    ? activity.expandedBuilder(context, LifecycleState.expanded)
                    : activity.collapsedBuilder(context, LifecycleState.collapsed),
              ),
            ),
          ),
        ),
      ),
    );
  }

  const ringingTimer = ClockAwarenessSnapshot(
    isAlarmRinging: true,
    timers: [ClockRunningTimer(id: 'a', remaining: Duration.zero, title: 'Pasta')],
    stopwatch: null,
  );

  group('timer ringing pill', () {
    testWidgets('collapsed reads "<name> • Timer Done 00:00"', (tester) async {
      await pumpPill(tester, buildTimerRingingActivity(ringingTimer), expanded: false);
      expect(find.text('Pasta • Timer Done'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded shows the finished header, big time, and Dismiss/Repeat that call back', (tester) async {
      var dismissed = 0;
      var repeated = 0;
      await pumpPill(
        tester,
        buildTimerRingingActivity(ringingTimer, onDismiss: () => dismissed++, onRepeat: () => repeated++),
        expanded: true,
      );
      expect(find.text('Pasta • Timer Finished'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text("Time's up"), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.tap(find.text('Repeat'));
      expect(dismissed, 1);
      expect(repeated, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unnamed timer is just "Timer"', (tester) async {
      const unnamed = ClockAwarenessSnapshot(
        isAlarmRinging: true,
        timers: [ClockRunningTimer(id: 'a', remaining: Duration.zero, title: '')],
        stopwatch: null,
      );
      await pumpPill(tester, buildTimerRingingActivity(unnamed), expanded: false);
      expect(find.text('Timer • Timer Done'), findsOneWidget);
    });

    testWidgets('a very long timer name ellipsizes instead of overflowing', (tester) async {
      const long = ClockAwarenessSnapshot(
        isAlarmRinging: true,
        timers: [ClockRunningTimer(id: 'a', remaining: Duration.zero, title: 'Bread proofing second rise before the oven')],
        stopwatch: null,
      );
      await pumpPill(tester, buildTimerRingingActivity(long), expanded: false);
      expect(tester.takeException(), isNull);
      await pumpPill(tester, buildTimerRingingActivity(long), expanded: true);
      expect(tester.takeException(), isNull);
    });
  });

  group('alarm ringing pill', () {
    const alarm = ClockAlarm(id: 'x', title: 'Wake up', hour: 7, minute: 30, enabled: true);

    testWidgets('collapsed reads "Alarm • Ringing 7:30 AM"', (tester) async {
      await pumpPill(tester, buildAlarmRingingActivity(alarm: alarm), expanded: false);
      expect(find.text('Alarm • Ringing'), findsOneWidget);
      expect(find.text('7:30 AM'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded shows the alarm name, time, status and Snooze/Stop that call back', (tester) async {
      var snoozed = 0;
      var stopped = 0;
      await pumpPill(
        tester,
        buildAlarmRingingActivity(alarm: alarm, onSnooze: () => snoozed++, onStop: () => stopped++),
        expanded: true,
      );
      expect(find.text('Alarm • Wake up'), findsOneWidget);
      expect(find.text('7:30 AM'), findsOneWidget);
      expect(find.text('Alarm ringing'), findsOneWidget);

      await tester.tap(find.text('Snooze'));
      await tester.tap(find.text('Stop'));
      expect(snoozed, 1);
      expect(stopped, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unnamed alarm ("Alarm") does not read "Alarm • Alarm"', (tester) async {
      const plain = ClockAlarm(id: 'x', title: 'Alarm', hour: 7, minute: 30, enabled: true);
      await pumpPill(tester, buildAlarmRingingActivity(alarm: plain), expanded: true);
      expect(find.text('Alarm'), findsOneWidget);
      expect(find.text('Alarm • Alarm'), findsNothing);
    });

    testWidgets('with no matching alarm it falls back to the given clock time', (tester) async {
      await pumpPill(tester, buildAlarmRingingActivity(now: DateTime(2026, 1, 1, 21, 5)), expanded: false);
      expect(find.text('9:05 PM'), findsOneWidget);
    });
  });
}
