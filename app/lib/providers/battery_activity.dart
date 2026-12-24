import 'battery_provider.dart';

/// At or below this the Mac's battery counts as low (orange on the dashboard).
const int batteryLowPercent = 20;

/// At or below this it counts as critical (red on the dashboard).
const int batteryCriticalPercent = 15;

/// "Charging", "Charged", "On power adapter" or "On battery" — shared with the dashboard.
String batteryStatusLine(BatterySnapshot snapshot) => _statusLine(snapshot);

String _statusLine(BatterySnapshot snapshot) {
  if (snapshot.isCharged && snapshot.isOnACPower) return 'Charged';
  if (snapshot.isCharging) return 'Charging';
  if (snapshot.isOnACPower) return 'On power adapter';
  return 'On battery';
}
