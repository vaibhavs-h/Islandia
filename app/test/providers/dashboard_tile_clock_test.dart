import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/dashboard_tokens.dart';
import 'package:islandia/providers/dashboard_tile_clock.dart';

final _t0 = DateTime(2026, 1, 1);

TimerTask _timer({String title = 'Pasta', int seconds = 90, int? total = 300, bool paused = false}) => TimerTask(
  startedAt: _t0,
  paused: paused,
  timer: ClockRunningTimer(
    id: 't-$title-$seconds',
    remaining: Duration(seconds: seconds),
    title: title,
    duration: total == null ? null : Duration(seconds: total),
  ),
);

final _running = _timer();
final _pausedTimer = _timer(title: 'Tea', seconds: 120, paused: true);
final _unnamed = _timer(title: '', seconds: 600, total: 600);
final _imminent = _timer(title: 'Eggs', seconds: 20, total: 180);
final _longTitle = _timer(title: 'A' * 60);
final _stopwatch = StopwatchTask(
  startedAt: _t0,
  stopwatch: const ClockRunningStopwatch(
    id: 'sw',
    elapsed: Duration(minutes: 1, seconds: 23, milliseconds: 450),
    laps: [Duration(seconds: 20), Duration(seconds: 40)],
  ),
);

class _Recorder {
  final pauses = <TimerTask>[];
  final resumes = <TimerTask>[];
  final cancels = <TimerTask>[];
  int interactions = 0;

  late final DashboardActions actions = DashboardActions(
    onInteraction: () => interactions++,
    onTimerPause: pauses.add,
    onTimerResume: resumes.add,
    onTimerCancel: cancels.add,
  );
}

Future<void> _pumpWidget(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    MaterialApp(
      home: Material(
        color: Colors.black,
        child: Align(alignment: Alignment.topLeft, child: child),
      ),
    ),
  );
}

/// Tears the tree down so the tiles' tickers are cancelled before the test ends.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  final samples = <String, DashboardTask>{
    'running timer': _running,
    'paused timer': _pausedTimer,
    'unnamed timer': _unnamed,
    'imminent timer': _imminent,
    'long title timer': _longTitle,
    'stopwatch': _stopwatch,
  };

  group('clockTile layout', () {
    for (final entry in samples.entries) {
      for (final size in TileSize.values) {
        final widths = size == TileSize.secondary ? [336.0, 268.0] : [336.0];
        for (final width in widths) {
          testWidgets('${entry.key} ${size.name} at ${width.toInt()} has the right size and no overflow', (tester) async {
            await _pumpWidget(tester, clockTile(entry.value, size, width, DashboardActions.none));
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull);
            expect(tester.getSize(find.byKey(const ValueKey('clock-tile'))), Size(width, size.height));
            await _unmount(tester);
          });
        }
      }
    }
  });

  group('clockTile content', () {
    testWidgets('running timer shows title, time and Pause at every size', (tester) async {
      for (final size in TileSize.values) {
        await _pumpWidget(tester, clockTile(_running, size, 336, DashboardActions.none));
        expect(find.text('Pasta'), findsOneWidget);
        expect(find.text('00:01:30'), findsOneWidget);
        expect(find.bySemanticsLabel('Pause timer'), findsOneWidget);
        expect(find.bySemanticsLabel('Cancel timer'), findsOneWidget);
      }
      await _pumpWidget(tester, clockTile(_running, TileSize.full, 336, DashboardActions.none));
      expect(find.text('Pause'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('unnamed timer is called Timer', (tester) async {
      await _pumpWidget(tester, clockTile(_unnamed, TileSize.full, 336, DashboardActions.none));
      expect(find.text('Timer'), findsOneWidget);
      expect(find.text('00:10:00'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a paused timer shows Resume and no Pause', (tester) async {
      await _pumpWidget(tester, clockTile(_pausedTimer, TileSize.full, 336, DashboardActions.none));
      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      expect(find.bySemanticsLabel('Resume timer'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause timer'), findsNothing);
      expect(find.text('00:02:00'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('stopwatch shows time, lap number and both buttons', (tester) async {
      await _pumpWidget(tester, clockTile(_stopwatch, TileSize.full, 336, DashboardActions.none));
      expect(find.text('01:23.45'), findsOneWidget);
      expect(find.text('Stopwatch'), findsOneWidget);
      expect(find.text('Lap 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Lap'), findsOneWidget);
      expect(find.bySemanticsLabel('Stop stopwatch'), findsOneWidget);
      for (final size in [TileSize.primary, TileSize.secondary]) {
        await _pumpWidget(tester, clockTile(_stopwatch, size, size == TileSize.secondary ? 268 : 336, DashboardActions.none));
        expect(find.text('01:23.45'), findsOneWidget);
        expect(find.text('Lap 3'), findsOneWidget);
        expect(find.bySemanticsLabel('Lap'), findsOneWidget);
        expect(find.bySemanticsLabel('Stop stopwatch'), findsOneWidget);
      }
      await _unmount(tester);
    });

    testWidgets('a paused timer shows the Paused note at every size', (tester) async {
      for (final size in TileSize.values) {
        await _pumpWidget(tester, clockTile(_pausedTimer, size, size == TileSize.secondary ? 268 : 336, DashboardActions.none));
        expect(find.text('Paused'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await _pumpWidget(tester, clockTile(_running, TileSize.full, 336, DashboardActions.none));
      expect(find.text('Paused'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('the stopwatch offers Lap and Stop only (the Clock bridge has no reset)', (tester) async {
      await _pumpWidget(tester, clockTile(_stopwatch, TileSize.full, 336, DashboardActions.none));
      expect(find.text('Lap'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('a running timer ticks without leaving timers behind', (tester) async {
      await _pumpWidget(tester, clockTile(_running, TileSize.full, 336, DashboardActions.none));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('clockTile imminent rim', () {
    DashSurface surfaceOf(WidgetTester tester) => tester.widget<DashSurface>(find.byType(DashSurface));

    for (final size in [TileSize.full, TileSize.primary]) {
      testWidgets('a timer with 60 s or less left gets the amber rim at ${size.name}', (tester) async {
        await _pumpWidget(tester, clockTile(_imminent, size, 336, DashboardActions.none));
        expect(surfaceOf(tester).ambient, DashColors.warning);
        expect(surfaceOf(tester).borderColor, DashColors.warning.withValues(alpha: 0.3));
        await _unmount(tester);
      });

      testWidgets('a timer with more than 60 s left keeps the neutral rim at ${size.name}', (tester) async {
        await _pumpWidget(tester, clockTile(_running, size, 336, DashboardActions.none));
        expect(surfaceOf(tester).ambient, isNull);
        expect(surfaceOf(tester).borderColor, isNull);
        await _unmount(tester);
      });
    }

    testWidgets('the slim row and the stopwatch never get the rim', (tester) async {
      await _pumpWidget(tester, clockTile(_imminent, TileSize.secondary, 336, DashboardActions.none));
      expect(surfaceOf(tester).borderColor, isNull);
      await _pumpWidget(tester, clockTile(_stopwatch, TileSize.full, 336, DashboardActions.none));
      expect(surfaceOf(tester).borderColor, isNull);
      await _unmount(tester);
    });
  });

  group('clockTile buttons', () {
    for (final size in TileSize.values) {
      testWidgets('${size.name} timer buttons call the shell callbacks', (tester) async {
        final semantics = tester.ensureSemantics();
        final rec = _Recorder();
        await _pumpWidget(tester, clockTile(_running, size, 336, rec.actions));

        await tester.tap(find.bySemanticsLabel('Pause timer'));
        await tester.pump();
        expect(rec.pauses, [_running]);
        expect(rec.interactions, 1);

        await tester.tap(find.bySemanticsLabel('Cancel timer'));
        await tester.pump();
        expect(rec.cancels, [_running]);
        expect(rec.interactions, 2);

        expect(rec.resumes, isEmpty);
        await _unmount(tester);
        semantics.dispose();
      });

      testWidgets('${size.name} paused timer Resume calls onTimerResume', (tester) async {
        final semantics = tester.ensureSemantics();
        final rec = _Recorder();
        await _pumpWidget(tester, clockTile(_pausedTimer, size, 336, rec.actions));

        await tester.tap(find.bySemanticsLabel('Resume timer'));
        await tester.pump();
        expect(rec.resumes, [_pausedTimer]);
        expect(rec.pauses, isEmpty);
        expect(rec.interactions, 1);
        await _unmount(tester);
        semantics.dispose();
      });

      testWidgets('${size.name} stopwatch buttons hit the control channel and report interaction', (tester) async {
        final semantics = tester.ensureSemantics();
        const channel = MethodChannel('islandia/clock-awareness/control');
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return true;
        });
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

        final rec = _Recorder();
        await _pumpWidget(tester, clockTile(_stopwatch, size, size == TileSize.secondary ? 268 : 336, rec.actions));

        await tester.tap(find.bySemanticsLabel('Lap'));
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Stop stopwatch'));
        await tester.pump();
        await tester.idle();

        expect(rec.interactions, 2);
        expect(calls, ['lap', 'stop']);
        expect(rec.pauses, isEmpty);
        await _unmount(tester);
        semantics.dispose();
      });
    }
  });

  group('clockCollapsedPrimary', () {
    for (final entry in samples.entries) {
      for (final width in [225.0, 174.0, 146.0]) {
        testWidgets('${entry.key} is ${width.toInt()} x 41 and does not overflow', (tester) async {
          await _pumpWidget(tester, clockCollapsedPrimary(entry.value, width));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          expect(tester.getSize(find.byKey(const ValueKey('clock-collapsed'))), Size(width, 41));
          await _unmount(tester);
        });
      }
    }

    testWidgets('timer shows its title and time; stopwatch shows centiseconds', (tester) async {
      await _pumpWidget(tester, clockCollapsedPrimary(_running, 225));
      expect(find.text('Pasta'), findsOneWidget);
      expect(find.text('00:01:30'), findsOneWidget);

      await _pumpWidget(tester, clockCollapsedPrimary(_stopwatch, 225));
      expect(find.text('Stopwatch'), findsOneWidget);
      expect(find.text('01:23.45'), findsOneWidget);

      await _pumpWidget(tester, clockCollapsedPrimary(_unnamed, 225));
      expect(find.text('Timer'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('clockChip', () {
    for (final entry in samples.entries) {
      testWidgets('${entry.key} chip is 26 x 25', (tester) async {
        await _pumpWidget(tester, clockChip(entry.value));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byKey(const ValueKey('clock-chip'))), const Size(26, 25));
        await _unmount(tester);
      });
    }
  });
}
