import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/battery_provider.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_activity.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/bluetooth_battery_provider.dart';
import 'package:islandia/providers/download_provider.dart';
import 'package:islandia/providers/now_playing_provider.dart';
import 'package:islandia/providers/weather_provider.dart';
import 'package:islandia/shell/motion_widgets.dart';

final _t0 = DateTime(2026, 1, 1, 12);

BatterySnapshot _battery(double p) =>
    BatterySnapshot(percentage: p, isCharging: false, isCharged: false, isOnACPower: false);

TimerTask _timer(String id, int seconds, {int minute = 0}) => TimerTask(
  startedAt: _t0.add(Duration(minutes: minute)),
  timer: ClockRunningTimer(
    id: id,
    remaining: Duration(seconds: seconds),
    title: id,
    duration: const Duration(minutes: 10),
  ),
);

DownloadDoneTask _done() => DownloadDoneTask(
  startedAt: _t0,
  key: 'k',
  name: 'Photos.zip',
  operation: TransferOperation.downloading,
  path: '/tmp/Photos.zip',
  sizeBytes: 1024 * 1024,
);

class WeatherSnapshotForTest {
  const WeatherSnapshotForTest();
  WeatherSnapshot build() => const WeatherSnapshot(
    temperatureCelsius: 13.4,
    apparentTemperatureCelsius: 11,
    humidityPercent: 45,
    weatherCode: 2,
    isSevere: false,
    isDay: true,
    uvIndex: 3,
    windSpeedKmh: 7,
    windDirectionDegrees: 315,
  );
}

void main() {
  Future<void> host(WidgetTester tester, Widget child, {double w = 360, double h = 136}) => tester.pumpWidget(
    MaterialApp(
      home: Material(
        color: Colors.black,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: w, height: h, child: child),
        ),
      ),
    ),
  );

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('RollingText', () {
    testWidgets('shows a number without animating, then rolls when it changes', (tester) async {
      const style = TextStyle(fontSize: 12);
      await host(tester, const RollingText(text: '84%', value: 84, style: style));
      expect(find.text('84%'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse, reason: 'nothing animates at rest');

      await host(tester, const RollingText(text: '83%', value: 83, style: style));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('84%'), findsOneWidget, reason: 'the old value is still leaving');
      expect(find.text('83%'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('84%'), findsNothing);
      expect(find.text('83%'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('an increase rolls the new value in from below, a decrease from above', (tester) async {
      const style = TextStyle(fontSize: 12);
      double dy(String text) {
        final t = tester.widgetList<Transform>(find.ancestor(of: find.text(text), matching: find.byType(Transform)));
        return t.first.transform.getTranslation().y;
      }

      await host(tester, const RollingText(text: '50%', value: 50, style: style));
      await host(tester, const RollingText(text: '51%', value: 51, style: style));
      await tester.pump(const Duration(milliseconds: 20));
      expect(dy('51%'), greaterThan(0), reason: 'increase: starts below its place');
      await tester.pump(const Duration(milliseconds: 400));

      await host(tester, const RollingText(text: '49%', value: 49, style: style));
      await tester.pump(const Duration(milliseconds: 20));
      expect(dy('49%'), lessThan(0), reason: 'decrease: starts above its place');
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('the dashboard battery and temperature use it, and stay correct after a change', (tester) async {
      await host(tester, DashboardCollapsed(data: DashboardData(battery: _battery(0.84))), w: 253, h: 41);
      expect(find.text('84%'), findsOneWidget);
      await host(tester, DashboardCollapsed(data: DashboardData(battery: _battery(0.83))), w: 253, h: 41);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('83%'), findsOneWidget);
      expect(find.text('84%'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('promotion rim', () {
    testWidgets('a timer that moves up to the primary slot pulses an amber rim, then it clears', (tester) async {
      final download = DownloadTask(
        startedAt: _t0.add(const Duration(minutes: 1)),
        transfer: const DownloadTransfer(
          id: 'd',
          name: 'a.zip',
          operation: TransferOperation.downloading,
          fraction: 0.5,
          isIndeterminate: false,
        ),
      );
      // A long timer ranks below the download, so it sits in the second slot.
      await host(tester, DashboardExpanded(data: DashboardData(tasks: [_timer('Pasta', 300), download])));
      await tester.pump(const Duration(milliseconds: 600));
      bool rimVisible() => find
          .byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).border is Border &&
                ((w.decoration as BoxDecoration).border! as Border).top.color.a > 0.05 &&
                ((w.decoration as BoxDecoration).border! as Border).top.color.r > 0.9 &&
                ((w.decoration as BoxDecoration).border! as Border).top.color.g > 0.55 &&
                ((w.decoration as BoxDecoration).border! as Border).top.color.g < 0.65,
          )
          .evaluate()
          .isNotEmpty;
      expect(rimVisible(), isFalse);

      // The timer drops to 30 s: now the most important, so it moves up.
      await host(tester, DashboardExpanded(data: DashboardData(tasks: [_timer('Pasta', 30), download])));
      await tester.pump(const Duration(milliseconds: 100));
      expect(rimVisible(), isTrue);
      await tester.pump(const Duration(milliseconds: 600));
      expect(rimVisible(), isFalse);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });
  });

  group('finished-download hold hooks', () {
    testWidgets('hovering the tile reports hover in and out; Show in Finder reports a dismiss', (tester) async {
      final hovers = <bool>[];
      final dismissed = <String>[];
      final actions = DashboardActions(
        onInteraction: () {},
        onTimerPause: (_) {},
        onTimerResume: (_) {},
        onTimerCancel: (_) {},
        onDownloadDoneHover: (task, hovering) => hovers.add(hovering),
        onDownloadDoneDismiss: (task) => dismissed.add(task.key),
      );
      await host(
        tester,
        DashboardExpanded(
          data: DashboardData(tasks: [_done()], actions: actions),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Photos.zip')));
      await tester.pump();
      expect(hovers, [true]);
      await mouse.moveTo(const Offset(500, 500));
      await tester.pump();
      expect(hovers, [true, false]);

      await tester.tap(find.bySemanticsLabel('Show in Finder'));
      await tester.pump();
      expect(dismissed, ['k']);
      await teardown(tester);
    });

    testWidgets('the default actions ignore both hooks without error', (tester) async {
      await host(tester, DashboardExpanded(data: DashboardData(tasks: [_done()])));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.bySemanticsLabel('Show in Finder'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });
  });

  group('layout polish', () {
    DashboardData withDevice({List<DashboardTask> tasks = const []}) => DashboardData(
      battery: _battery(0.84),
      wifi: const DashboardWiFi(name: 'Airtel', connected: true),
      bluetooth: const [BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 62)],
      tasks: tasks,
    );

    testWidgets('the stats strip over the task tiles spans the card instead of sitting on the left', (tester) async {
      await host(tester, DashboardExpanded(data: withDevice(tasks: [_timer('Pasta', 90)])));
      await tester.pump(const Duration(milliseconds: 600));
      // The card has 12 px padding, so its inner canvas is x = 12 … 348.
      final lastRight = tester.getTopRight(find.textContaining(RegExp(r'^\d\d:\d\d$'))).dx;
      expect(lastRight, greaterThan(330), reason: 'the last item (the time) reaches the right edge');
      expect(tester.getTopLeft(find.text('Airtel')).dx, lessThan(60), reason: 'the first item starts at the left');
      // Evenly spread: there is room between each item, not all bunched up.
      expect(tester.getTopLeft(find.text('84%')).dx - tester.getTopRight(find.text('Airtel')).dx, greaterThan(10));
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });

    testWidgets('the collapsed Wi-Fi, Bluetooth and battery sit at one size beside the clock', (tester) async {
      dashboardClockNow = () => DateTime(2026, 12, 10, 9, 5);
      addTearDown(() => dashboardClockNow = DateTime.now);
      await host(
        tester,
        DashboardCollapsed(
          data: DashboardData(
            battery: _battery(0.84),
            wifi: const DashboardWiFi(name: 'Airtel', connected: true),
            bluetooth: const [BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 62)],
            weather: const WeatherSnapshotForTest().build(),
          ),
        ),
        w: 253,
        h: 41,
      );
      double size(String text) => tester.widget<Text>(find.text(text)).style!.fontSize!;
      expect(size('09:05'), 14);
      expect(size('62%'), 13, reason: 'Bluetooth label size');
      expect(size('84%'), 13, reason: 'battery label size');
      // Measured on screen (after any scaling), not just in layout: the group
      // must not have been shrunk to fit beside the clock.
      final glyph = tester.getRect(find.byType(BatteryGlyph)).size;
      // The test font (Ahem) is far wider than the real one, so allow a small
      // squeeze; the real SF time is about half as wide.
      expect(glyph.width, closeTo(27, 3));
      expect(glyph.height, closeTo(13, 1.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with the Now Playing chip beside them the Bluetooth percentage drops to its glyph', (tester) async {
      final music = NowPlayingTask(
        startedAt: _t0,
        snapshot: const NowPlayingSnapshot(bundleIdentifier: 'x', title: 'Song', isPlaying: true),
      );
      await host(tester, DashboardCollapsed(data: withDevice(tasks: [music])), w: 253, h: 41);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('62%'), findsNothing);
      expect(find.byIcon(Icons.bluetooth), findsOneWidget);
      expect(find.text('84%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardown(tester);
    });
  });
}
