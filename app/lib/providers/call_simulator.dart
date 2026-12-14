import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'call_provider.dart';

/// Debug builds only: plays call states without a real call, so the pills and their
/// transitions can be looked at and timed.
///
///     curl 'localhost:48877/?state=inCall&app=Google%20Meet&name=abc-defg-hij&since=120&view=collapsed'
///     curl 'localhost:48877/?state=ended'
///
/// Query parameters:
///  - `state`: inCall | ended
///  - `id`: which call (default `sim`); a different id is a different call
///  - `name`: the meeting's title or code (leave out for the app-only fallback)
///  - `app`: the app's name (leave out, with no name, for "Call in progress")
///  - `video`: 1 for a video call
///  - `since`: seconds ago the call connected, for the running length
///  - `screenshot`: the path of an image to treat as a screenshot that was just taken
///  - `hover`: 1 | 0, to move the pointer onto or off the pill (the same path a real pointer takes)
///  - `view`: expanded | collapsed, to open or close the island before the state plays
class CallSimulator {
  CallSimulator._();

  static const int port = 48877;
  static HttpServer? _server;

  static Future<void> start(
    void Function(CallEvent event) emit, {
    void Function(bool expanded)? setView,
    void Function(String path)? onScreenshot,
    void Function(bool hovering)? setHover,
  }) async {
    if (!kDebugMode || _server != null) return;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      _server = server;
      server.listen((request) async {
        final params = Map<String, String>.of(request.uri.queryParameters);
        if (request.method == 'POST') {
          try {
            final body = await utf8.decoder.bind(request).join();
            final json = jsonDecode(body);
            if (json is Map) json.forEach((k, v) => params['$k'] = '$v');
          } on FormatException {
            // Fall back to the query string alone.
          }
        }
        final view = params['view'];
        if (view == 'expanded' || view == 'collapsed') setView?.call(view == 'expanded');
        final hover = params['hover'];
        if (hover == '1' || hover == '0') setHover?.call(hover == '1');
        final screenshot = params['screenshot'];
        if (screenshot != null && onScreenshot != null) {
          onScreenshot(screenshot);
          request.response.write('ok screenshot\n');
          await request.response.close();
          return;
        }
        if (hover != null && params['state'] == null) {
          request.response.write('ok hover\n');
          await request.response.close();
          return;
        }
        final event = _parse(params);
        if (event == null) {
          request.response
            ..statusCode = HttpStatus.badRequest
            ..write('need state=inCall|ended\n');
        } else {
          emit(event);
          request.response.write('ok ${event.state.name}\n');
        }
        await request.response.close();
      });
    } on SocketException {
      // Port taken (a second debug instance): the simulator is optional.
    }
  }

  static void stop() {
    _server?.close(force: true);
    _server = null;
  }

  static CallEvent? _parse(Map<String, String> p) {
    final state = CallState.parse(p['state']);
    if (state == null) return null;
    final since = int.tryParse(p['since'] ?? '');
    return CallEvent(
      id: p['id'] ?? 'sim',
      state: state,
      appName: p['app'] ?? '',
      title: p['name'],
      isVideo: p['video'] == '1' || p['video'] == 'true',
      connectedAt: since == null ? null : DateTime.now().subtract(Duration(seconds: since)),
    );
  }
}
