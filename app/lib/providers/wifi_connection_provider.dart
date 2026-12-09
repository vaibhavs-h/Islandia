import 'package:flutter/services.dart';

/// A single join or leave event for a Wi-Fi network — see
/// WiFiConnectionChannel.swift for where this comes from (CoreWLAN's
/// CWEventDelegate, gated behind Location Services authorization).
class WiFiConnectionEvent {
  const WiFiConnectionEvent({required this.name, required this.connected, this.isBaseline = false});

  final String name;
  final bool connected;

  /// The state that already held when monitoring began (or authorization
  /// arrived) — not a join or leave, so it updates what the dashboard shows
  /// but must never raise a "connected" banner. An empty [name] with
  /// `connected == false` means no network was joined.
  final bool isBaseline;
}

WiFiConnectionEvent parseWiFiConnectionEvent(Object? raw) {
  final map = (raw as Map).cast<String, Object?>();
  return WiFiConnectionEvent(
    name: map['name'] as String,
    connected: map['connected'] as bool,
    isBaseline: map['baseline'] as bool? ?? false,
  );
}

/// Real Wi-Fi network join/leave (§05, v1 tier) — same shape as
/// BluetoothClassicProvider: native already hands over discrete events,
/// nothing to diff here, just forward each one.
class WiFiConnectionProvider {
  WiFiConnectionProvider._();

  static const EventChannel _channel = EventChannel('islandia/wifi-connection/updates');

  static Stream<WiFiConnectionEvent> get updates {
    return _channel.receiveBroadcastStream().map(parseWiFiConnectionEvent).handleError((Object _) {});
  }
}
