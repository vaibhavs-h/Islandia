import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';
import 'weather_provider.dart';

/// Same sequencing rule as buildWiFiConnectionActivity — a fresh id per
/// alert so a second severe reading (e.g. thunderstorm following heavy
/// rain, both still "severe") reads as a new arrival rather than the
/// engine silently updating the first one in place.
int _severeWeatherNotificationSequence = 0;

/// A self-defined "severe" reading (see WeatherChannel.swift's
/// severeWeatherCodes — Open-Meteo itself has no real alerts endpoint) —
/// Alert tier, transient, same shape as buildWiFiConnectionActivity:
/// announces itself once and ages out after 5s via the engine's own
/// timeout handling.
Activity buildSevereWeatherAlertActivity(WeatherSnapshot snapshot) {
  _severeWeatherNotificationSequence++;
  return Activity(
    id: 'severe-weather-$_severeWeatherNotificationSequence',
    priority: ActivityPriority.alert,
    isTransient: true,
    autoDismissAfter: const Duration(seconds: 3),
    collapsedBuilder: (context, state) => _SevereWeatherAlertContent(snapshot: snapshot, expanded: false),
    expandedBuilder: (context, state) => _SevereWeatherAlertContent(snapshot: snapshot, expanded: true),
  );
}

/// Lucide's icon set (lucide.dev, via the `lucide_icons_flutter` package —
/// the plain `lucide_icons` package's IconData subclass fails to compile
/// against this Flutter SDK's now-sealed/final IconData; this package
/// constructs plain font-based IconData literals instead, which stays
/// compatible) — chosen specifically to match a reference weather-widget
/// design's own icon choices exactly (Sun/Moon/Cloud/CloudRain/Snowflake/
/// CloudLightning/CloudFog/Thermometer), not Material's built-in
/// weather-ish icons.
///
/// Only the clear-sky case (WMO 0-1, "clear"/"mainly clear") varies by
/// [isDay] — a sun by day, a moon by night, via Open-Meteo's own `is_day`
/// field (real sunrise/sunset for that location, not a client-side clock
/// guess). Every other condition (cloudy, rain, snow, etc.) keeps one icon
/// regardless of time of day, matching the reference — only its Sun/Moon
/// pair varies by isDay too.
/// The glyph and wording the weather cards use, shared with the dashboard.
IconData weatherIconFor(int weatherCode, {required bool isDay}) => _iconFor(weatherCode, isDay: isDay);
String weatherConditionFor(int weatherCode) => _conditionFor(weatherCode);
String weatherCompassDirection(double degrees) => _compassDirection(degrees);

IconData _iconFor(int weatherCode, {required bool isDay}) {
  if (weatherCode <= 1) return isDay ? LucideIcons.sun : LucideIcons.moon;
  if (weatherCode <= 3) return LucideIcons.cloud;
  if (weatherCode == 45 || weatherCode == 48) return LucideIcons.cloudFog;
  if (weatherCode >= 51 && weatherCode <= 67) return LucideIcons.cloudRain;
  if (weatherCode >= 71 && weatherCode <= 86) return LucideIcons.snowflake;
  if (weatherCode >= 95) return LucideIcons.cloudLightning;
  return LucideIcons.thermometer;
}

String _conditionFor(int weatherCode) {
  if (weatherCode == 0) return 'Clear';
  if (weatherCode <= 3) return 'Cloudy';
  if (weatherCode == 45 || weatherCode == 48) return 'Foggy';
  if (weatherCode >= 51 && weatherCode <= 57) return 'Drizzle';
  if (weatherCode >= 61 && weatherCode <= 67) return 'Rain';
  if (weatherCode >= 71 && weatherCode <= 86) return 'Snow';
  if (weatherCode >= 95) return 'Thunderstorm';
  return 'Cloudy';
}

/// The 16-point compass rose — far more glanceable in a small card than a
/// bare "117°", the same tradeoff every weather app makes for this figure.
String _compassDirection(double degrees) {
  const directions = [
    'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
    'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
  ];
  final index = ((degrees % 360) / 22.5).round() % 16;
  return directions[index];
}

class _SevereWeatherAlertContent extends StatelessWidget {
  const _SevereWeatherAlertContent({required this.snapshot, required this.expanded});

  final WeatherSnapshot snapshot;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final condition = _conditionFor(snapshot.weatherCode);
    final label = '$condition warning';
    final iconSize = expanded ? 20.0 : 18.0;
    final fontSize = expanded ? 17.0 : 15.0;
    // The stagger only applies to the expanded card; the collapsed pill is left exactly as it was.
    final icon = Icon(Icons.warning_amber_rounded, color: Colors.white, size: iconSize);
    final text = Text(
      label,
      style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: expanded ? FontWeight.w600 : FontWeight.normal),
      overflow: TextOverflow.ellipsis,
      textAlign: expanded ? TextAlign.center : TextAlign.start,
    );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        expanded ? StagedIcon(child: icon) : icon,
        SizedBox(width: expanded ? 10 : 9),
        Flexible(child: expanded ? StagedText(child: text) : text),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        label: '$label.',
        excludeSemantics: true,
        liveRegion: true,
        child: expanded ? Center(child: row) : row,
      ),
    );
  }
}
