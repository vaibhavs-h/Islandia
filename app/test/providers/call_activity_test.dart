import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/call_activity.dart';
import 'package:islandia/providers/call_provider.dart';
import 'package:islandia/providers/dashboard_tokens.dart';

CallEvent _event(
  CallState state, {
  String id = 'a',
  String? title = 'Aarav Mehta',
  String app = 'FaceTime',
  bool video = false,
  DateTime? connectedAt,
  Set<CallAction> actions = const {CallAction.open},
}) => CallEvent(
  id: id,
  state: state,
  appName: app,
  title: title,
  isVideo: video,
  connectedAt: connectedAt,
  actions: actions,
);

void main() {
  late List<(CallEvent, CallAction)> pressed;

  Future<void> pump(
    WidgetTester tester,
    CallEvent event, {
    required bool expanded,
    Duration? length,
    bool reduceMotion = false,
  }) async {
    final activity = buildCallActivity(event, length: length, onAction: (e, a) => pressed.add((e, a)));
    final size = expanded ? const Size(360, 136) : const Size(253, 41);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Material(
            color: Colors.black,
            child: Center(
              child: SizedBox(
                key: const ValueKey('pill'),
                width: size.width,
                height: size.height,
                child: Builder(
                  builder: (context) => expanded
                      ? activity.expandedBuilder(context, LifecycleState.expanded)
                      : activity.collapsedBuilder(context, LifecycleState.collapsed),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Tears the tree down so the pill's own timers and loops are disposed.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
  }

  setUp(() => pressed = []);

  group('every state fits both views, with every kind of missing data', () {
    final datas = <String, ({String? title, String app})>{
      'name and app': (title: 'Aarav Mehta', app: 'FaceTime'),
      'app only': (title: null, app: 'Zoom'),
      'nothing known': (title: null, app: ''),
      'a very long name': (title: 'Quarterly Engineering Architecture Review With Everyone', app: 'Microsoft Teams'),
    };
    for (final state in CallState.values) {
      for (final entry in datas.entries) {
        for (final expanded in [false, true]) {
          testWidgets('${state.name} / ${entry.key} / ${expanded ? 'expanded' : 'collapsed'}', (tester) async {
            final event = _event(
              state,
              title: entry.value.title,
              app: entry.value.app,
              connectedAt: DateTime.now().subtract(const Duration(minutes: 14, seconds: 28)),
              actions: const {CallAction.open, CallAction.accept, CallAction.decline, CallAction.leave},
            );
            await pump(tester, event, expanded: expanded, length: const Duration(minutes: 14, seconds: 28));
            await tester.pump(const Duration(milliseconds: 400));
            expect(tester.takeException(), isNull);
            await close(tester);
          });
        }
      }
    }
  });

  group('what it says', () {
    testWidgets('an incoming call shows who, and the buttons the source allows', (tester) async {
      await pump(
        tester,
        _event(CallState.incoming, actions: const {CallAction.open, CallAction.accept, CallAction.decline}),
        expanded: true,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Aarav Mehta'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Open'), findsNothing);
      await tester.tap(find.text('Accept'));
      expect(pressed.single.$2, CallAction.accept);
      await close(tester);
    });

    testWidgets('with only Open available there is one full-width Open button', (tester) async {
      await pump(tester, _event(CallState.incoming), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Accept'), findsNothing);
      final button = tester.getSize(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
      expect(button.width, 320, reason: 'the whole width of the 348 pt card minus its 14 pt padding');
      expect(button.height, 34);
      await tester.tap(find.text('Open'));
      expect(pressed.single.$2, CallAction.open);
      await close(tester);
    });

    testWidgets('a video call offers Accept Video', (tester) async {
      await pump(
        tester,
        _event(
          CallState.incoming,
          video: true,
          actions: const {CallAction.open, CallAction.accept, CallAction.decline},
        ),
        expanded: true,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Accept Video'), findsOneWidget);
      await close(tester);
    });

    testWidgets('in a call the second button is Leave, when the app allows it', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Q4 Planning',
          app: 'Microsoft Teams',
          video: true,
          actions: const {CallAction.open, CallAction.leave},
        ),
        expanded: true,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the fallbacks: app only, and nothing known', (tester) async {
      await pump(tester, _event(CallState.incoming, title: null, app: 'Zoom'), expanded: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Zoom · Incoming call'), findsOneWidget);

      await pump(tester, _event(CallState.inCall, title: null, app: ''), expanded: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Call in progress'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a person without a photo gets their initials', (tester) async {
      await pump(tester, _event(CallState.incoming, title: 'Priya Kapoor', app: 'WhatsApp'), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('PK'), findsOneWidget);
      await close(tester);
    });

    testWidgets('calling shows the status, waiting says what it is waiting for', (tester) async {
      await pump(tester, _event(CallState.outgoing, title: 'Rohan Sharma', app: 'Slack'), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Calling'), findsWidgets);

      await pump(tester, _event(CallState.waiting, title: 'Product Review', app: 'Google Meet'), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Waiting for host to admit you'), findsOneWidget);
      await close(tester);
    });

    testWidgets('connected: the check first, then the running length', (tester) async {
      await pump(
        tester,
        _event(CallState.connected, title: 'Product Review', app: 'Google Meet', connectedAt: DateTime.now()),
        expanded: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Connected'), findsOneWidget);

      // The same call a little later: past the beat, it just counts.
      await pump(
        tester,
        _event(
          CallState.connected,
          title: 'Product Review',
          app: 'Google Meet',
          connectedAt: DateTime.now().subtract(const Duration(seconds: 75)),
        ),
        expanded: false,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Connected'), findsNothing);
      expect(find.text('01:15'), findsOneWidget);
      await close(tester);
    });

    testWidgets('in a call, the length is shown', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Frontend Standup',
          app: 'Discord',
          connectedAt: DateTime.now().subtract(const Duration(minutes: 14, seconds: 28)),
        ),
        expanded: false,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('14:28'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the ended, missed and declined beats have no buttons', (tester) async {
      await pump(tester, _event(CallState.ended), expanded: true, length: const Duration(minutes: 14, seconds: 28));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Call ended'), findsOneWidget);
      expect(find.textContaining('14:28'), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      await pump(tester, _event(CallState.missed, title: 'Priya Kapoor', app: 'WhatsApp'), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Missed call'), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      await pump(tester, _event(CallState.declined, title: 'Priya Kapoor', app: 'WhatsApp'), expanded: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Declined'), findsOneWidget);
      await close(tester);
    });
  });

  group('the designs\' rules', () {
    testWidgets('every call in progress or waiting is the full 360 x 136 two-row card with a button row', (
      tester,
    ) async {
      for (final state in [CallState.waiting, CallState.connected, CallState.inCall]) {
        await pump(
          tester,
          _event(
            state,
            title: 'Product Review',
            app: 'Google Meet',
            connectedAt: DateTime.now().subtract(const Duration(seconds: 90)),
          ),
          expanded: true,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Open'), findsOneWidget, reason: state.name);
        final open = tester.getRect(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
        expect(open.width, 320, reason: '${state.name}: Open spans the card');
      }
      await close(tester);
    });

    testWidgets('a call in progress with Leave splits the row in two equal 156 pt buttons', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Q4 Planning',
          app: 'Microsoft Teams',
          video: true,
          connectedAt: DateTime.now().subtract(const Duration(minutes: 8)),
          actions: const {CallAction.open, CallAction.leave},
        ),
        expanded: true,
      );
      await tester.pump(const Duration(milliseconds: 400));
      final open = tester.getRect(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
      final leave = tester.getRect(find.ancestor(of: find.text('Leave'), matching: find.byType(AnimatedContainer)));
      expect(open.width, 156);
      expect(leave.width, 156);
      await close(tester);
    });

    testWidgets('the subtitle never carries an icon and is grey; only Connected and Missed are coloured', (
      tester,
    ) async {
      await pump(tester, _event(CallState.incoming), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('FaceTime Audio'), findsOneWidget);
      expect(find.text('Incoming call'), findsOneWidget);
      final status = tester.widget<Text>(find.text('Incoming call'));
      expect(status.style!.color, const Color(0xFFA1A1AA));
      await close(tester);
    });

    testWidgets('FaceTime and Slack are named the way the designs name them', (tester) async {
      await pump(tester, _event(CallState.incoming, video: true), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('FaceTime Video'), findsOneWidget);
      await pump(tester, _event(CallState.outgoing, title: 'Rohan Sharma', app: 'Slack'), expanded: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Slack Huddle'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the right-hand glyph of a ringing pill is always inside a 26 pt disc', (tester) async {
      final disc = find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        return d is BoxDecoration && d.shape == BoxShape.circle && d.color == DashColors.control;
      });
      for (final video in [false, true]) {
        await pump(tester, _event(CallState.incoming, video: video), expanded: false);
        await tester.pump(const Duration(milliseconds: 400));
        expect(disc, findsOneWidget, reason: video ? 'video' : 'voice');
        expect(tester.getSize(disc), const Size(26, 26));
      }
      await close(tester);
    });

    testWidgets('the content of a collapsed pill is centred in its 41 pt, not hugging the top', (tester) async {
      for (final state in [
        CallState.incoming,
        CallState.outgoing,
        CallState.waiting,
        CallState.inCall,
        CallState.missed,
      ]) {
        await pump(
          tester,
          _event(state, connectedAt: DateTime.now().subtract(const Duration(minutes: 2))),
          expanded: false,
        );
        await tester.pump(const Duration(milliseconds: 400));
        final pill = tester.getRect(find.byKey(const ValueKey('pill')));
        var text = tester.getRect(find.text('Aarav Mehta'));
        // Two-line pills (calling out, missed) centre the pair.
        for (final second in ['Calling', 'Missed']) {
          final f = find.textContaining(second);
          if (f.evaluate().isNotEmpty) text = text.expandToInclude(tester.getRect(f.first));
        }
        expect((text.center.dy - pill.center.dy).abs(), lessThan(3), reason: state.name);
      }
      await close(tester);
    });

    testWidgets('ended, missed and declined are centred in the pill, collapsed and expanded', (tester) async {
      for (final state in [CallState.ended, CallState.missed, CallState.declined]) {
        for (final expanded in [false, true]) {
          await pump(
            tester,
            _event(state, title: 'Priya Kapoor', app: 'WhatsApp'),
            expanded: expanded,
          );
          await tester.pump(const Duration(milliseconds: 400));
          final pill = tester.getRect(find.byKey(const ValueKey('pill')));
          var group = tester.getRect(find.text('Priya Kapoor'));
          for (final other in [
            find.textContaining('Missed'),
            find.textContaining('Declined'),
            find.textContaining('ended'),
          ]) {
            if (other.evaluate().isNotEmpty) group = group.expandToInclude(tester.getRect(other.first));
          }
          // the face is the leftmost thing in the group
          final face = tester.getRect(
            find
                .byWidgetPredicate(
                  (w) =>
                      w is Container &&
                      w.decoration is BoxDecoration &&
                      (w.decoration as BoxDecoration).shape == BoxShape.circle,
                )
                .first,
          );
          group = group.expandToInclude(face);
          expect(
            (group.center.dx - pill.center.dx).abs(),
            lessThan(4),
            reason: '${state.name} ${expanded ? 'expanded' : 'collapsed'}',
          );
          expect((group.center.dy - pill.center.dy).abs(), lessThan(4), reason: '${state.name} vertical');
        }
      }
      await close(tester);
    });

    test('the ring colour is the state\'s: green incoming, sky calling out, amber waiting', () {
      expect(CallCopy(_event(CallState.incoming, app: 'Zoom')).ringColor, CallColors.green);
      expect(CallCopy(_event(CallState.incoming, app: 'WhatsApp')).ringColor, CallColors.green);
      expect(CallCopy(_event(CallState.outgoing)).ringColor, CallColors.sky);
      expect(CallCopy(_event(CallState.waiting)).ringColor, CallColors.amber);
    });
  });

  group('accessibility', () {
    testWidgets('each state announces itself the way the spec words it', (tester) async {
      final handle = tester.ensureSemantics();
      final cases = <(CallEvent, String)>[
        (_event(CallState.incoming), 'Incoming voice call from Aarav Mehta on FaceTime'),
        (_event(CallState.outgoing, title: 'Rohan Sharma', app: 'Slack'), 'Calling Rohan Sharma on Slack'),
        (
          _event(CallState.waiting, title: 'Product Review', app: 'Google Meet'),
          'Product Review on Google Meet. Waiting for host to admit you',
        ),
        (
          _event(CallState.connected, title: 'Product Review', app: 'Google Meet'),
          'Connected to Product Review on Google Meet',
        ),
        (
          _event(CallState.inCall, title: 'Frontend Standup', app: 'Discord'),
          'In a voice call, Frontend Standup on Discord',
        ),
        (_event(CallState.inCall, title: null, app: ''), 'Call in progress'),
        (_event(CallState.missed, title: 'Priya Kapoor', app: 'WhatsApp'), 'Missed call from Priya Kapoor on WhatsApp'),
      ];
      for (final (event, label) in cases) {
        await pump(tester, event, expanded: false);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.bySemanticsLabel(RegExp(RegExp.escape(label))), findsOneWidget, reason: label);
      }
      await close(tester);
      handle.dispose();
    });
  });

  group('motion', () {
    testWidgets('a ringing call animates; a call in progress does not keep animating', (tester) async {
      await pump(tester, _event(CallState.incoming), expanded: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.hasRunningAnimations, isTrue, reason: 'the ripple loops while it rings');

      await pump(tester, _event(CallState.inCall, connectedAt: DateTime.now()), expanded: false);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.hasRunningAnimations, isFalse, reason: 'no always-on animation once it is not ringing');
      await close(tester);
    });

    testWidgets('waiting breathes, and stops when the call connects', (tester) async {
      await pump(tester, _event(CallState.waiting, title: 'Product Review', app: 'Google Meet'), expanded: true);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.hasRunningAnimations, isTrue);

      await pump(
        tester,
        _event(CallState.inCall, title: 'Product Review', app: 'Google Meet', connectedAt: DateTime.now()),
        expanded: true,
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.hasRunningAnimations, isFalse);
      await close(tester);
    });

    testWidgets('with reduce motion on nothing loops, even while ringing', (tester) async {
      await pump(tester, _event(CallState.incoming), expanded: true, reduceMotion: true);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('a different call replaces the first with a slide, and only the new one remains', (tester) async {
      await pump(tester, _event(CallState.incoming, id: 'a', title: 'Aarav Mehta'), expanded: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Aarav Mehta'), findsOneWidget);

      await pump(tester, _event(CallState.incoming, id: 'b', title: 'Priya Kapoor'), expanded: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Priya Kapoor'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Aarav Mehta'), findsNothing);
      expect(find.text('Priya Kapoor'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });
}
