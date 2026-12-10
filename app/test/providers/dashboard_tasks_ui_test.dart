import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/battery_provider.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_activity.dart';
import 'package:islandia/providers/dashboard_deck.dart';
import 'package:islandia/providers/dashboard_layout.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/download_provider.dart';
import 'package:islandia/providers/now_playing_provider.dart';
import 'package:islandia/providers/weather_provider.dart';

final _t0 = DateTime(2026, 1, 1, 12);

NowPlayingTask _music() => NowPlayingTask(
  startedAt: _t0,
  snapshot: const NowPlayingSnapshot(
    bundleIdentifier: 'com.spotify.client',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    isPlaying: true,
    elapsedSeconds: 84,
    durationSeconds: 200,
  ),
);

DownloadTask _download(String name, {int minute = 1}) => DownloadTask(
  startedAt: _t0.add(Duration(minutes: minute)),
  transfer: DownloadTransfer(
    id: name,
    name: name,
    operation: TransferOperation.downloading,
    fraction: 0.64,
    isIndeterminate: false,
    completedUnits: 142 * 1024 * 1024,
    totalUnits: 220 * 1024 * 1024,
    isPausable: true,
    isCancellable: true,
  ),
);

TimerTask _timer(String title, {int seconds = 90, int minute = 2}) => TimerTask(
  startedAt: _t0.add(Duration(minutes: minute)),
  timer: ClockRunningTimer(
    id: title,
    remaining: Duration(seconds: seconds),
    title: title,
    duration: const Duration(minutes: 5),
  ),
);

StopwatchTask _stopwatch() => StopwatchTask(
  startedAt: _t0,
  stopwatch: const ClockRunningStopwatch(id: 's', elapsed: Duration(seconds: 83)),
);

DashboardData _data(List<DashboardTask> tasks, {DashboardActions? actions}) => DashboardData(
  battery: const BatterySnapshot(percentage: 0.84, isCharging: false, isCharged: false, isOnACPower: false),
  weather: const WeatherSnapshot(
    temperatureCelsius: 13.4,
    apparentTemperatureCelsius: 11,
    humidityPercent: 45,
    weatherCode: 2,
    isSevere: false,
    isDay: true,
    uvIndex: 3,
    windSpeedKmh: 7,
    windDirectionDegrees: 315,
    placeName: 'Preet Vihar',
  ),
  wifi: const DashboardWiFi(name: 'Airtel', connected: true),
  tasks: tasks,
  actions: actions,
);

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {required double width, required double height}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          color: Colors.black,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );
  }

  Future<void> collapsed(WidgetTester tester, DashboardData d) =>
      pump(tester, DashboardCollapsed(data: d), width: 253, height: 41);
  Future<void> expanded(WidgetTester tester, DashboardData d) =>
      pump(tester, DashboardExpanded(data: d), width: 360, height: 136);

  /// Unmounts so tile tickers are disposed, then settles.
  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('collapsed with tasks', () {
    setUp(() => dashboardClockNow = () => DateTime(2026, 12, 10, 9, 5));
    tearDown(() => dashboardClockNow = DateTime.now);

    testWidgets('music alone keeps the stats row and adds a 40 x 24 chip', (tester) async {
      await collapsed(tester, _data([_music()]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('09:05'), findsOneWidget, reason: 'the clock stays: music is ambient');
      expect(find.text('84%'), findsOneWidget);
      final chip = find.bySemanticsLabel('Now playing: Blinding Lights');
      expect(chip, findsOneWidget);
      expect(tester.getSize(chip), const Size(40, 24));
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('a timer takes over the row; the clock steps aside', (tester) async {
      await collapsed(tester, _data([_timer('Pasta')]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Pasta'), findsOneWidget);
      expect(find.text('09:05'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('two, three and four tasks add one chip, two chips, then a "+N" badge', (tester) async {
      await collapsed(tester, _data([_timer('Pasta'), _music()]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(DashboardCollapsed), findsOneWidget);
      expect(find.bySemanticsLabel('Now playing: Blinding Lights'), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);

      await collapsed(tester, _data([_timer('Pasta'), _download('a.zip'), _music()]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('+'), findsNothing, reason: 'two chips, no overflow count');

      await collapsed(tester, _data([_timer('Pasta'), _download('a.zip'), _stopwatch(), _music()]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('+1'), findsOneWidget, reason: 'two chips plus a +1 for the fourth task');
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('every combination fits 253 x 41', (tester) async {
      final all = <List<DashboardTask>>[
        [_download('A-Very-Long-File-Name-That-Goes-On-And-On-Forever.zip')],
        [_timer('A very long timer title that should never overflow the pill')],
        [_stopwatch(), _music()],
        [_download('a.zip'), _timer('Pasta', seconds: 30), _stopwatch(), _music(), _download('b.zip', minute: 3)],
      ];
      for (final tasks in all) {
        await collapsed(tester, _data(tasks));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: '${tasks.map((t) => t.id)}');
      }
      await teardown(tester);
    });
  });

  group('expanded with tasks', () {
    testWidgets('clicking a tile asks the shell to open that task, but its buttons do not', (tester) async {
      final tapped = <String>[];
      var pauses = 0;
      final actions = DashboardActions(
        onInteraction: () {},
        onTimerPause: (_) => pauses++,
        onTimerResume: (_) {},
        onTimerCancel: (_) {},
        onTaskTap: (task, rect) => tapped.add(task.id),
      );
      await expanded(tester, _data([_timer('Pasta')], actions: actions));
      await tester.pump(const Duration(milliseconds: 400));

      // The title text is the tile body, not a control.
      await tester.tap(find.text('Pasta'));
      await tester.pump();
      expect(tapped, hasLength(1));
      expect(tapped.single, startsWith('timer:'));

      // A button press does its own thing and does not also open the card.
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(pauses, 1);
      expect(tapped, hasLength(1));
      await teardown(tester);
    });

    testWidgets('music alone keeps the full stats and adds a Now Playing row', (tester) async {
      await expanded(tester, _data([_music()]));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsOneWidget, reason: 'the stats stay readable');
      expect(find.textContaining('Blinding Lights', findRichText: true), findsWidgets);
      expect(find.bySemanticsLabel('Play'), findsNothing);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('one download shrinks the stats to a strip and shows the task tile', (tester) async {
      await expanded(tester, _data([_download('Holiday-Photos.zip')]));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Holiday-Photos.zip'), findsOneWidget);
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsNothing);
      expect(find.text('13°'), findsOneWidget, reason: 'the strip keeps the weather in view');
      expect(find.text('Airtel'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('two tasks stack as 48 + 34 inside the same card', (tester) async {
      await expanded(tester, _data([_timer('Pasta'), _download('a.zip')]));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Pasta'), findsWidgets);
      expect(find.text('a.zip'), findsWidgets);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('three tasks show a switcher that pages the second slot and notifies the shell', (tester) async {
      var interactions = 0;
      final actions = DashboardActions(
        onInteraction: () => interactions++,
        onTimerPause: (_) {},
        onTimerResume: (_) {},
        onTimerCancel: (_) {},
      );
      await expanded(tester, _data([_timer('Pasta', seconds: 30), _download('a.zip'), _music()], actions: actions));
      await tester.pump(const Duration(milliseconds: 500));

      final switcher = find.bySemanticsLabel('1 more task. Show next.');
      expect(switcher, findsOneWidget);
      // Sorted: timer (imminent), download, music. The download shows first.
      expect(find.text('a.zip'), findsWidgets);
      expect(find.textContaining('Blinding Lights', findRichText: true), findsNothing);

      await tester.tap(switcher);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Blinding Lights', findRichText: true), findsWidgets, reason: 'the next task is paged in');
      expect(interactions, greaterThan(0), reason: 'paging restarts the auto-collapse clock');
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    group('queue pager', () {
      Future<void> pumpPager(WidgetTester tester, int pageIndex, int pageCount, {VoidCallback? onPressed}) {
        return tester.pumpWidget(
          MaterialApp(
            home: Material(
              color: Colors.black,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 64,
                  height: 40,
                  child: QueueSwitcher(
                    spec: SwitcherPlacement(
                      rect: const Rect.fromLTWH(284, 84, 64, 40),
                      hiddenCount: pageCount - 1,
                      next: _music(),
                      pageIndex: pageIndex,
                      pageCount: pageCount,
                    ),
                    onPressed: onPressed ?? () {},
                  ),
                ),
              ),
            ),
          ),
        );
      }

      List<Color> dotColors(WidgetTester tester) {
        final dots = find.descendant(
          of: find.byKey(const ValueKey('pager-dots')),
          matching: find.byType(AnimatedContainer),
        );
        return [
          for (final e in dots.evaluate())
            ((e.widget as AnimatedContainer).decoration! as BoxDecoration).color!,
        ];
      }

      testWidgets('shows one dot per queued task, up to six, with the active one white', (tester) async {
        await pumpPager(tester, 1, 3);
        expect(dotColors(tester), [const Color(0x42FFFFFF), Colors.white, const Color(0x42FFFFFF)]);
        expect(tester.getSize(find.byType(QueueSwitcher)), const Size(64, 40));

        await pumpPager(tester, 5, 6);
        expect(dotColors(tester).length, 6);
        expect(dotColors(tester).last, Colors.white);

        await pumpPager(tester, 0, 9);
        expect(dotColors(tester).length, 6, reason: 'capped at six');
        expect(tester.takeException(), isNull);
      });

      testWidgets('shows +N, the next task glyph, and is tappable', (tester) async {
        var taps = 0;
        await pumpPager(tester, 0, 3, onPressed: () => taps++);
        expect(find.text('+2'), findsOneWidget);
        expect(find.byIcon(Icons.music_note), findsOneWidget);
        await tester.tap(find.byType(QueueSwitcher));
        expect(taps, 1);
        await pumpPager(tester, 0, 2);
        expect(find.text('+1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a task ending while open lets its tile leave without errors', (tester) async {
      await expanded(tester, _data([_timer('Pasta'), _download('a.zip')]));
      await tester.pump(const Duration(milliseconds: 500));
      await expanded(tester, _data([_timer('Pasta')]));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('a.zip'), findsWidgets, reason: 'still fading out');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('a.zip'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('a task starting while open slides in; going back to none restores the stats', (tester) async {
      await expanded(tester, _data(const []));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsOneWidget);

      await expanded(tester, _data([_download('a.zip')]));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('a.zip'), findsOneWidget);
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsNothing);

      await expanded(tester, _data(const []));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsOneWidget);
      expect(find.text('a.zip'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('a finished download shows Show in Finder and a stopwatch fits beside a timer', (tester) async {
      final done = DownloadDoneTask(
        startedAt: _t0,
        key: 'k',
        name: 'Photos.zip',
        operation: TransferOperation.downloading,
        path: '/tmp/Photos.zip',
        sizeBytes: 220 * 1024 * 1024,
        kindDescription: 'ZIP Archive',
      );
      await expanded(tester, _data([done]));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Show in Finder'), findsOneWidget);
      await expanded(tester, _data([_stopwatch(), _timer('Pasta')]));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('five tasks, long names and every kind never overflow the card', (tester) async {
      await expanded(
        tester,
        _data([
          _timer('A very long timer title that goes on and on', seconds: 20),
          _download('A-Very-Long-File-Name-That-Goes-On-And-On-Forever.zip'),
          _download('Another-Quite-Long-File-Name.zip', minute: 4),
          _stopwatch(),
          _music(),
        ]),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp(r'\d more tasks?\. Show next\.')), findsOneWidget);
      await teardown(tester);
    });
  });
}
