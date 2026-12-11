import 'dart:async';

import '../engine/activity_stack.dart';
import 'call_activity.dart';
import 'call_provider.dart';

/// How long each kind of call pill holds the surface.
abstract final class CallTiming {
  /// Calling out, waiting to be let in, joined: the pill shows this long and
  /// hands back. The view changing, or the pointer resting on it, starts it
  /// over (the shell does that for every brief pill).
  static const Duration window = Duration(seconds: 5);

  /// An incoming call that was answered: just long enough to see it connect.
  static const Duration answered = Duration(milliseconds: 1200);

  /// The beat after a call ends or is declined.
  static const Duration ended = Duration(milliseconds: 900);

  /// A missed call stays a little longer, so it can be read.
  static const Duration missed = Duration(seconds: 2);
}

typedef CallActionPerformer = Future<bool> Function(String callId, CallAction action);

/// Turns the stream of call events into the one call pill on the stack.
///
/// The rules:
///  - An incoming call takes the surface and keeps it until the ring ends
///    (answered, declined, missed or cancelled). If a second one rings, it
///    shows; when it ends, the first (if still ringing) comes back.
///  - Calling out, waiting to be let in and joining show for [CallTiming.window]
///    and hand back. They show once per state change, not on every update, and
///    never while a call is ringing.
///  - Connected and in-a-call are one stretch of a call: moving between them
///    updates the pill without starting its window over.
///  - A call that ends while its pill is up gets a brief ended / declined /
///    missed beat first. One that ends after its pill has already handed back
///    leaves nothing.
///  - The pill hands back to whatever was underneath, in the view it was in;
///    the stack and the shell do that, there is nothing to restore here.
class CallPillController {
  CallPillController({required this.stack, CallActionPerformer? perform, DateTime Function()? now})
    : _perform = perform ?? CallControl.perform,
      _now = now ?? DateTime.now;

  final ActivityStack stack;
  final CallActionPerformer _perform;
  final DateTime Function() _now;

  /// The latest event for every call that is still going.
  final Map<String, CallEvent> _sessions = {};

  /// Incoming calls still ringing, the one on top last.
  final List<String> _ringing = [];

  /// The state the pill last showed for each call, so a repeat of it is an
  /// update, not a new arrival.
  final Map<String, CallState> _shownState = {};

  /// When each call connected, so the length survives its pill.
  final Map<String, DateTime> _connectedAt = {};

  String? _displayedId;
  Timer? _restore;

  /// The call whose pill is on the stack right now, if any.
  String? get displayedCallId => stack.entries.any((a) => a.id == callActivityId) ? _displayedId : null;

  void handle(CallEvent event) {
    final previous = _sessions[event.id];
    if (event.state.isExit) {
      _exit(event, previous);
      return;
    }

    var e = event;
    if ((e.state == CallState.connected || e.state == CallState.inCall)) {
      final at = e.connectedAt ?? _connectedAt[e.id] ?? _now();
      _connectedAt[e.id] = at;
      if (e.connectedAt == null) e = e.copyWith(connectedAt: at);
    }
    _sessions[e.id] = e;

    if (e.state == CallState.incoming) {
      _incoming(e, previous);
    } else {
      _window(e, previous);
    }
  }

  void _incoming(CallEvent e, CallEvent? previous) {
    if (!_ringing.contains(e.id)) {
      _ringing.add(e.id);
    } else if (_ringing.last != e.id) {
      // Pushed again: the one that just spoke is the one to show.
      _ringing
        ..remove(e.id)
        ..add(e.id);
    }
    _restore?.cancel();
    _shownState[e.id] = CallState.incoming;
    _show(e, window: null);
  }

  void _window(CallEvent e, CallEvent? previous) {
    final wasRinging = _ringing.remove(e.id);
    final shown = _shownState[e.id];

    if (wasRinging) {
      // Answered. Hold the surface just long enough to see it connect.
      _shownState[e.id] = e.state;
      if (displayedCallId == e.id) {
        _show(e, window: CallTiming.answered);
        _restoreAfter(CallTiming.answered);
      }
      return;
    }

    // Anything but a ring is held back while a call is ringing.
    if (_ringing.isNotEmpty) {
      _shownState[e.id] = e.state;
      return;
    }

    final sameStretch = _isOneStretch(shown, e.state);
    if (shown == e.state || sameStretch) {
      // The same moment with fresh details (a title that arrived late, the
      // length ticking): update what is up, keeping the time it has left.
      _shownState[e.id] = e.state;
      if (displayedCallId == e.id) _show(e, window: _remaining() ?? CallTiming.window);
      return;
    }

    _shownState[e.id] = e.state;
    _show(e, window: CallTiming.window);
  }

  /// Connected and in-a-call are the same stretch of the same call.
  static bool _isOneStretch(CallState? a, CallState b) {
    bool joined(CallState? s) => s == CallState.connected || s == CallState.inCall;
    return joined(a) && joined(b);
  }

  void _exit(CallEvent event, CallEvent? previous) {
    final id = event.id;
    final wasRinging = _ringing.remove(id);
    final onScreen = displayedCallId == id;
    final base = previous ?? event;
    final connected = _connectedAt[id] ?? base.connectedAt;
    final length = connected == null ? null : _now().difference(connected);
    _sessions.remove(id);
    _shownState.remove(id);
    _connectedAt.remove(id);

    if (!onScreen) {
      // Its pill already handed back (or never showed). If another call is
      // ringing the surface is theirs already.
      if (wasRinging && _ringing.isNotEmpty) _restoreAfter(Duration.zero);
      return;
    }

    final hold = switch (event.state) {
      CallState.missed => CallTiming.missed,
      _ => CallTiming.ended,
    };
    _restore?.cancel();
    _show(
      CallEvent(
        id: id,
        state: event.state,
        appName: base.appName,
        appId: base.appId,
        title: base.title,
        isVideo: base.isVideo,
        connectedAt: connected,
        icon: base.icon,
        avatar: base.avatar,
        actions: const {},
      ),
      window: hold,
      length: length,
    );
    _restoreAfter(hold);
  }

  /// After a beat, bring back a call that is still ringing underneath.
  void _restoreAfter(Duration delay) {
    _restore?.cancel();
    if (_ringing.isEmpty) return;
    _restore = Timer(delay, () {
      if (_ringing.isEmpty) return;
      final id = _ringing.last;
      final e = _sessions[id];
      if (e != null) _show(e, window: null);
    });
  }

  void _show(CallEvent e, {required Duration? window, Duration? length}) {
    _displayedId = e.id;
    stack.register(buildCallActivity(e, window: window, length: length, onAction: press));
  }

  /// Time left on the pill that is up, wherever the shell has moved its clock to.
  Duration? _remaining() {
    final left = stack.remainingOf(callActivityId);
    if (left == null) return null;
    return left < const Duration(milliseconds: 400) ? const Duration(milliseconds: 400) : left;
  }

  /// A button on the pill was pressed.
  Future<void> press(CallEvent event, CallAction action) {
    return _perform(event.id, action).then((ok) {
      if (!ok) return;
      // Opening the app is what the brief pill was for; it can go. A ringing
      // call stays until it stops ringing.
      if (action == CallAction.open && !event.state.isRinging && displayedCallId == event.id) {
        stack.remove(callActivityId);
      }
    });
  }

  void dispose() {
    _restore?.cancel();
  }
}
