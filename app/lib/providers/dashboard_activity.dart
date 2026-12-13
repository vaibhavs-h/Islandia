import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion.dart';
import '../shell/motion_widgets.dart';
import 'battery_activity.dart' show batteryCriticalPercent, batteryLowPercent, batteryStatusLine;
import 'battery_provider.dart';
import 'call_layouts.dart';
import 'bluetooth_battery_provider.dart';
import 'clock_awareness_provider.dart';
import 'dashboard_deck.dart';
import 'dashboard_layout.dart';
import 'dashboard_tasks.dart';
import 'dashboard_tokens.dart';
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
const Color _bluetoothBlue = Color(0xFF0A84FF);
const Color _good = Color(0xFF30D158);
const Color _warn = Color(0xFFFF9F0A);
const Color _bad = Color(0xFFFF453A);
const Color _chipFill = Color(0xFF1C1C1E);

Color _batteryColor(BatterySnapshot b) {
  if (b.isCharging) return _good;
  if (b.percentageRounded <= batteryCriticalPercent) return _bad;
  if (b.percentageRounded <= batteryLowPercent) return _warn;
  return Colors.white;
}

String _degrees(double celsius) => '${celsius.round()}°';

String _semanticsSummary(DashboardData data, {String? time}) {
  final parts = <String>[];
  if (time != null) parts.add(time);
  final w = time == null ? data.weather : null;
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

/// The time source for the collapsed clock; tests replace it.
@visibleForTesting
DateTime Function() dashboardClockNow = DateTime.now;

/// 24-hour "HH:mm" in the Mac's own time zone.
String _clockText(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The collapsed pill's left slot: the local time as a 24-hour digital clock.
/// It redraws only when the minute changes (one timer aimed at the next
/// minute boundary), so it costs nothing between ticks.
class _DashboardClock extends StatefulWidget {
  const _DashboardClock({this.style});

  final TextStyle? style;

  @override
  State<_DashboardClock> createState() => _DashboardClockState();
}

class _DashboardClockState extends State<_DashboardClock> {
  Timer? _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = dashboardClockNow();
    _schedule();
  }

  void _schedule() {
    final next = DateTime(_now.year, _now.month, _now.day, _now.hour, _now.minute + 1);
    // A small pad so the tick lands just after the boundary, never before it.
    final wait = next.difference(_now) + const Duration(milliseconds: 50);
    _timer = Timer(wait, () {
      if (!mounted) return;
      setState(() => _now = dashboardClockNow());
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _clockText(_now),
      maxLines: 1,
      style:
          widget.style ??
          const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
    );
  }
}

class _IdleRow extends StatelessWidget {
  const _IdleRow({required this.data, this.nowPlaying});

  final DashboardData data;
  final NowPlayingTask? nowPlaying;

  @override
  Widget build(BuildContext context) {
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
              label: _semanticsSummary(data, time: _clockText(dashboardClockNow())),
              excludeSemantics: true,
              child: Row(
                children: [
                  const _DashboardClock(),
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
    // A call's row is drawn 8 in from each side, a little wider than the 12 the
    // other tasks use: the slot gets those 8 extra points.
    final isCall = primary is CallTask;
    final slotWidth = layout.primaryWidth + (isCall ? 8 : 0);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isCall ? CallLayouts.collapsedInset : 12),
      child: Row(
        children: [
          Expanded(
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: slotWidth,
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
                      child: buildCollapsedPrimary(primary, slotWidth),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (hasRight) ...[
            const SizedBox(width: 6),
            Container(width: 1, height: 17, color: DashColors.divider),
            const SizedBox(width: 6),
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
    this.shrink = false,
  });

  /// Let the label ellipsize instead of forcing the row wider.
  final bool shrink;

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
        else
          Text(label, style: labelStyle, maxLines: 1),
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

  /// Which way the queue was last paged, for the slide; cleared shortly after
  /// so an unrelated tile change does not slide sideways.
  int _pageDirection = 0;
  Timer? _pageDirectionTimer;

  void _turn(int delta) {
    setState(() {
      _page += delta;
      _pageDirection = delta.sign;
    });
    _pageDirectionTimer?.cancel();
    _pageDirectionTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _pageDirection = 0);
    });
    widget.data.actions?.onInteraction();
  }

  @override
  void dispose() {
    _pageDirectionTimer?.cancel();
    super.dispose();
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
        padding: const EdgeInsets.all(6),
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
                  pageDirection: _pageDirection,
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

/// Music-only: every normal stat squeezed into 78 px (weather 186 wide, the
/// rest in two 36 px cards) so the Now Playing row can sit under them.
class _CompactGrid extends StatelessWidget {
  const _CompactGrid({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final b = data.battery;
    final a = data.nextAlarm;
    final wifi = data.wifi;
    final devices = data.bluetooth;
    final device = devices.isEmpty ? null : devices.first;
    final extra = devices.length > 1 ? devices.length - 1 : 0;
    return SizedBox(
      height: 78,
      child: Row(
        children: [
          _WeatherCard(weather: data.weather, width: 186, height: 78),
          const SizedBox(width: 6),
          Column(
            children: [
              _Card(
                width: 156,
                height: 36,
                borderRadius: dashboardCorners(topRight: true),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (b != null)
                      _line(
                        '${b.percentageRounded}% · ${batteryStatusLine(b)}',
                        TextStyle(
                          color: b.isCharging ? DashColors.charging : _batteryColor(b),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                        height: 15,
                      ),
                    _line(
                      a == null
                          ? 'No alarm set'
                          : (a.title.isEmpty || a.title == 'Alarm'
                                ? a.formattedTime()
                                : '${a.formattedTime()} · ${a.title}'),
                      TextStyle(color: a == null ? DashColors.textMuted : DashColors.textSecondary, fontSize: 11),
                      height: 13,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              _Card(
                width: 156,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _line(
                      wifi == null ? 'Wi-Fi not available' : (wifi.connected ? wifi.name : 'No Wi-Fi'),
                      TextStyle(
                        color: wifi == null
                            ? DashColors.textMuted
                            : (wifi.connected ? DashColors.textPrimary : DashColors.critical),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                      height: 15,
                    ),
                    _line(
                      device == null
                          ? 'No Bluetooth devices'
                          : '${device.name} ${device.batteryPercent}%${extra > 0 ? ' · +$extra' : ''}',
                      const TextStyle(color: DashColors.textSecondary, fontSize: 11),
                      height: 13,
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

/// The read-only strip over task tiles: weather, Wi-Fi, battery and the time,
/// spread edge to edge with small dots between. The network name gives way
/// (ellipsis) before anything else does.
class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final w = data.weather;
    final wifi = data.wifi;
    final b = data.battery;
    final noWifi = wifi != null && !wifi.connected;
    const style = TextStyle(
      color: DashColors.textPrimary,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final items = <Widget>[
      if (w != null)
        _IconLabel(
          icon: weatherIconFor(w.weatherCode, isDay: w.isDay),
          iconColor: DashColors.weather,
          iconSize: 13,
          gap: 4,
          label: _degrees(w.temperatureCelsius),
          labelStyle: style,
        ),
      if (wifi != null)
        Flexible(
          child: _IconLabel(
            icon: noWifi ? Icons.wifi_off : Icons.wifi,
            iconColor: noWifi ? DashColors.critical : DashColors.textSecondary,
            iconSize: 13,
            gap: 4,
            label: noWifi ? 'No Wi-Fi' : wifi.name,
            labelStyle: style.copyWith(color: noWifi ? DashColors.critical : DashColors.textPrimary),
            shrink: true,
          ),
        ),
      if (b != null)
        _IconLabel(
          icon: b.isCharging ? Icons.battery_charging_full : Icons.battery_full,
          iconColor: _batteryColor(b),
          iconSize: 14,
          gap: 3,
          label: '${b.percentageRounded}%',
          labelStyle: style.copyWith(color: _batteryColor(b), fontWeight: FontWeight.w600),
        ),
      _DashboardClock(style: style.copyWith(fontWeight: FontWeight.w600)),
    ];
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) children.add(const _StripDot());
      children.add(items[i]);
    }
    // 8 px in from the sides; the privacy dots sit in the padding above.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: dashboardHeaderHeight,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: children),
      ),
    );
  }
}

class _StripDot extends StatelessWidget {
  const _StripDot();

  @override
  Widget build(BuildContext context) => Container(
    width: 2.5,
    height: 2.5,
    decoration: const BoxDecoration(color: DashColors.textMuted, shape: BoxShape.circle),
  );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.width,
    required this.height,
    required this.padding,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(dashboardCardRadius)),
    this.ambient,
  });

  final BorderRadius borderRadius;
  final double width;
  final double height;
  final EdgeInsets padding;
  final Widget child;
  final Color? ambient;

  @override
  Widget build(BuildContext context) {
    return DashSurface(
      width: width,
      height: height,
      padding: padding,
      radius: borderRadius,
      ambient: ambient,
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

/// Weather: one big temperature, the condition beside it, then "feels like ·
/// place" and a line of humidity, UV and wind (the compass direction goes
/// first if the line is too long).
class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.weather, this.width = 196, this.height = 74});

  final WeatherSnapshot? weather;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final radius = dashboardCorners(topLeft: true);
    if (w == null) {
      return _Card(
        width: width,
        height: height,
        borderRadius: radius,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 16, color: DashColors.textMuted),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Weather unavailable',
                  style: TextStyle(color: DashColors.textMuted, fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final feels = 'Feels ${_degrees(w.apparentTemperatureCelsius)}${w.placeName != null ? ' · ${w.placeName}' : ''}';
    final stats = '${w.humidityPercent.round()}% · UV ${w.uvIndex.round()}';
    final wind = '${w.windSpeedKmh.round()} km/h ${weatherCompassDirection(w.windDirectionDegrees)}';
    final big = height >= 74;
    return _Card(
      width: width,
      height: height,
      borderRadius: radius,
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: big ? 8 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: big ? 24 : 22,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(weatherIconFor(w.weatherCode, isDay: w.isDay), size: 20, color: DashColors.weather),
                const SizedBox(width: 6),
                RollingText(
                  text: _degrees(w.temperatureCelsius),
                  value: w.temperatureCelsius.round(),
                  style: DashType.heroStat.copyWith(height: 1.0),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    weatherConditionFor(w.weatherCode),
                    style: DashType.title.copyWith(color: DashColors.textPrimary.withValues(alpha: 0.9)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          _line(feels, DashType.body.copyWith(color: DashColors.textSecondary), height: 14),
          const SizedBox(height: 3),
          SizedBox(
            height: 14,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '$stats · $wind',
                  style: DashType.caption.copyWith(color: DashColors.textMuted, height: 1.0),
                  maxLines: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Battery with the next alarm underneath. A Mac with no battery gets a
/// dedicated alarm card instead.
class _BatteryAlarmCard extends StatelessWidget {
  const _BatteryAlarmCard({required this.battery, required this.alarm});

  final BatterySnapshot? battery;
  final ClockAlarm? alarm;

  @override
  Widget build(BuildContext context) {
    final b = battery;
    final radius = dashboardCorners(topRight: true);
    if (b == null) return _DesktopAlarmCard(alarm: alarm, radius: radius);
    final color = _batteryColor(b);
    final stateColor = b.isCharging ? DashColors.charging : (color == Colors.white ? null : color);
    return _StateBloom(
      // Plugging in, or crossing into low / critical, blooms the card's rim once.
      stateKey: b.isCharging
          ? 'charging'
          : (b.percentageRounded <= batteryCriticalPercent
                ? 'critical'
                : (b.percentageRounded <= batteryLowPercent ? 'low' : 'ok')),
      color: stateColor ?? DashColors.textPrimary,
      radius: radius,
      child: _Card(
        width: 146,
        height: 74,
        borderRadius: radius,
        ambient: stateColor,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 22,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  RollingText(
                    text: '${b.percentageRounded}%',
                    value: b.percentageRounded,
                    style: DashType.cardStat.copyWith(color: stateColor ?? DashColors.textPrimary, height: 1.0),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        batteryStatusLine(b),
                        style: DashType.caption.copyWith(
                          color: b.isCharging ? DashColors.charging : DashColors.textPrimary.withValues(alpha: 0.85),
                          fontSize: 12,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _ProgressBar(
            fraction: b.percentage,
            color: color == Colors.white ? DashColors.textPrimary : color,
            charging: b.isCharging,
          ),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
            _AlarmRow(alarm: alarm),
          ],
        ),
      ),
    );
  }
}

/// Plays one soft rim bloom (0 → 28% → 0 over 320 ms) on [child] whenever
/// [stateKey] changes after the first build. Never flashes, never repeats.
class _StateBloom extends StatefulWidget {
  const _StateBloom({required this.stateKey, required this.color, required this.radius, required this.child});

  final String stateKey;
  final Color color;
  final BorderRadius radius;
  final Widget child;

  @override
  State<_StateBloom> createState() => _StateBloomState();
}

class _StateBloomState extends State<_StateBloom> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void didUpdateWidget(covariant _StateBloom old) {
    super.didUpdateWidget(old);
    if (old.stateKey != widget.stateKey && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final v = _controller.value;
                if (v == 0.0 || v == 1.0) return const SizedBox.shrink();
                // Up quickly, back down gently.
                final alpha = 0.28 * (v < 0.35 ? v / 0.35 : 1 - (v - 0.35) / 0.65);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.radius,
                    border: Border.all(color: widget.color.withValues(alpha: alpha), width: 1.5),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopAlarmCard extends StatelessWidget {
  const _DesktopAlarmCard({required this.alarm, required this.radius});

  final ClockAlarm? alarm;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    return _Card(
      width: 146,
      height: 74,
      borderRadius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: a == null
          ? const Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.alarm_off, size: 14, color: DashColors.textMuted),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'No alarm set',
                      style: TextStyle(color: DashColors.textMuted, fontSize: 11.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.alarm, size: 15, color: DashColors.sun),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        a.formattedTime(),
                        style: DashType.cardStat,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  a.title.isEmpty || a.title == 'Alarm' ? 'Alarm' : a.title,
                  style: DashType.body.copyWith(color: DashColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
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
      height: 15,
      child: Row(
        children: [
          Icon(Icons.alarm, size: 11, color: a == null ? DashColors.textMuted : DashColors.sun),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: a == null ? DashColors.textMuted : DashColors.textPrimary.withValues(alpha: 0.9),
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
  const _ProgressBar({required this.fraction, required this.color, this.charging = false});

  final double fraction;
  final Color color;

  /// Draws a small bolt at the end of the fill that rides along as the level
  /// rises, over a gap cut in the track.
  final bool charging;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 4,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: fraction.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              const boltWidth = 12.0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: v,
                        color: color,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  if (charging)
                    Positioned(
                      key: const ValueKey('charging-bolt'),
                      left: (width * v - boltWidth / 2).clamp(0.0, math.max(0.0, width - boltWidth)),
                      top: -4,
                      child: Container(
                        width: boltWidth,
                        height: 12,
                        alignment: Alignment.center,
                        // The card's own fill, so the bolt sits in a gap in the bar.
                        decoration: BoxDecoration(color: DashColors.card, borderRadius: BorderRadius.circular(3)),
                        child: Icon(Icons.bolt, size: 11, color: color),
                      ),
                    ),
                ],
              );
            },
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
      statusColor = DashColors.textMuted;
      detail = 'Not available';
    } else if (w.connected) {
      status = 'Connected';
      statusColor = DashColors.charging;
      detail = w.name;
    } else {
      status = 'Disconnected';
      statusColor = DashColors.critical;
      detail = 'No network';
    }
    final connected = w != null && w.connected;
    return _Card(
      width: 132,
      height: 44,
      borderRadius: dashboardCorners(bottomLeft: true),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 14,
            child: Row(
              children: [
                if (connected)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: const BoxDecoration(color: DashColors.charging, shape: BoxShape.circle),
                  )
                else ...[
                  Icon(w != null ? Icons.wifi_off : Icons.wifi, size: 12, color: statusColor),
                  const SizedBox(width: 5),
                ],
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
            connected ? DashType.title : DashType.caption.copyWith(color: DashColors.textSecondary, fontSize: 11.5),
            height: 16,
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
      content = const Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bluetooth, size: 12, color: DashColors.textMuted),
            SizedBox(width: 5),
            Flexible(
              child: Text(
                'No Bluetooth devices',
                style: TextStyle(color: DashColors.textMuted, fontSize: 11.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    } else {
      final shown = devices.take(2).toList();
      final more = devices.length > 2 ? devices.length - 2 : 0;
      TextStyle pct(BluetoothDeviceBattery d) => TextStyle(
        color: d.batteryPercent <= batteryLowPercent ? DashColors.warning : DashColors.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      content = Row(
        children: [
          const Icon(Icons.bluetooth, size: 13, color: DashColors.bluetooth),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final d in shown)
                  SizedBox(
                    height: 17,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(d.name, style: DashType.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < shown.length; i++)
                SizedBox(
                  height: 17,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${shown[i].batteryPercent}%${i == shown.length - 1 && more > 0 ? ' · +$more' : ''}',
                      style: pct(shown[i]),
                      maxLines: 1,
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return _Card(
      width: 210,
      height: 44,
      borderRadius: dashboardCorners(bottomRight: true),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: content,
    );
  }
}
