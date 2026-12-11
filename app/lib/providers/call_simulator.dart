import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'call_provider.dart';

/// Debug builds only: plays call states without a real call, so every pill and
/// transition can be looked at and timed.
///
///     curl 'localhost:48877/?state=incoming&name=Aarav%20Mehta&app=FaceTime&actions=open,accept,decline'
///
/// Query parameters:
///  - `state`: incoming | outgoing | waiting | connected | inCall | ended | missed | declined
///  - `id`: which call (default `sim`); a different id is a different call
///  - `name`: the caller or meeting title (leave out for the app-only fallback)
///  - `app`: the app's name (leave out, with no name, for "Call in progress")
///  - `video`: 1 for a video call
///  - `since`: seconds ago the call connected, for the running length
///  - `actions`: comma list of open, accept, decline, leave (default `open`)
///  - `view`: expanded | collapsed, to open or close the island before the state plays
class CallSimulator {
  CallSimulator._();

  static const int port = 48877;
  static HttpServer? _server;

  static Future<void> start(void Function(CallEvent event) emit, {void Function(bool expanded)? setView}) async {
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
        final event = _parse(params);
        if (event == null) {
          request.response
            ..statusCode = HttpStatus.badRequest
            ..write('need state=incoming|outgoing|waiting|connected|inCall|ended|missed|declined\n');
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
    final actions = <CallAction>{
      for (final name in (p['actions'] ?? 'open').split(','))
        for (final a in CallAction.values)
          if (a.name == name.trim()) a,
    };
    return CallEvent(
      id: p['id'] ?? 'sim',
      state: state,
      appName: p['app'] ?? '',
      title: p['name'],
      isVideo: p['video'] == '1' || p['video'] == 'true',
      connectedAt: since == null ? null : DateTime.now().subtract(Duration(seconds: since)),
      actions: actions,
      icon: null,
      avatar: null,
    );
  }
}
