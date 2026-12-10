import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/battery_provider.dart';
import 'package:islandia/providers/bluetooth_battery_provider.dart';
import 'package:islandia/providers/clock_awareness_provider.dart';
import 'package:islandia/providers/dashboard_activity.dart';
import 'package:islandia/providers/weather_provider.dart';

WeatherSnapshot _weather({double temp = 13.4, int code = 2, String? place = 'Preet Vihar'}) => WeatherSnapshot(
  temperatureCelsius: temp,
  apparentTemperatureCelsius: 11.2,
  humidityPercent: 45,
  weatherCode: code,
  isSevere: false,
  isDay: true,
  uvIndex: 3,
  windSpeedKmh: 7,
  windDirectionDegrees: 315,
  placeName: place,
);

BatterySnapshot _battery({double pct = 0.84, bool charging = false, bool onAC = false, bool charged = false}) =>
    BatterySnapshot(percentage: pct, isCharging: charging, isCharged: charged, isOnACPower: onAC);

const _wifiOn = DashboardWiFi(name: 'Airtel_geri_42', connected: true);
const _wifiOff = DashboardWiFi(name: '', connected: false);
const _headphones = BluetoothDeviceBattery(name: 'WH-CH520', batteryPercent: 85);
const _mouse = BluetoothDeviceBattery(name: 'MX Master 3', batteryPercent: 62);
const _alarm = ClockAlarm(id: 'a', title: 'Wake', hour: 7, minute: 30, enabled: true);

DashboardData _full() => DashboardData(
  battery: _battery(),
  weather: _weather(),
  wifi: _wifiOn,
  bluetooth: const [_mouse, _headphones],
  nextAlarm: _alarm,
);

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {required double width, required double height}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(
          color: Colors.black,
          child: Center(
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );
  }

  Future<void> collapsed(WidgetTester tester, DashboardData data) =>
      pump(tester, DashboardCollapsed(data: data), width: 253, height: 41);
  Future<void> expanded(WidgetTester tester, DashboardData data) =>
      pump(tester, DashboardExpanded(data: data), width: 360, height: 136);

  test('is a dashboard-tier activity with a fixed id so updates replace it in place', () {
    final a = buildDashboardActivity(_full());
    expect(a.id, 'dashboard');
    expect(a.priority, ActivityPriority.dashboard);
    expect(a.isTransient, isFalse);
  });

  group('collapsed', () {
    setUp(() => dashboardClockNow = () => DateTime(2026, 12, 10, 9, 5, 20));
    tearDown(() => dashboardClockNow = DateTime.now);

    testWidgets('the clock rolls over to the next minute and pads midnight', (tester) async {
      var now = DateTime(2026, 12, 10, 23, 59, 30);
      dashboardClockNow = () => now;
      await collapsed(tester, _full());
      expect(find.text('23:59'), findsOneWidget);
      now = DateTime(2026, 12, 11, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('00:00'), findsOneWidget);
    });

    testWidgets('shows the 24-hour time on the left and Wi-Fi, Bluetooth and battery on the right', (tester) async {
      await collapsed(tester, _full());
      expect(find.text('09:05'), findsOneWidget);
      expect(find.text('13°'), findsNothing, reason: 'the weather lives in the expanded view');
      expect(find.byIcon(Icons.wifi), findsOneWidget);
      expect(find.byIcon(Icons.bluetooth), findsOneWidget);
      expect(find.text('62%'), findsOneWidget, reason: 'the lowest-battery device is the one surfaced');
      expect(find.text('84%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('charging turns the battery green and adds a bolt', (tester) async {
      await collapsed(tester, _full().copyWith(battery: _battery(charging: true)));
      expect(find.byIcon(Icons.bolt), findsOneWidget);
      expect(tester.widget<Text>(find.text('84%')).style!.color, const Color(0xFF30D158));
    });

    testWidgets('low battery is orange at 20% or less and red at 15% or less', (tester) async {
      await collapsed(tester, _full().copyWith(battery: _battery(pct: 0.18)));
      expect(tester.widget<Text>(find.text('18%')).style!.color, const Color(0xFFFF9F0A));
      await collapsed(tester, _full().copyWith(battery: _battery(pct: 0.16)));
      expect(tester.widget<Text>(find.text('16%')).style!.color, const Color(0xFFFF9F0A), reason: '16% is still only low');
      await collapsed(tester, _full().copyWith(battery: _battery(pct: 0.15)));
      expect(tester.widget<Text>(find.text('15%')).style!.color, const Color(0xFFFF453A), reason: '15% is critical');
      await collapsed(tester, _full().copyWith(battery: _battery(pct: 0.08)));
      expect(tester.widget<Text>(find.text('8%')).style!.color, const Color(0xFFFF453A));
    });

    testWidgets('no Wi-Fi shows a red label and the Bluetooth percentage drops to its glyph', (tester) async {
      await collapsed(tester, _full().copyWith(wifi: _wifiOff));
      expect(find.text('No Wi-Fi'), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off), findsOneWidget);
      expect(find.byIcon(Icons.bluetooth), findsOneWidget);
      expect(find.text('62%'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no Bluetooth device means no Bluetooth slot at all', (tester) async {
      await collapsed(tester, DashboardData(battery: _battery(), weather: _weather(), wifi: _wifiOn));
      expect(find.byIcon(Icons.bluetooth), findsNothing);
    });

    testWidgets('missing pieces simply do not render (no battery, no weather, unknown Wi-Fi)', (tester) async {
      await collapsed(tester, const DashboardData(bluetooth: [_headphones]));
      expect(find.byIcon(Icons.wifi), findsNothing);
      expect(find.byIcon(Icons.wifi_off), findsNothing);
      expect(find.text('85%'), findsOneWidget);
      await collapsed(tester, const DashboardData());
      expect(tester.takeException(), isNull);
    });

    testWidgets('reads out a summary for VoiceOver', (tester) async {
      await collapsed(tester, _full());
      expect(
        find.bySemanticsLabel(
          RegExp(r'09:05.*Wi-Fi Airtel_geri_42.*Bluetooth MX Master 3 62 percent.*Battery 84 percent'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('fits 253 x 41 with the longest realistic strings', (tester) async {
      await collapsed(
        tester,
        DashboardData(
          battery: _battery(pct: 1.0, charging: true),
          weather: _weather(temp: -12.4, code: 95),
          wifi: _wifiOff,
          bluetooth: const [BluetoothDeviceBattery(name: 'A Very Long Device Name', batteryPercent: 100)],
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('expanded', () {
    testWidgets('shows weather, battery, next alarm, Wi-Fi and Bluetooth in one grid', (tester) async {
      await expanded(tester, _full());
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('13°'), findsOneWidget);
      expect(find.text('Cloudy'), findsOneWidget);
      expect(find.text('Feels 11° · Preet Vihar'), findsOneWidget);
      expect(find.text('45% · UV 3 · 7 km/h NW'), findsOneWidget);
      expect(find.text('84%'), findsOneWidget);
      expect(find.text('On battery'), findsOneWidget);
      expect(find.text('7:30 AM · Wake'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Airtel_geri_42'), findsOneWidget);
      expect(find.text('WH-CH520'), findsOneWidget);
      expect(find.text('MX Master 3'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cards add up to exactly the 348 x 124 inner canvas', (tester) async {
      await expanded(tester, _full());
      final column = tester.getRect(find.byType(Column).first);
      // Padding 6 on every side of a 360 x 136 pill.
      expect(column.left, closeTo(6 + tester.getTopLeft(find.byType(SizedBox).first).dx, 0.01));
      expect(column.width, closeTo(348, 0.01));
      expect(column.height, closeTo(124, 0.01));
    });

    testWidgets('charging shows in green and the bar fills to the level', (tester) async {
      await expanded(tester, _full().copyWith(battery: _battery(pct: 0.5, charging: true)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<Text>(find.text('Charging')).style!.color, const Color(0xFF30D158));
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(0.5, 0.01));
    });

    testWidgets('while charging a bolt rides the end of the battery bar as the level rises', (tester) async {
      await expanded(tester, _full().copyWith(battery: _battery(pct: 0.3, charging: true)));
      await tester.pump(const Duration(milliseconds: 400));
      final bolt = find.byKey(const ValueKey('charging-bolt'));
      expect(bolt, findsOneWidget);
      final low = tester.getCenter(bolt).dx;
      await expanded(tester, _full().copyWith(battery: _battery(pct: 0.8, charging: true)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.getCenter(bolt).dx, greaterThan(low + 20), reason: 'the bolt moves with the level');
      await expanded(tester, _full().copyWith(battery: _battery(pct: 0.8)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('charging-bolt')), findsNothing, reason: 'no bolt when not charging');
    });

    testWidgets('disconnected Wi-Fi reads Disconnected, with no network name', (tester) async {
      await expanded(tester, _full().copyWith(wifi: _wifiOff));
      expect(find.text('Disconnected'), findsOneWidget);
      expect(find.text('No network'), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off), findsOneWidget);
    });

    testWidgets('unknown Wi-Fi and missing weather, battery and alarm say so instead of vanishing', (tester) async {
      await expanded(tester, const DashboardData(bluetooth: []));
      expect(find.text('Weather unavailable'), findsOneWidget);
      expect(find.text('Not available'), findsOneWidget);
      expect(find.text('No Bluetooth devices'), findsOneWidget);
      expect(find.text('No alarm set'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('three Bluetooth devices show two rows, the second ending in "· +N"', (tester) async {
      await expanded(
        tester,
        _full().copyWith(
          bluetooth: const [
            BluetoothDeviceBattery(name: 'Mouse', batteryPercent: 20),
            BluetoothDeviceBattery(name: 'Keys', batteryPercent: 50),
            BluetoothDeviceBattery(name: 'Pods', batteryPercent: 80),
          ],
        ),
      );
      expect(find.text('Mouse'), findsOneWidget);
      expect(find.text('Keys'), findsOneWidget);
      expect(find.text('50% · +1'), findsOneWidget);
      expect(find.text('Pods'), findsNothing);
    });

    testWidgets('an alarm without a custom name shows just its time', (tester) async {
      await expanded(
        tester,
        _full().copyWith(
          nextAlarm: const ClockAlarm(id: 'x', title: 'Alarm', hour: 6, minute: 5, enabled: true),
        ),
      );
      expect(find.text('6:05 AM'), findsOneWidget);
    });

    testWidgets('does not overflow with extreme values', (tester) async {
      await expanded(
        tester,
        DashboardData(
          battery: _battery(pct: 1.0, charging: true),
          weather: _weather(temp: -12.4, code: 95, place: 'A Remarkably Long Place Name, Somewhere'),
          wifi: const DashboardWiFi(name: 'A Network With A Really Quite Long Name Indeed', connected: true),
          bluetooth: const [
            BluetoothDeviceBattery(name: 'An Extremely Long Bluetooth Device Name', batteryPercent: 100),
            BluetoothDeviceBattery(name: 'Another Extremely Long Device Name', batteryPercent: 100),
          ],
          nextAlarm: const ClockAlarm(
            id: 'x',
            title: 'A very long alarm title here',
            hour: 23,
            minute: 59,
            enabled: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group('nextAlarmFrom', () {
    final now = DateTime(2026, 12, 9, 10, 0);
    ClockAlarm alarm(String id, int h, int m, {bool enabled = true}) =>
        ClockAlarm(id: id, title: id, hour: h, minute: m, enabled: enabled);

    test('picks the soonest enabled alarm later today', () {
      expect(nextAlarmFrom([alarm('late', 22, 0), alarm('soon', 11, 30)], now)!.id, 'soon');
    });

    test('an alarm whose time already passed counts as tomorrow', () {
      expect(nextAlarmFrom([alarm('early', 6, 0), alarm('later', 9, 0)], now)!.id, 'early');
    });

    test('ignores disabled alarms and returns null when none are enabled', () {
      expect(nextAlarmFrom([alarm('off', 11, 0, enabled: false)], now), isNull);
      expect(nextAlarmFrom(const [], now), isNull);
    });

    test('an alarm exactly now is next tomorrow, not now', () {
      expect(nextAlarmFrom([alarm('now', 10, 0), alarm('other', 12, 0)], now)!.id, 'other');
    });
  });

  group('DashboardData', () {
    test('isEmpty only when nothing is known', () {
      expect(const DashboardData().isEmpty, isTrue);
      expect(DashboardData(battery: _battery()).isEmpty, isFalse);
      expect(const DashboardData(bluetooth: [_headphones]).isEmpty, isFalse);
    });

    test('copyWith keeps the rest and can clear the alarm', () {
      final d = _full().copyWith(clearNextAlarm: true);
      expect(d.nextAlarm, isNull);
      expect(d.weather, isNotNull);
      expect(d.copyWith(battery: _battery(pct: 0.1)).wifi, _wifiOn);
    });
  });
}
