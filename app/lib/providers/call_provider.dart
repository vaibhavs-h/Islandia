import 'package:flutter/services.dart';

/// Where a call or meeting is, as the pill tells it. Declaration order is the
/// order a call normally moves through.
enum CallState {
  /// Someone is calling the user and it is ringing.
  incoming,

  /// The user is calling someone and it is ringing there.
  outgoing,

  /// In a meeting that is locked or has a waiting room, not yet let in.
  waiting,

  /// Just admitted or just answered: the call has connected.
  connected,

  /// In a call or meeting.
  inCall,

  /// The call finished.
  ended,

  /// An incoming call that rang out.
  missed,

  /// An incoming call that was turned down.
  declined;

  static CallState? parse(Object? raw) {
    for (final state in CallState.values) {
      if (state.name == raw) return state;
    }
    return null;
  }

  bool get isRinging => this == incoming;

  /// The three that say a call is over.
  bool get isExit => this == ended || this == missed || this == declined;
}

/// What the user can do from the pill for a call. Native lists only the ones
/// that really work for the source app.
enum CallAction { open, accept, decline, leave }

/// One call or meeting session, as native reports it. [id] stays the same for
/// the whole session, so a later event with the same id is the same call
/// moving to its next [state].
///
/// Everything except [id], [state] and [appName] may be missing: the pill has a
/// fallback for each (a monogram for no avatar, the app's own name for no
/// caller, "Call in progress" for nothing at all).
class CallEvent {
  const CallEvent({
    required this.id,
    required this.state,
    required this.appName,
    this.appId,
    this.title,
    this.isVideo = false,
    this.connectedAt,
    this.icon,
    this.avatar,
    this.actions = const {CallAction.open},
  });

  final String id;
  final CallState state;

  /// The app or service people know it by ("Zoom", "Google Meet", "FaceTime").
  final String appName;

  /// Bundle identifier of the app that owns the call (the browser, for a web
  /// call).
  final String? appId;

  /// The caller's name or the meeting's title.
  final String? title;
  final bool isVideo;

  /// When the call connected, so the pill can count its length.
  final DateTime? connectedAt;

  /// The app's icon (PNG).
  final Uint8List? icon;

  /// The caller's photo (PNG), when one is known.
  final Uint8List? avatar;
  final Set<CallAction> actions;

  bool can(CallAction action) => actions.contains(action);

  CallEvent copyWith({CallState? state, Set<CallAction>? actions, DateTime? connectedAt}) {
    return CallEvent(
      id: id,
      state: state ?? this.state,
      appName: appName,
      appId: appId,
      title: title,
      isVideo: isVideo,
      connectedAt: connectedAt ?? this.connectedAt,
      icon: icon,
      avatar: avatar,
      actions: actions ?? this.actions,
    );
  }

  /// Null when the map is not a call event native understands.
  static CallEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final state = CallState.parse(raw['state']);
    final appName = raw['appName'];
    if (id is! String || state == null || appName is! String) return null;
    final connected = raw['connectedAtMs'];
    final actions = <CallAction>{CallAction.open};
    final rawActions = raw['actions'];
    if (rawActions is List) {
      actions
        ..clear()
        ..addAll([
          for (final a in rawActions)
            for (final action in CallAction.values)
              if (action.name == a) action,
        ]);
    }
    return CallEvent(
      id: id,
      state: state,
      appName: appName,
      appId: raw['appId'] as String?,
      title: (raw['title'] as String?)?.trim().isEmpty ?? true ? null : (raw['title'] as String).trim(),
      isVideo: raw['video'] == true,
      connectedAt: connected is int ? DateTime.fromMillisecondsSinceEpoch(connected) : null,
      icon: raw['icon'] is Uint8List ? raw['icon'] as Uint8List : null,
      avatar: raw['avatar'] is Uint8List ? raw['avatar'] as Uint8List : null,
      actions: actions,
    );
  }
}

/// Calls and meetings from any app or browser tab (§04, Phase 6). Native
/// (CallActivityChannel.swift) works out which app is in a call from what the
/// system already exposes and reports each change of state as one event.
class CallProvider {
  CallProvider._();

  static const EventChannel _channel = EventChannel('islandia/call-activity/updates');

  static Stream<CallEvent> get updates {
    return _channel
        .receiveBroadcastStream()
        .map(CallEvent.fromMap)
        .where((event) => event != null)
        .cast<CallEvent>()
        .handleError((Object _) {});
  }
}

/// Buttons on the pill that act on the call itself.
class CallControl {
  CallControl._();

  static const MethodChannel _channel = MethodChannel('islandia/call-activity/control');

  /// True when the app took the action. Open brings the call's app forward.
  static Future<bool> perform(String callId, CallAction action) async {
    try {
      return await _channel.invokeMethod<bool>('perform', {'id': callId, 'action': action.name}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
