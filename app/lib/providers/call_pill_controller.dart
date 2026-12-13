import '../engine/activity_stack.dart';
import 'call_activity.dart';
import 'call_provider.dart';

/// How long each call pill holds the surface.
abstract final class CallTiming {
  /// Joining: the pill shows this long and hands back to the dashboard (which keeps the call's
  /// tile). The view changing, or the pointer resting on it, starts it over (the shell does
  /// that for every brief pill).
  static const Duration window = Duration(seconds: 5);

  /// The beat after a call ends while its own pill is still up.
  static const Duration ended = Duration(milliseconds: 900);

  /// The closing pill of a call that ends after its own pill had long handed back: it arrives
  /// out of nowhere, so it stays long enough to read the length.
  static const Duration endedOnItsOwn = Duration(milliseconds: 2500);
}

typedef CallActionPerformer = Future<bool> Function(String callId, CallAction action);

/// Turns the stream of call events into the one call pill on the stack.
///
/// The rules:
///  - A call that starts shows for [CallTiming.window] and hands back. It shows once, not on
///    every update: a title that arrives late, or the length ticking, updates the pill that is
///    up and keeps the time it has left.
///  - A call that ends while its pill is up gets a brief ended beat ([CallTiming.ended]). One
///    that ends after its pill has already handed back gets its own "Call ended" pill with its
///    length ([CallTiming.endedOnItsOwn]).
///  - The pill hands back to whatever was underneath, in the view it was in; the stack and the
///    shell do that, there is nothing to restore here.
class CallPillController {
  CallPillController({required this.stack, CallActionPerformer? perform, DateTime Function()? now})
    : _perform = perform ?? CallControl.perform,
      _now = now ?? DateTime.now;

  final ActivityStack stack;
  final CallActionPerformer _perform;
  final DateTime Function() _now;

  /// The latest event for every call that is still going.
  final Map<String, CallEvent> _sessions = {};

  /// The calls whose pill has been shown, so an update to one is an update, not a new arrival.
  final Set<String> _shown = {};

  /// When each call connected, so the length survives its pill.
  final Map<String, DateTime> _connectedAt = {};

  String? _displayedId;
  CallState? _displayedState;

  /// Called whenever a call starts, changes or ends, so the dashboard can keep its call tile in
  /// step.
  void Function()? onSessionsChanged;

  /// Calls that are going on, oldest first: the ones the dashboard shows a tile for.
  List<CallEvent> get liveCalls => _sessions.values.toList();

  /// The call whose pill is on the stack right now, if any.
  /// Whether the call pill on the stack is the closing "Call ended" one (the shell moves differently
  /// into and out of it than into and out of a call that is going on).
  bool get displayedIsEnded => _displayedState == CallState.ended;

  String? get displayedCallId => stack.entries.any((a) => a.id == callActivityId) ? _displayedId : null;

  void handle(CallEvent event) {
    _handle(event);
    onSessionsChanged?.call();
  }

  void _handle(CallEvent event) {
    if (event.state.isExit) {
      _exit(event, _sessions[event.id]);
      return;
    }

    final at = event.connectedAt ?? _connectedAt[event.id] ?? _now();
    _connectedAt[event.id] = at;
    final e = event.connectedAt == null ? event.copyWith(connectedAt: at) : event;
    _sessions[e.id] = e;

    if (_shown.add(e.id)) {
      _show(e, window: CallTiming.window);
    } else if (displayedCallId == e.id) {
      // The same moment with fresh details: update what is up, keeping the time it has left.
      _show(e, window: _remaining() ?? CallTiming.window);
    }
  }

  void _exit(CallEvent event, CallEvent? previous) {
    final id = event.id;
    final onScreen = displayedCallId == id;
    final base = previous ?? event;
    final connected = _connectedAt[id] ?? base.connectedAt;
    final length = connected == null ? null : _now().difference(connected);
    _sessions.remove(id);
    _shown.remove(id);
    _connectedAt.remove(id);

    // A call that was never connected leaves nothing. One that was says it ended with how long it
    // lasted: briefly if its own pill is still up, for long enough to read if it is not.
    if (connected == null) return;
    _show(
      CallEvent(
        id: id,
        state: CallState.ended,
        appName: base.appName,
        appId: base.appId,
        title: base.title,
        isVideo: base.isVideo,
        connectedAt: connected,
        icon: base.icon,
        actions: const {},
      ),
      window: onScreen ? CallTiming.ended : CallTiming.endedOnItsOwn,
      length: length,
    );
  }

  void _show(CallEvent e, {required Duration window, Duration? length}) {
    _displayedId = e.id;
    _displayedState = e.state;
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
      // Opening the app is what the brief pill was for; it can go.
      if (action == CallAction.open && displayedCallId == event.id) {
        stack.remove(callActivityId);
      }
    });
  }

  void dispose() {}
}
