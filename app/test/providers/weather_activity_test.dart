import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/weather_activity.dart';
import 'package:islandia/providers/weather_provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// A fully-populated, plausible snapshot with sensible defaults for every
/// field — tests override only the ones they actually care about, rather
/// than repeating all 10 named params in every single test. placeName
/// defaults to null (unresolved), matching the real first-reading-after-
/// launch case, not an arbitrary placeholder city.
WeatherSnapshot _snapshot({
  double temperatureCelsius = 22,
  double apparentTemperatureCelsius = 22,
  double humidityPercent = 50,
  int weatherCode = 0,
  bool isSevere = false,
  bool isDay = true,
  double uvIndex = 3,
  double windSpeedKmh = 10,
  double windDirectionDegrees = 0,
  String? placeName,
}) {
  return WeatherSnapshot(
    temperatureCelsius: temperatureCelsius,
    apparentTemperatureCelsius: apparentTemperatureCelsius,
    humidityPercent: humidityPercent,
    weatherCode: weatherCode,
    isSevere: isSevere,
    isDay: isDay,
    uvIndex: uvIndex,
    windSpeedKmh: windSpeedKmh,
    windDirectionDegrees: windDirectionDegrees,
    placeName: placeName,
  );
}

void main() {
  Future<void> pumpCollapsed(WidgetTester tester, Activity activity) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(child: Builder(builder: (context) => activity.collapsedBuilder(context, LifecycleState.collapsed))),
      ),
    );
  }

  Future<void> pumpExpanded(WidgetTester tester, Activity activity) {
    return tester.pumpWidget(
      MaterialApp(
        home: Material(child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded))),
      ),
    );
  }

  // The wording and glyphs the dashboard's weather card is built from.
  group('condition helpers', () {
    test('a clear or mainly clear sky is a sun by day and a moon by night', () {
      for (final code in [0, 1]) {
        expect(weatherIconFor(code, isDay: true), LucideIcons.sun);
        expect(weatherIconFor(code, isDay: false), LucideIcons.moon);
      }
    });

    test('other conditions look the same by day and by night', () {
      expect(weatherIconFor(61, isDay: true), LucideIcons.cloudRain);
      expect(weatherIconFor(61, isDay: false), LucideIcons.cloudRain);
      expect(weatherIconFor(95, isDay: true), LucideIcons.cloudLightning);
    });

    test('codes map to their names', () {
      expect(weatherConditionFor(0), 'Clear');
      expect(weatherConditionFor(61), 'Rain');
      expect(weatherConditionFor(95), 'Thunderstorm');
    });

    test('compass direction rounds to the nearest 16-point heading', () {
      expect(weatherCompassDirection(0), 'N');
      expect(weatherCompassDirection(117), 'ESE');
      expect(weatherCompassDirection(359), 'N');
    });
  });

  group('severe weather alert', () {
    testWidgets('is P2 important, transient, and auto-dismisses after 3s', (tester) async {
      final activity = buildSevereWeatherAlertActivity(_snapshot(weatherCode: 65, isSevere: true));

      expect(activity.priority, ActivityPriority.alert);
      expect(activity.isTransient, isTrue);
      expect(activity.autoDismissAfter, const Duration(seconds: 3));
    });

    testWidgets('each call gets a distinct id, like the Wi-Fi/Bluetooth notifications', (tester) async {
      final snapshot = _snapshot(weatherCode: 65, isSevere: true);
      final first = buildSevereWeatherAlertActivity(snapshot);
      final second = buildSevereWeatherAlertActivity(snapshot);

      expect(first.id, isNot(second.id));
    });

    testWidgets('collapsed view reads as a warning, left-aligned', (tester) async {
      final activity = buildSevereWeatherAlertActivity(_snapshot(weatherCode: 65, isSevere: true));
      await pumpCollapsed(tester, activity);

      expect(find.text('Rain warning'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('expanded view centers the warning text', (tester) async {
      final activity = buildSevereWeatherAlertActivity(_snapshot(weatherCode: 75, isSevere: true));
      await pumpExpanded(tester, activity);

      expect(find.text('Snow warning'), findsOneWidget);
      expect(find.byType(Center), findsWidgets);
    });
  });
}
