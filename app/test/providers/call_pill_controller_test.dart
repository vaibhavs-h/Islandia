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

  group('an incoming call', () {
    test('takes the surface above everything and holds it with no timeout', () {
      fakeAsync((async) {
        setUpController(async);
        stack
          ..register(_other('dashboard', ActivityPriority.dashboard))
          ..register(_other('timer-ringing', ActivityPriority.ringingEvent))
          ..register(_other('wifi', ActivityPriority.alert));

        calls.handle(_event(CallState.incoming));

        expect(stack.top!.id, callActivityId);
        expect(stack.top!.priority, ActivityPriority.call);
        expect(stack.top!.autoDismissAfter, isNull);
        expect(stack.top!.holdsExpanded, isTrue);
        expect(stack.top!.expandable, isTrue);

        // A minute of ringing and it is still there.
        async.elapse(const Duration(minutes: 1));
        expect(stack.top!.id, callActivityId);
        calls.dispose();
      });
    });

    test('hands back to whatever was underneath when the ring stops being heard', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        calls.handle(_event(CallState.incoming));

        calls.handle(_event(CallState.missed));
        // The missed beat is up for two seconds, readable, then gone.
        expect(callPill()!.autoDismissAfter, CallTiming.missed);
        async.elapse(CallTiming.missed + const Duration(milliseconds: 50));
        expect(stack.top!.id, 'dashboard');
        calls.dispose();
      });
    });

    test('declined and cancelled hold the closing beat for 0.9 s', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.incoming));
        calls.handle(_event(CallState.declined));
        expect(callPill()!.autoDismissAfter, CallTiming.ended);
        async.elapse(CallTiming.ended + const Duration(milliseconds: 50));
        expect(callPill(), isNull);

        calls.handle(_event(CallState.incoming, id: 'b'));
        calls.handle(_event(CallState.ended, id: 'b'));
        expect(callPill()!.autoDismissAfter, CallTiming.ended);
        calls.dispose();
      });
    });

    test('answered: shows the connection for a beat and then hands back', () {
      fakeAsync((async) {
        setUpController(async);
        stack.register(_other('dashboard', ActivityPriority.dashboard));
        calls.handle(_event(CallState.incoming));

        calls.handle(_event(CallState.connected));
        expect(callPill()!.autoDismissAfter, CallTiming.answered);
        async.elapse(CallTiming.answered + const Duration(milliseconds: 50));
        expect(stack.top!.id, 'dashboard');

        // The call carrying on, or moving to "in a call", does not bring it back.
        calls.handle(_event(CallState.inCall));
        expect(stack.top!.id, 'dashboard');
        calls.dispose();
      });
    });

    test('a second call rings over the first; when it ends the first comes back', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.incoming, id: 'a', title: 'Aarav Mehta'));
        calls.handle(_event(CallState.incoming, id: 'b', title: 'Priya Kapoor'));
        expect(calls.displayedCallId, 'b');

        calls.handle(_event(CallState.missed, id: 'b', title: 'Priya Kapoor'));
        async.elapse(CallTiming.missed + const Duration(milliseconds: 50));
        // The first is still ringing: it is back on the surface.
        expect(calls.displayedCallId, 'a');
        expect(callPill()!.autoDismissAfter, isNull);
        calls.dispose();
      });
    });
  });

  group('calling out, waiting to be let in, and joining', () {
    test('show for five seconds, above everything, then hand back', () {
      for (final state in [CallState.outgoing, CallState.waiting, CallState.inCall]) {
        fakeAsync((async) {
          setUpController(async);
          stack
            ..register(_other('dashboard', ActivityPriority.dashboard))
            ..register(_other('timer-ringing', ActivityPriority.ringingEvent));

          calls.handle(_event(state));
          expect(stack.top!.id, callActivityId, reason: '$state');
          expect(callPill()!.autoDismissAfter, CallTiming.window, reason: '$state');
          expect(callPill()!.holdsExpanded, isFalse);

          async.elapse(const Duration(seconds: 4));
          expect(stack.top!.id, callActivityId);
          async.elapse(const Duration(seconds: 1, milliseconds: 50));
          expect(stack.top!.id, 'timer-ringing', reason: '$state');
          calls.dispose();
        });
      }
    });

    test('the same state repeated is an update, not a new arrival', () {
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
        calls.handle(_event(CallState.waiting));
        async.elapse(const Duration(seconds: 4));
        // The shell re-registers the top pill when the view changes.
        stack.register(callPill()!);
        async.elapse(const Duration(seconds: 3));
        expect(callPill(), isNotNull, reason: 'the reset gave it another full five seconds');

        calls.handle(_event(CallState.waiting, title: 'Product Review'));
        // Two seconds were left on the restarted clock.
        expect(callPill()!.autoDismissAfter!, lessThan(const Duration(milliseconds: 2100)));
        calls.dispose();
      });
    });

    test('admitted from the waiting room starts a fresh five seconds', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.waiting, title: 'Product Review', app: 'Google Meet'));
        async.elapse(const Duration(seconds: 4));
        calls.handle(_event(CallState.connected, title: 'Product Review', app: 'Google Meet'));
        expect(callPill()!.autoDismissAfter, CallTiming.window);

        // Connected → in a call is one stretch: no new window.
        async.elapse(const Duration(seconds: 2));
        calls.handle(_event(CallState.inCall, title: 'Product Review', app: 'Google Meet'));
        expect(callPill()!.autoDismissAfter!, lessThan(const Duration(milliseconds: 3100)));
        calls.dispose();
      });
    });

    test('are held back while a call is ringing', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.incoming, id: 'ring'));
        calls.handle(_event(CallState.inCall, id: 'other', title: 'Standup', app: 'Discord'));
        expect(calls.displayedCallId, 'ring');
        expect(callPill()!.autoDismissAfter, isNull);
        calls.dispose();
      });
    });

    test('the call ending while its pill is up gives a brief ended beat; after it handed back, nothing', () {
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

        // A second call: joined, handed back after five seconds, ends much later.
        calls.handle(_event(CallState.inCall, id: 'b'));
        async.elapse(const Duration(seconds: 6));
        calls.handle(_event(CallState.ended, id: 'b'));
        expect(stack.top!.id, 'dashboard');
        calls.dispose();
      });
    });

    test('Open dismisses a brief pill but never an incoming ring', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.inCall));
        final window = callPill()!;
        expect(window, isNotNull);
        calls.press(_event(CallState.inCall), CallAction.open);
        async.flushMicrotasks();
        expect(performed.last, ('a', CallAction.open));
        expect(callPill(), isNull);

        calls.handle(_event(CallState.incoming, id: 'ring'));
        calls.press(_event(CallState.incoming, id: 'ring'), CallAction.open);
        async.flushMicrotasks();
        expect(callPill(), isNotNull);
        calls.dispose();
      });
    });
  });

  group('the pill surface', () {
    test('missed and declined paint the pill like a ringing timer; the rest stay black', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.incoming));
        expect(callPill()!.surface, isNull);
        calls.handle(_event(CallState.missed));
        expect(callPill()!.surface!.background, CallColors.missedSurface);
        expect(callPill()!.surface!.edge, CallColors.missedEdge);
        calls.dispose();
      });
    });

    test('the countdown cue is on for the five-second pills and off for the beats', () {
      fakeAsync((async) {
        setUpController(async);
        calls.handle(_event(CallState.outgoing));
        expect(callPill()!.holdCue, isTrue);
        calls.handle(_event(CallState.incoming, id: 'b'));
        expect(callPill()!.holdCue, isFalse);
        calls.dispose();
      });
    });
  });

  group('CallEvent.fromMap', () {
    test('reads what native sends and fills in the defaults', () {
      final e = CallEvent.fromMap({
        'id': 'zoom:1',
        'state': 'waiting',
        'appName': 'Zoom',
        'appId': 'us.zoom.xos',
        'title': '  Product Review ',
        'video': true,
        'connectedAtMs': 1000,
        'actions': ['open', 'leave', 'bogus'],
      })!;
      expect(e.state, CallState.waiting);
      expect(e.title, 'Product Review');
      expect(e.isVideo, isTrue);
      expect(e.connectedAt, DateTime.fromMillisecondsSinceEpoch(1000));
      expect(e.actions, {CallAction.open, CallAction.leave});

      final bare = CallEvent.fromMap({'id': 'x', 'state': 'incoming', 'appName': 'FaceTime'})!;
      expect(bare.title, isNull);
      expect(bare.actions, {CallAction.open});
    });

    test('ignores anything that is not a call', () {
      expect(CallEvent.fromMap('nope'), isNull);
      expect(CallEvent.fromMap({'id': 'x', 'state': 'dancing', 'appName': 'Zoom'}), isNull);
      expect(CallEvent.fromMap({'state': 'incoming', 'appName': 'Zoom'}), isNull);
    });
  });
}
