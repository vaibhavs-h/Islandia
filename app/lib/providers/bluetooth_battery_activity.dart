import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../shell/motion_widgets.dart';

/// Each call gets its own id (see buildBluetoothConnectionActivity) instead
/// of sharing one fixed string — a fast connect-then-disconnect needs to
/// read as two distinct arrivals, not one activity quietly changing its
/// mind mid-display.
int _connectionNotificationSequence = 0;

/// A device joining or leaving the battery-tracked set (§05, v1 tier) —
/// Alert tier, transient: announces itself once and ages out on its own
/// after 5s via the engine's
/// own timeout handling. Scoped to the same devices BluetoothBatteryProvider
/// already tracks (the standard GATT Battery Service), not every Bluetooth
/// device macOS knows about.
/// [batteryPercent] is shown only alongside a *connect* — a device that just
/// disconnected doesn't have a current reading worth announcing, and passing
/// one there would read as if it were still connected. It's also only ever
/// available for BLE devices in the first place (BluetoothBatteryProvider);
/// the Classic-device connect/disconnect path (BluetoothClassicProvider) has
/// no battery source at all, so it's always null there — the notification
/// just quietly omits it, same as today.
Activity buildBluetoothConnectionActivity({required String deviceName, required bool connected, int? batteryPercent}) {
  // A *fixed* id here (there used to be one) means ActivityStack treats a
  // fast reconnect/disconnect as the same activity being updated in place —
  // right for a battery percentage ticking down, wrong for "connected" and
  // "disconnected" being two different facts. An in-place update never
  // triggers island_shell's cross-fade at all, so the text just jumped,
  // sometimes visibly overlapping whatever was still fading out underneath
  // from the *previous* transition. Giving every call its own id makes each
  // one a genuine new arrival, which does cross-fade smoothly, same as any
  // other activity change.
  _connectionNotificationSequence++;
  final effectiveBatteryPercent = connected ? batteryPercent : null;
  return Activity(
    id: 'bluetooth-connection-$_connectionNotificationSequence',
    priority: ActivityPriority.alert,
    isTransient: true,
    autoDismissAfter: const Duration(seconds: 3),
    // Two distinct widgets, not one shared instance — see
    // wifi_connection_activity.dart's own equivalent for why: a size
    // tuned for the expanded card's full box leaked into the collapsed
    // pill too and truncated names that used to fit there.
    collapsedBuilder: (context, state) =>
        _BluetoothConnectionContent(deviceName: deviceName, connected: connected, batteryPercent: effectiveBatteryPercent, expanded: false),
    expandedBuilder: (context, state) =>
        _BluetoothConnectionContent(deviceName: deviceName, connected: connected, batteryPercent: effectiveBatteryPercent, expanded: true),
  );
}

class _BluetoothConnectionContent extends StatelessWidget {
  const _BluetoothConnectionContent({required this.deviceName, required this.connected, required this.expanded, this.batteryPercent});

  final String deviceName;
  final bool connected;
  final bool expanded;
  final int? batteryPercent;

  @override
  Widget build(BuildContext context) {
    final statusText = connected ? 'connected' : 'disconnected';
    final percent = batteryPercent;
    final label = '$deviceName $statusText${percent != null ? ', $percent percent' : ''}';
    final iconSize = expanded ? 20.0 : 18.0;
    final fontSize = expanded ? 17.0 : 15.0;
    // The stagger only applies to the expanded card; the collapsed pill is left exactly as it was.
    Widget stagedIcon(Widget w) => expanded ? StagedIcon(child: w) : w;
    Widget stagedText(Widget w) => expanded ? StagedText(child: w) : w;
    Widget stagedControls(Widget w) => expanded ? StagedControls(child: w) : w;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        stagedIcon(Icon(connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled, color: Colors.white, size: iconSize)),
        SizedBox(width: expanded ? 10 : 9),
        Flexible(
          child: stagedText(
            Text(
              '$deviceName $statusText',
              style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: expanded ? FontWeight.w600 : FontWeight.normal),
              overflow: TextOverflow.ellipsis,
              textAlign: expanded ? TextAlign.center : TextAlign.start,
            ),
          ),
        ),
        if (percent != null) ...[
          SizedBox(width: expanded ? 9 : 8),
          stagedControls(Icon(_batteryIconFor(percent), color: Colors.white60, size: expanded ? 17 : 15)),
          const SizedBox(width: 3),
          stagedControls(
            Text('$percent%', style: TextStyle(color: Colors.white60, fontSize: expanded ? 15 : 13, fontWeight: FontWeight.w600)),
          ),
        ],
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

IconData _batteryIconFor(int percent) {
  if (percent <= 10) return Icons.battery_alert;
  if (percent <= 50) return Icons.battery_3_bar;
  return Icons.battery_full;
}
