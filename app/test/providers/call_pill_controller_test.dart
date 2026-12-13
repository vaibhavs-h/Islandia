import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/engine/activity_stack.dart';
import 'package:islandia/providers/call_activity.dart';
import 'package:islandia/providers/call_pill_controller.dart';
import 'package:islandia/providers/call_provider.dart';

CallEvent _event(
  CallState state, {
  String id = 'a',
  String? title = 'Aarav Mehta',
  String app = 'FaceTime',
  DateTime? connectedAt,
}) => CallEvent(id: id, state: state, appName: app, title: title, connectedAt: connectedAt);

Activity _other(String id, ActivityPriority priority) => Activity(
  id: id,
  priority: priority,
  collapsedBuilder: (context, state) => const SizedBox.shrink(),
  expandedBuilder: (context, state) => const SizedBox.shrink(),
);

void main() {
  late ActivityStack stack;
  late List<(String, CallAction)> performed;
  late CallPillController calls;

  void setUpController(FakeAsync async) {
    final clock = async.getClock(DateTime(2026, 12, 12, 9));
    stack = ActivityStack(now: clock.now);
    performed = [];
    calls = CallPillController(
      stack: stack,
      now: clock.now,
      perform: (id, action) async {
        performed.add((id, action));
        return true;
      },
    );
  }

  Activity? callPill() => stack.entries.where((a) => a.id == callActivityId).firstOrNull;

  group('liveCalls (the dashboard tile)', () {
    test('lists the calls that are going on, and tells the dashboard when they change', () {
      fakeAsync((async) {
        setUpController(async);
        var changes = 0;
        calls.onSessionsChanged = () => changes++;

        calls.handle(_event(CallState.inCall, id: 'meet', app: 'Google Meet', title: 'abc'));
        expect(calls.liveCalls.map((e) => e.id), ['meet']);

        calls.handle(_event(CallState.inCall, id: 'chat', app: 'Discord'));
        expect(calls.liveCalls.map((e) => e.id), ['meet', 'chat']);

        calls.handle(_event(CallState.ended, id: 'meet'));
        expect(calls.liveCalls.map((e) => e.id), ['chat']);
        expect(changes, 3);
      });
    });

    test('keeps a call after its brief pill has handed back, with the time it connected', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall, id: 'meet', app: 'Google Meet'));
        async.elapse(CallTiming.window + const Duration(seconds: 1));
        expect(callPill(), isNull);
        expect(calls.liveCalls.single.id, 'meet');
        expect(calls.liveCalls.single.connectedAt, DateTime(2026, 12, 12, 9));
      });
    });
  });

  group('joining a call', () {
    test('shows for five seconds, above everything, then hands back', () {
      fakeAsync((async) {
        setUpController(async);
        stack
          ..register(_other('dashboard', ActivityPriority.dashboard))
          ..register(_other('timer-ringing', ActivityPriority.ringingEvent));

        calls.handle(_event(CallState.inCall));
        expect(stack.top!.id, callActivityId);
        expect(stack.top!.priority, ActivityPriority.call);
        expect(callPill()!.autoDismissAfter, CallTiming.window);
        expect(callPill()!.holdCue, isTrue, reason: 'the countdown cue is on for the five-second pill');

        async.elapse(const Duration(seconds: 4));
        expect(stack.top!.id, callActivityId);
        async.elapse(const Duration(seconds: 1, milliseconds: 50));
        expect(stack.top!.id, 'timer-ringing');
        calls.dispose();
      });
    });

    test('the same call reported again is an update, not a new arrival', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        calls.handle(_event(CallState.inCall));
        async.elapse(const Duration(seconds: 6));
        expect(stack.top!.id, 'dashboard');

        // Native keeps reporting the call (a title arrives, the length ticks).
        calls.handle(_event(CallState.inCall, title: 'Product Review'));
        expect(stack.top!.id, 'dashboard');
        calls.dispose();
      });
    });

    test('a detail that arrives mid-window updates the pill without restarting the window', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall, title: null));
        async.elapse(const Duration(seconds: 3));
        calls.handle(_event(CallState.inCall, title: 'Product Review'));

        // About two seconds were left and about two are still left.
        expect(callPill()!.autoDismissAfter!, lessThan(const Duration(milliseconds: 2100)));
        expect(callPill()!.autoDismissAfter!, greaterThan(const Duration(milliseconds: 1900)));
        async.elapse(const Duration(milliseconds: 2100));
        expect(callPill(), isNull);
        calls.dispose();
      });
    });

    test('the view changing under the pill starts its five seconds over, and an update keeps what is left', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall));
        async.elapse(const Duration(seconds: 4));
        // The shell re-registers the top pill when the view changes.
        stack.register(callPill()!);
        async.elapse(const Duration(seconds: 3));
        expect(callPill(), isNotNull, reason: 'the reset gave it another full five seconds');

        calls.handle(_event(CallState.inCall, title: 'Product Review'));
        // Two seconds were left on the restarted clock.
        expect(callPill()!.autoDismissAfter!, lessThan(const Duration(milliseconds: 2100)));
        calls.dispose();
      });
    });

    test('a second call takes the surface, and both keep a tile', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall, id: 'a', title: 'Aarav Mehta'));
        calls.handle(_event(CallState.inCall, id: 'b', title: 'Priya Kapoor'));
        expect(calls.displayedCallId, 'b');
        expect(calls.liveCalls.map((e) => e.id), ['a', 'b']);
        calls.dispose();
      });
    });
  });

  group('a call ending', () {
    test('while its pill is up gives a brief ended beat', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        final since = DateTime(2026, 12, 12, 9).subtract(const Duration(minutes: 14, seconds: 28));
        calls.handle(_event(CallState.inCall, connectedAt: since));
        async.elapse(const Duration(seconds: 1));
        calls.handle(_event(CallState.ended));
        final pill = callPill()!;
        expect(pill.autoDismissAfter, CallTiming.ended);
        expect(pill.holdCue, isFalse);

        async.elapse(CallTiming.ended + const Duration(milliseconds: 50));
        expect(stack.top!.id, 'dashboard');
        calls.dispose();
      });
    });

    test('after its pill handed back gets a Call ended pill with its length', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        calls.handle(_event(CallState.inCall, id: 'b'));
        async.elapse(const Duration(seconds: 6));
        expect(stack.top!.id, 'dashboard', reason: 'the joined pill has handed back');

        async.elapse(const Duration(minutes: 5));
        calls.handle(_event(CallState.ended, id: 'b'));
        expect(stack.top!.id, callActivityId);
        expect(callPill()!.autoDismissAfter, CallTiming.endedOnItsOwn);
        // The 2.5 s Call ended pill counts down its last 1.5 s with the hairline (the 0.9 s beat does not).
        expect(callPill()!.holdCue, isTrue);
        expect(callPill()!.holdCueStyle.span, const Duration(milliseconds: 1500));

        async.elapse(CallTiming.endedOnItsOwn + const Duration(milliseconds: 50));
        expect(stack.top!.id, 'dashboard');
        expect(calls.liveCalls, isEmpty);
        calls.dispose();
      });
    });

    test('that was never seen starting says nothing', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        calls.handle(_event(CallState.ended, id: 'ghost'));
        expect(stack.top!.id, 'dashboard');
        expect(callPill(), isNull);
        calls.dispose();
      });
    });
  });

  group('Open', () {
    test('performs the action and dismisses the brief pill', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall));
        expect(callPill(), isNotNull);
        calls.press(_event(CallState.inCall), CallAction.open);
        async.flushMicrotasks();
        expect(performed.last, ('a', CallAction.open));
        expect(callPill(), isNull);
        calls.dispose();
      });
    });
  });

  group('CallEvent.fromMap', () {
    test('reads what native sends and fills in the defaults', () {
      final e = CallEvent.fromMap({
        'id': 'zoom:1',
        'state': 'inCall',
        'appName': 'Zoom',
        'appId': 'us.zoom.xos',
        'title': '  Product Review ',
        'video': true,
        'connectedAtMs': 1000,
        'actions': ['open', 'leave', 'bogus'],
      })!;
      expect(e.state, CallState.inCall);
      expect(e.title, 'Product Review');
      expect(e.isVideo, isTrue);
      expect(e.connectedAt, DateTime.fromMillisecondsSinceEpoch(1000));
      expect(e.actions, {CallAction.open}, reason: 'only Open exists');

      final bare = CallEvent.fromMap({'id': 'x', 'state': 'ended', 'appName': 'FaceTime'})!;
      expect(bare.title, isNull);
      expect(bare.actions, {CallAction.open});
    });

    test('ignores anything that is not a call, and the states that no longer exist', () {
      expect(CallEvent.fromMap('nope'), isNull);
      expect(CallEvent.fromMap({'id': 'x', 'state': 'dancing', 'appName': 'Zoom'}), isNull);
      expect(CallEvent.fromMap({'state': 'inCall', 'appName': 'Zoom'}), isNull);
      for (final gone in ['incoming', 'outgoing', 'waiting', 'connected', 'missed', 'declined']) {
        expect(CallEvent.fromMap({'id': 'x', 'state': gone, 'appName': 'Zoom'}), isNull, reason: gone);
      }
    });
  });
}
