import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/wifi_connection_provider.dart';

void main() {
  test('a join or leave event is not a baseline', () {
    final e = parseWiFiConnectionEvent({'name': 'Home', 'connected': true});
    expect(e.name, 'Home');
    expect(e.connected, isTrue);
    expect(e.isBaseline, isFalse);
  });

  test('the state that held when monitoring began is flagged as a baseline', () {
    final e = parseWiFiConnectionEvent({'name': 'Home', 'connected': true, 'baseline': true});
    expect(e.isBaseline, isTrue);
  });

  test('no network at launch arrives as an empty name, not connected, baseline', () {
    final e = parseWiFiConnectionEvent({'name': '', 'connected': false, 'baseline': true});
    expect(e.name, isEmpty);
    expect(e.connected, isFalse);
    expect(e.isBaseline, isTrue);
  });
}
