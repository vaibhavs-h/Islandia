import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion.dart';
import '../shell/motion_widgets.dart';
import 'battery_activity.dart' show batteryStatusLine;
import 'battery_provider.dart';
import 'bluetooth_battery_provider.dart';
import 'clock_awareness_provider.dart';
import 'dashboard_deck.dart';
import 'dashboard_layout.dart';
import 'dashboard_tasks.dart';
import 'weather_activity.dart' show weatherCompassDirection, weatherConditionFor, weatherIconFor;
import 'weather_provider.dart';

/// The Wi-Fi state the dashboard shows: joined to [name], or not joined at all.
class DashboardWiFi {
  const DashboardWiFi({required this.name, required this.connected});

  final String name;
  final bool connected;
}

/// Everything the idle dashboard reads, all at once. Any part may be missing —
/// a Mac with no battery, weather that hasn't loaded yet, Wi-Fi state we can't
/// see (Location Services not granted), no Bluetooth accessories reporting
/// battery — and the cards simply say so rather than disappearing.
class DashboardData {
  const DashboardData({
    this.battery,
    this.weather,
    this.wifi,
    this.bluetooth = const [],
    this.nextAlarm,
    this.tasks = const [],
    this.actions,
  });

  final BatterySnapshot? battery;
  final WeatherSnapshot? weather;
  final DashboardWiFi? wifi;

  /// Lowest battery first (see [sortedByBatteryAscending]).
  final List<BluetoothDeviceBattery> bluetooth;
  final ClockAlarm? nextAlarm;

  /// Ongoing tasks (Now Playing, transfers, timers, a stopwatch), in any order.
  final List<DashboardTask> tasks;

  /// What the tiles can ask the shell to do; absent in isolation (tests).
  final DashboardActions? actions;

  bool get isEmpty =>
      battery == null && weather == null && wifi == null && bluetooth.isEmpty && nextAlarm == null && tasks.isEmpty;

  DashboardData copyWith({
    BatterySnapshot? battery,
    WeatherSnapshot? weather,
    DashboardWiFi? wifi,
    List<BluetoothDeviceBattery>? bluetooth,
    ClockAlarm? nextAlarm,
    bool clearNextAlarm = false,
    List<DashboardTask>? tasks,
    DashboardActions? actions,
  }) {
    return DashboardData(
      battery: battery ?? this.battery,
      weather: weather ?? this.weather,
      wifi: wifi ?? this.wifi,
      bluetooth: bluetooth ?? this.bluetooth,
      nextAlarm: clearNextAlarm ? null : (nextAlarm ?? this.nextAlarm),
      tasks: tasks ?? this.tasks,
      actions: actions ?? this.actions,
    );
  }
}

/// The soonest enabled alarm after [now] — today if its time hasn't passed,
/// otherwise tomorrow. Null when none is enabled.
ClockAlarm? nextAlarmFrom(List<ClockAlarm> alarms, DateTime now) {
  ClockAlarm? best;
  Duration? bestIn;
  for (final alarm in alarms) {
    if (!alarm.enabled) continue;
    var at = DateTime(now.year, now.month, now.day, alarm.hour, alarm.minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    final wait = at.difference(now);
    if (bestIn == null || wait < bestIn) {
      best = alarm;
      bestIn = wait;
    }
  }
  return best;
}

/// The unified resting pill (Weather, Battery, Wi-Fi, Bluetooth, next alarm).
/// One activity replaces the separate Battery / Weather / Bluetooth-battery
/// cards, so a provider pushing a fresh value updates it in place.
Activity buildDashboardActivity(DashboardData data) {
  return Activity(
    id: 'dashboard',
    priority: ActivityPriority.dashboard,
    collapsedBuilder: (context, state) => DashboardCollapsed(data: data),
    expandedBuilder: (context, state) => DashboardExpanded(data: data),
  );
}

// ── Palette (pure black pill; one accent per kind) ──────────────────────────
const Color _weatherBlue = Color(0xFF64D2FF);
const Color _bluetoothBlue = Color(0xFF0A84FF);
const Color _good = Color(0xFF30D158);
const Color _warn = Color(0xFFFF9F0A);
const Color _bad = Color(0xFFFF453A);
const Color _alarmYellow = Color(0xFFFFD60A);
const Color _secondaryText = Color(0xFFA1A1AA);
const Color _mutedText = Color(0xFF8E8E93);
const Color _cardFill = Color(0xFF141416);
const Color _chipFill = Color(0xFF1C1C1E);

Color _batteryColor(BatterySnapshot b) {
  if (b.isCharging) return _good;
  if (b.percentageRounded <= 10) return _bad;
  if (b.percentageRounded <= 20) return _warn;
  return Colors.white;
}

String _degrees(double celsius) => '${celsius.round()}°';

String _semanticsSummary(DashboardData data) {
  final parts = <String>[];
  final w = data.weather;
  if (w != null) parts.add('${w.temperatureCelsius.round()} degrees, ${weatherConditionFor(w.weatherCode)}');
  final wifi = data.wifi;
  if (wifi != null) parts.add(wifi.connected ? 'Wi-Fi ${wifi.name}' : 'No Wi-Fi');
  if (data.bluetooth.isNotEmpty) {
    final d = data.bluetooth.first;
    parts.add('Bluetooth ${d.name} ${d.batteryPercent} percent');
  }
  final b = data.battery;
  if (b != null) parts.add('Battery ${b.percentageRounded} percent, ${batteryStatusLine(b)}');
  return '${parts.join('. ')}.';
}

// ── Collapsed (253 × 41) ─────────────────────────────────────────────────────

/// The collapsed pill. With nothing ongoing it is one glanceable row (weather
/// on the left; Wi-Fi, Bluetooth and battery on the right, plus a small Now
/// Playing chip when music is on). With a download, timer or stopwatch running
/// that task takes the left and up to two chips (or a "+N") sit right of a
/// divider. Nothing rotates.
class DashboardCollapsed extends StatelessWidget {
  const DashboardCollapsed({super.key, required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final layout = layoutCollapsed(sortTasks(data.tasks));
    if (layout.isIdleRow) return _IdleRow(data: data, nowPlaying: layout.ambientNowPlaying);
    return _TaskRow(layout: layout);
  }
}

class _IdleRow extends StatelessWidget {
  const _IdleRow({required this.data, this.nowPlaying});

  final DashboardData data;
  final NowPlayingTask? nowPlaying;

  @override
  Widget build(BuildContext context) {
    final weather = data.weather;
    final wifi = data.wifi;
    final noWifi = wifi != null && !wifi.connected;
    final battery = data.battery;
    final device = data.bluetooth.isEmpty ? null : data.bluetooth.first;

    // Wi-Fi, Bluetooth and battery are drawn at the same size as the weather
    // (16 px icons, 13 px labels). When the Now Playing chip also needs room,
    // or "No Wi-Fi" takes some, the Bluetooth percentage drops to its glyph.
    final bluetoothGlyphOnly = noWifi || nowPlaying != null;
    final right = <Widget>[
      if (wifi != null)
        noWifi
            ? const _IconLabel(
                icon: Icons.wifi_off,
                iconColor: _bad,
                iconSize: 16,
                gap: 4,
                label: 'No Wi-Fi',
                labelStyle: TextStyle(color: _bad, fontSize: 13, fontWeight: FontWeight.w600),
              )
            : Icon(Icons.wifi, size: 17, color: Colors.white.withValues(alpha: 0.8)),
      if (device != null)
        bluetoothGlyphOnly
            ? const Icon(Icons.bluetooth, size: 16, color: _bluetoothBlue)
            : _IconLabel(
                icon: Icons.bluetooth,
                iconColor: _bluetoothBlue,
                iconSize: 16,
                gap: 3,
                label: '${device.batteryPercent}%',
                labelStyle: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
              ),
      if (battery != null) _CollapsedBattery(battery: battery),
    ];

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: nowPlaying == null ? 14 : 12),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: _semanticsSummary(data),
              excludeSemantics: true,
              child: Row(
                children: [
                  if (weather != null)
                    _IconLabel(
                      icon: weatherIconFor(weather.weatherCode, isDay: weather.isDay),
                      iconColor: _weatherBlue,
                      iconSize: 16,
                      gap: 4,
                      label: _degrees(weather.temperatureCelsius),
                      rollValue: weather.temperatureCelsius.round(),
                      labelStyle: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  // The right-hand cluster takes ALL the room left of the
                  // weather (a Spacer beside it would split that room in two
                  // and shrink the cluster to fit half), and only scales down
                  // as a last resort for very long localized text.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < right.length; i++) ...[if (i > 0) const SizedBox(width: 10), right[i]],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Music is ambient: a chip beside the stats, never a replacement.
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerRight,
            child: nowPlaying == null
                ? const SizedBox.shrink()
                : Row(
                    children: [
                      const SizedBox(width: 8),
                      Container(width: 1, height: 20, color: Colors.white.withValues(alpha: 0.1)),
                      const SizedBox(width: 8),
                      _Pop(key: const ValueKey('np-chip'), child: buildTaskChip(nowPlaying!, wideNowPlaying: true)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Primary task (left), divider, then chips and/or a "+N" count.
class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.layout});

  final CollapsedLayout layout;

  @override
  Widget build(BuildContext context) {
    final primary = layout.primary!;
    final hasRight = layout.chips.isNotEmpty || layout.moreCount > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Expanded(
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: layout.primaryWidth,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, -0.12), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                    child: KeyedSubtree(
                      key: ValueKey(primary.id),
                      child: buildCollapsedPrimary(primary, layout.primaryWidth),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (hasRight) ...[
            const SizedBox(width: 8),
            Container(width: 1, height: 20, color: Colors.white.withValues(alpha: 0.1)),
            const SizedBox(width: 8),
            for (var i = 0; i < layout.chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              _Pop(key: ValueKey('chip:${layout.chips[i].id}'), child: buildTaskChip(layout.chips[i])),
            ],
            if (layout.moreCount > 0) ...[
              if (layout.chips.isNotEmpty) const SizedBox(width: 4),
              _MoreBadge(count: layout.moreCount),
            ],
          ],
        ],
      ),
    );
  }
}

/// A chip scaling in (0.72 → 1, with a touch of overshoot) when it first appears.
class _Pop extends StatelessWidget {
  const _Pop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: IslandMotion.popCurve,
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.72 + 0.28 * v, child: child),
      ),
      child: child,
    );
  }
}

/// "+2": a fixed 28 × 24 badge so the count never jostles its neighbours. The
/// digit rolls (up and out, new one in from below) when it changes.
class _MoreBadge extends StatelessWidget {
  const _MoreBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$count more ${count == 1 ? 'task' : 'tasks'}.',
      excludeSemantics: true,
      child: Container(
        width: 28,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _chipFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.5), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: Text(
            '+$count',
            key: ValueKey(count),
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
            maxLines: 1,
          ),
        ),
      ),
    );
  }
}

class _IconLabel extends StatelessWidget {
  const _IconLabel({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.labelStyle,
    this.iconSize = 14,
    this.gap = 3,
    this.rollValue,
    this.shrink = false,
  });

  /// Let the label ellipsize instead of forcing the row wider.
  final bool shrink;

  /// When set, [label] rolls (see RollingText) as this number changes.
  final num? rollValue;

  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final double gap;
  final String label;
  final TextStyle labelStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: iconSize, color: iconColor),
        SizedBox(width: gap),
        if (shrink)
          Flexible(
            child: Text(label, style: labelStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
          )
        else if (rollValue == null)
          Text(label, style: labelStyle, maxLines: 1)
        else
          RollingText(text: label, style: labelStyle, value: rollValue),
      ],
    );
  }
}

class _CollapsedBattery extends StatelessWidget {
  const _CollapsedBattery({required this.battery});

  final BatterySnapshot battery;

  @override
  Widget build(BuildContext context) {
    final color = _batteryColor(battery);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BatteryGlyph(fraction: battery.percentage, color: color, charging: battery.isCharging, width: 27, height: 13),
        const SizedBox(width: 5),
        RollingText(
          text: '${battery.percentageRounded}%',
          value: battery.percentageRounded,
          style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// A 22 × 11 battery: outline, nub, a fill proportional to [fraction], and a
/// small bolt when [charging].
class BatteryGlyph extends StatelessWidget {
  const BatteryGlyph({
    super.key,
    required this.fraction,
    required this.color,
    required this.charging,
    this.width = 22,
    this.height = 11,
  });

  final double fraction;
  final Color color;
  final bool charging;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BatteryPainter(fraction: fraction.clamp(0.0, 1.0), color: color),
            ),
          ),
          if (charging)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(Icons.bolt, size: height * 0.8, color: Colors.white),
            ),
        ],
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  _BatteryPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.5, 0.5, size.width - 3.5, size.height - 1),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final nub = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width - 2, size.height / 2 - 2, 1.6, 4),
      const Radius.circular(1),
    );
    canvas.drawRRect(nub, Paint()..color = Colors.white.withValues(alpha: 0.45));
    final inner = body.deflate(1.5);
    final fillWidth = (inner.width * fraction).clamp(0.0, inner.width);
    if (fillWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(inner.left, inner.top, fillWidth, inner.height),
          const Radius.circular(1.5),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BatteryPainter old) => old.fraction != fraction || old.color != color;
}

// ── Expanded (360 × 136) ─────────────────────────────────────────────────────

/// The expanded 360 × 136 card, a 336 × 112 canvas inside 12 px of padding.
/// - Nothing ongoing: weather and battery+alarm on top (66 px), Wi-Fi and
///   Bluetooth below (40 px), 6 px gaps; the rows arrive 70 ms and 115 ms into
///   the expand.
/// - Music only: the same stats compress to 72 px above a slim Now Playing row.
/// - A download, timer or stopwatch: a read-only 20 px stats strip over the
///   task tiles ([TileDeck]); three or more tasks put a pager beside the
///   second slot.
/// The card never changes size; the parts cross-fade and the tiles glide.
class DashboardExpanded extends StatefulWidget {
  const DashboardExpanded({super.key, required this.data});

  final DashboardData data;

  @override
  State<DashboardExpanded> createState() => _DashboardExpandedState();
}

class _DashboardExpandedState extends State<DashboardExpanded> {
  int _page = 0;

  void _turn(int delta) {
    setState(() => _page += delta);
    widget.data.actions?.onInteraction();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final layout = layoutExpanded(sortTasks(data.tasks), page: _page);
    final queue = layout.switcher?.pageCount ?? 0;
    // Keep the page inside the queue so a task ending never leaves it stranded.
    if (queue > 0 && _page < 0) _page = queue - 1;
    return Semantics(
      label: _semanticsSummary(data),
      excludeSemantics: layout.mode == DashboardMode.idle,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: dashboardCanvasWidth,
          height: dashboardCanvasHeight,
          child: Stack(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                layoutBuilder: (current, previous) =>
                    Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
                child: KeyedSubtree(key: ValueKey(layout.mode), child: _backdrop(layout.mode, data)),
              ),
              Positioned.fill(
                child: TileDeck(
                  layout: layout,
                  actions: data.actions ?? DashboardActions.none,
                  onNextPage: () => _turn(1),
                  onPreviousPage: () => _turn(-1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _backdrop(DashboardMode mode, DashboardData data) {
    switch (mode) {
      case DashboardMode.idle:
        return Column(
          children: [
            ExpansionStaged(
              startMs: IslandMotion.expandedInStartMs,
              durationMs: 230,
              dy: -5,
              child: Row(
                children: [
                  _WeatherCard(weather: data.weather),
                  const SizedBox(width: 6),
                  _BatteryAlarmCard(battery: data.battery, alarm: data.nextAlarm),
                ],
              ),
            ),
            const SizedBox(height: 6),
            ExpansionStaged(
              startMs: 115,
              durationMs: 210,
              dy: -5,
              child: Row(
                children: [
                  _WiFiCard(wifi: data.wifi),
                  const SizedBox(width: 6),
                  _BluetoothCard(devices: data.bluetooth),
                ],
              ),
            ),
          ],
        );
      case DashboardMode.nowPlayingOnly:
        return _CompactGrid(data: data);
      case DashboardMode.tasks:
        return _HeaderStrip(data: data);
    }
  }
}

/// Music-only: every normal stat squeezed into 72 px (weather 168 wide, the
/// rest in two 34 px cards) so the Now Playing row can sit under them.
class _CompactGrid extends StatelessWidget {
  const _CompactGrid({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final w = data.weather;
    final b = data.battery;
    final a = data.nextAlarm;
    final wifi = data.wifi;
    final device = data.bluetooth.isEmpty ? null : data.bluetooth.first;
    final extraDevices = data.bluetooth.length > 1 ? data.bluetooth.length - 1 : 0;
    return SizedBox(
      height: 72,
      child: Row(
        children: [
          _Card(
            width: 168,
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: w == null
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Weather unavailable', style: TextStyle(color: _mutedText, fontSize: 11)),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 16,
                        child: Row(
                          children: [
                            Icon(weatherIconFor(w.weatherCode, isDay: w.isDay), size: 15, color: _weatherBlue),
                            const SizedBox(width: 4),
                            RollingText(
                              text: _degrees(w.temperatureCelsius),
                              value: w.temperatureCelsius.round(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                weatherConditionFor(w.weatherCode),
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _line(
                        'Feels ${_degrees(w.apparentTemperatureCelsius)}${w.placeName != null ? ' · ${w.placeName}' : ''}',
                        const TextStyle(color: _secondaryText, fontSize: 11),
                      ),
                      _line(
                        'Humidity ${w.humidityPercent.round()}% · UV ${w.uvIndex.round()}',
                        const TextStyle(color: _mutedText, fontSize: 11),
                      ),
                      _line(
                        'Wind ${w.windSpeedKmh.round()} km/h ${weatherCompassDirection(w.windDirectionDegrees)}',
                        const TextStyle(color: _mutedText, fontSize: 11),
                      ),
                    ],
                  ),
          ),
          const SizedBox(width: 6),
          Column(
            children: [
              _Card(
                width: 162,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _line(
                      b == null ? 'No battery' : '${b.percentageRounded}% · ${batteryStatusLine(b)}',
                      TextStyle(
                        color: b != null && b.isCharging ? _good : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      height: 12,
                    ),
                    _line(
                      a == null
                          ? 'No alarm set'
                          : (a.title.isEmpty || a.title == 'Alarm'
                                ? a.formattedTime()
                                : '${a.formattedTime()} · ${a.title}'),
                      TextStyle(color: a == null ? _mutedText : _alarmYellow, fontSize: 11),
                      height: 12,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              _Card(
                width: 162,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _line(
                      wifi == null ? 'Wi-Fi not available' : (wifi.connected ? wifi.name : 'No Wi-Fi'),
                      TextStyle(
                        color: wifi == null ? _mutedText : (wifi.connected ? Colors.white : _bad),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      height: 12,
                    ),
                    _line(
                      device == null
                          ? 'No Bluetooth devices'
                          : '${device.name} ${device.batteryPercent}%${extraDevices > 0 ? ' · +$extraDevices' : ''}',
                      const TextStyle(color: _secondaryText, fontSize: 11),
                      height: 12,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// With tasks on screen the stats shrink to one read-only 20 px line (weather,
/// Wi-Fi, Bluetooth, battery). The right 16 px stay clear for the privacy dots.
class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final w = data.weather;
    final wifi = data.wifi;
    final device = data.bluetooth.isEmpty ? null : data.bluetooth.first;
    final b = data.battery;
    final noWifi = wifi != null && !wifi.connected;
    final parts = <Widget>[
      if (w != null)
        _IconLabel(
          icon: weatherIconFor(w.weatherCode, isDay: w.isDay),
          iconColor: _weatherBlue,
          iconSize: 14,
          gap: 4,
          label: _degrees(w.temperatureCelsius),
          labelStyle: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      if (wifi != null)
        // The network name gives way (ellipsis) before anything else does.
        Flexible(
          child: _IconLabel(
            icon: noWifi ? Icons.wifi_off : Icons.wifi,
            iconColor: noWifi ? _bad : _secondaryText,
            iconSize: 14,
            gap: 4,
            label: noWifi ? 'No Wi-Fi' : wifi.name,
            labelStyle: TextStyle(color: noWifi ? _bad : Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
            shrink: true,
          ),
        ),
      if (device != null)
        noWifi
            ? const Icon(Icons.bluetooth, size: 14, color: _bluetoothBlue)
            : _IconLabel(
                icon: Icons.bluetooth,
                iconColor: _bluetoothBlue,
                iconSize: 14,
                gap: 3,
                label: '${device.batteryPercent}%',
                labelStyle: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
              ),
      if (b != null)
        _IconLabel(
          icon: b.isCharging ? Icons.battery_charging_full : Icons.battery_full,
          iconColor: _batteryColor(b),
          iconSize: 14,
          gap: 3,
          label: '${b.percentageRounded}%',
          labelStyle: TextStyle(color: _batteryColor(b), fontSize: 12, fontWeight: FontWeight.w600),
        ),
    ];
    // Spread edge to edge so the strip fills the card's width instead of
    // sitting to the left. The privacy dots sit above the strip, in the
    // padding, so the right edge is free.
    return SizedBox(
      height: dashboardHeaderHeight,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: parts),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.width, required this.height, required this.padding, required this.child});

  final double width;
  final double height;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: _cardFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }
}

Widget _line(String text, TextStyle style, {double height = 12}) {
  return SizedBox(
    height: height,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(text, style: style.copyWith(height: 1.0), maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}

class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.weather});

  final WeatherSnapshot? weather;

  @override
  Widget build(BuildContext context) {
    final w = weather;
    if (w == null) {
      return const _Card(
        width: 194,
        height: 66,
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text('Weather unavailable', style: TextStyle(color: _mutedText, fontSize: 11)),
        ),
      );
    }
    final feels = 'Feels ${_degrees(w.apparentTemperatureCelsius)}${w.placeName != null ? ' · ${w.placeName}' : ''}';
    return _Card(
      width: 194,
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 18,
            child: Row(
              children: [
                Icon(weatherIconFor(w.weatherCode, isDay: w.isDay), size: 16, color: _weatherBlue),
                const SizedBox(width: 4),
                RollingText(
                  text: _degrees(w.temperatureCelsius),
                  value: w.temperatureCelsius.round(),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, height: 1.0),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    weatherConditionFor(w.weatherCode),
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          _line(feels, const TextStyle(color: _secondaryText, fontSize: 11)),
          _line(
            'Humidity ${w.humidityPercent.round()}% · UV ${w.uvIndex.round()}',
            const TextStyle(color: _mutedText, fontSize: 11),
          ),
          _line(
            'Wind ${w.windSpeedKmh.round()} km/h ${weatherCompassDirection(w.windDirectionDegrees)}',
            const TextStyle(color: _mutedText, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _BatteryAlarmCard extends StatelessWidget {
  const _BatteryAlarmCard({required this.battery, required this.alarm});

  final BatterySnapshot? battery;
  final ClockAlarm? alarm;

  @override
  Widget build(BuildContext context) {
    final b = battery;
    return _Card(
      width: 136,
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (b != null) ...[
            SizedBox(
              height: 16,
              child: Row(
                children: [
                  RollingText(
                    text: '${b.percentageRounded}%',
                    value: b.percentageRounded,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      batteryStatusLine(b),
                      style: TextStyle(
                        color: b.isCharging ? _good : _secondaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            _ProgressBar(fraction: b.percentage, color: _batteryColor(b)),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
          ] else
            const SizedBox(height: 0),
          _AlarmRow(alarm: alarm),
        ],
      ),
    );
  }
}

class _AlarmRow extends StatelessWidget {
  const _AlarmRow({required this.alarm});

  final ClockAlarm? alarm;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    final label = a == null
        ? 'No alarm set'
        : (a.title.isEmpty || a.title == 'Alarm' ? a.formattedTime() : '${a.formattedTime()} · ${a.title}');
    return SizedBox(
      height: 13,
      child: Row(
        children: [
          Icon(Icons.alarm, size: 11, color: a == null ? _mutedText : _alarmYellow),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: a == null ? _mutedText : _secondaryText,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) =>
                LinearProgressIndicator(value: v, color: color, backgroundColor: Colors.white.withValues(alpha: 0.14)),
          ),
        ),
      ),
    );
  }
}

class _WiFiCard extends StatelessWidget {
  const _WiFiCard({required this.wifi});

  final DashboardWiFi? wifi;

  @override
  Widget build(BuildContext context) {
    final w = wifi;
    final String status;
    final Color statusColor;
    final String detail;
    if (w == null) {
      status = 'Wi-Fi';
      statusColor = _mutedText;
      detail = 'Not available';
    } else if (w.connected) {
      status = 'Connected';
      statusColor = _good;
      detail = w.name;
    } else {
      status = 'Disconnected';
      statusColor = _bad;
      detail = 'No network';
    }
    return _Card(
      width: 122,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 13,
            child: Row(
              children: [
                Icon(w != null && !w.connected ? Icons.wifi_off : Icons.wifi, size: 12, color: statusColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    status,
                    style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          _line(
            detail,
            TextStyle(
              color: w != null && w.connected ? Colors.white : _mutedText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            height: 14,
          ),
        ],
      ),
    );
  }
}

class _BluetoothCard extends StatelessWidget {
  const _BluetoothCard({required this.devices});

  final List<BluetoothDeviceBattery> devices;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (devices.isEmpty) {
      content = const Align(
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Icon(Icons.bluetooth, size: 12, color: _mutedText),
            SizedBox(width: 4),
            Flexible(
              child: Text(
                'No Bluetooth devices',
                style: TextStyle(color: _mutedText, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    } else {
      final shown = devices.take(2).toList();
      final extra = devices.length > 2 ? devices.length - 1 : 0;
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _deviceRow(shown.first),
          if (shown.length > 1)
            extra > 0
                ? SizedBox(
                    height: 14,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('+$extra more', style: const TextStyle(color: _mutedText, fontSize: 11)),
                    ),
                  )
                : _deviceRow(shown[1]),
        ],
      );
    }
    return _Card(
      width: 208,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: content,
    );
  }

  Widget _deviceRow(BluetoothDeviceBattery device) {
    return SizedBox(
      height: 14,
      child: Row(
        children: [
          const Icon(Icons.bluetooth, size: 12, color: _bluetoothBlue),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              device.name,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(color: _chipFill, borderRadius: BorderRadius.circular(7)),
            child: Text(
              '${device.batteryPercent}%',
              style: const TextStyle(
                color: _secondaryText,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
