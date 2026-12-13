import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/call_activity.dart';
import 'package:islandia/providers/call_layouts.dart';
import 'package:islandia/providers/call_pill_controller.dart';
import 'package:islandia/providers/call_pill_parts.dart';
import 'package:islandia/providers/call_pill_tokens.dart';
import 'package:islandia/providers/call_provider.dart';

CallEvent _event(
  CallState state, {
  String id = 'a',
  String? title = 'Aarav Mehta',
  String app = 'FaceTime',
  bool video = false,
  DateTime? connectedAt,
}) => CallEvent(id: id, state: state, appName: app, title: title, isVideo: video, connectedAt: connectedAt);

void main() {
  late List<(CallEvent, CallAction)> pressed;

  Future<void> pump(
    WidgetTester tester,
    CallEvent event, {
    required bool expanded,
    Duration? length,
    bool reduceMotion = false,
  }) async {
    final activity = buildCallActivity(
      event,
      window: CallTiming.window,
      length: length,
      onAction: (e, a) => pressed.add((e, a)),
    );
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

  Future<void> arrive(WidgetTester tester) => tester.pump(const Duration(milliseconds: 500));

  setUp(() => pressed = []);

  group('both states fit both views, with every kind of missing data', () {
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
              video: true,
              connectedAt: DateTime.now().subtract(const Duration(minutes: 14, seconds: 28)),
            );
            await pump(tester, event, expanded: expanded, length: const Duration(minutes: 14, seconds: 28));
            await arrive(tester);
            expect(tester.takeException(), isNull);
            await close(tester);
          });
        }
      }
    }
  });

  group('what the joined pill says', () {
    testWidgets('a titled call: its title, "<app> · Voice", the length, and the Open capsule', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Product Review',
          app: 'Google Meet',
          connectedAt: DateTime.now().subtract(const Duration(seconds: 75)),
        ),
        expanded: true,
      );
      await arrive(tester);
      expect(find.text('Product Review'), findsOneWidget);
      expect(find.text('Google Meet · Voice'), findsOneWidget);
      expect(find.text('01:15'), findsOneWidget);
      expect(find.byType(LiveDot), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.textContaining('Leave'), findsNothing);
      final capsule = tester.getSize(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
      expect(capsule.height, closeTo(CallLayouts.openSize.height, 0.01));
      await tester.tap(find.text('Open'));
      expect(pressed.single.$2, CallAction.open);
      await close(tester);
    });

    testWidgets('a video call says Video and carries a camera glyph after it', (tester) async {
      // Discord's own mark is a headset, so a camera glyph can only be the video cue.
      await pump(tester, _event(CallState.inCall, title: 'Standup', app: 'Discord', video: true), expanded: true);
      await arrive(tester);
      expect(find.text('Discord · Video'), findsOneWidget);
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);

      await pump(tester, _event(CallState.inCall, title: 'Standup', app: 'Discord'), expanded: true);
      await arrive(tester);
      expect(find.text('Discord · Voice'), findsOneWidget);
      expect(find.byIcon(Icons.videocam_rounded), findsNothing);
      await close(tester);
    });

    testWidgets('no title (Discord): the app is the title and the subtitle says Voice · Live', (tester) async {
      await pump(tester, _event(CallState.inCall, title: null, app: 'Discord'), expanded: true);
      await arrive(tester);
      expect(find.text('Discord'), findsOneWidget);
      expect(find.text('Voice · Live'), findsOneWidget);

      await pump(tester, _event(CallState.inCall, title: null, app: 'Discord', video: true), expanded: true);
      await arrive(tester);
      expect(find.text('Video · Live'), findsOneWidget);
      await close(tester);
    });

    testWidgets('nothing known: "Call in progress", "Active call · Voice"', (tester) async {
      await pump(tester, _event(CallState.inCall, title: null, app: ''), expanded: true);
      await arrive(tester);
      expect(find.text('Call in progress'), findsOneWidget);
      expect(find.text('Active call · Voice'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a long title ends in an ellipsis and the card keeps its size', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Quarterly Engineering Architecture Review With Everyone',
          app: 'Microsoft Teams',
        ),
        expanded: true,
      );
      await arrive(tester);
      final title = tester.widget<Text>(find.text('Quarterly Engineering Architecture Review With Everyone'));
      expect(title.overflow, TextOverflow.ellipsis);
      expect(title.maxLines, 1);
      expect(tester.getSize(find.byKey(const ValueKey('pill'))), const Size(360, 136));
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('collapsed: mark, name, the live dot and the running length', (tester) async {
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
      await arrive(tester);
      expect(find.text('Frontend Standup'), findsOneWidget);
      expect(find.text('14:28'), findsOneWidget);
      expect(find.byType(LiveDot), findsOneWidget);
      expect(find.byType(CallMarkSquircle), findsOneWidget);
      expect(find.text('Open'), findsNothing, reason: 'the collapsed pill has no button');

      await pump(tester, _event(CallState.inCall, title: null, app: 'Zoom'), expanded: false);
      await arrive(tester);
      expect(find.text('Zoom'), findsOneWidget);
      await pump(tester, _event(CallState.inCall, title: null, app: ''), expanded: false);
      await arrive(tester);
      expect(find.text('Call in progress'), findsOneWidget);
      await close(tester);
    });
  });

  group('what the ended pill says', () {
    testWidgets('expanded: dimmed card, "<app> · Call ended", the fixed length, a muted Ended, no Open', (
      tester,
    ) async {
      await pump(
        tester,
        _event(CallState.ended, title: 'uqt-bdrm-oyh', app: 'Google Meet'),
        expanded: true,
        length: const Duration(minutes: 5, seconds: 12),
      );
      await arrive(tester);
      expect(find.text('uqt-bdrm-oyh'), findsOneWidget);
      expect(find.text('Google Meet · Call ended'), findsOneWidget);
      expect(find.text('05:12'), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
      expect(find.byIcon(Icons.phone), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('Open'), findsNothing);
      expect(find.byType(LiveDot), findsNothing);
      final dim = tester.widget<Opacity>(
        find.ancestor(of: find.byType(CallMarkSquircle), matching: find.byType(Opacity)).first,
      );
      expect(dim.opacity, closeTo(0.72, 0.001), reason: 'the mark is dimmed');
      await close(tester);
    });

    testWidgets('the app-only and unknown subtitles', (tester) async {
      await pump(
        tester,
        _event(CallState.ended, title: null, app: 'Discord'),
        expanded: true,
        length: const Duration(minutes: 14, seconds: 28),
      );
      await arrive(tester);
      expect(find.text('Discord'), findsOneWidget);
      expect(find.text('Voice · Call ended'), findsOneWidget);
      expect(find.text('14:28'), findsOneWidget);

      await pump(tester, _event(CallState.ended, title: null, app: ''), expanded: true);
      await arrive(tester);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Call ended'), findsOneWidget);
      await close(tester);
    });

    testWidgets('collapsed: dimmed, the title, a handset and the length; no length known shows none', (tester) async {
      await pump(tester, _event(CallState.ended), expanded: false, length: const Duration(minutes: 14, seconds: 28));
      await arrive(tester);
      expect(find.text('Aarav Mehta'), findsOneWidget);
      expect(find.byIcon(Icons.phone), findsOneWidget);
      expect(find.text('14:28'), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      await pump(tester, _event(CallState.ended), expanded: false);
      await arrive(tester);
      expect(find.byIcon(Icons.phone), findsOneWidget);
      expect(find.textContaining(':'), findsNothing, reason: 'no length known');
      await close(tester);
    });

    testWidgets('nothing on it is red, and its length does not tick', (tester) async {
      await pump(tester, _event(CallState.ended), expanded: true, length: const Duration(minutes: 5, seconds: 12));
      await arrive(tester);
      for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
        final c = icon.color;
        if (c != null) expect(c.r > 0.75 && c.g < 0.45 && c.b < 0.45, isFalse, reason: 'an icon is red');
      }
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('05:12'), findsOneWidget, reason: 'fixed, not counting');
      expect(tester.hasRunningAnimations, isFalse);
      await close(tester);
    });
  });

  group('the designs\' rules', () {
    testWidgets('joined expanded: the mark top-left, the Open capsule bottom-right, a divider between', (tester) async {
      await pump(
        tester,
        _event(
          CallState.inCall,
          title: 'Product Review',
          app: 'Google Meet',
          connectedAt: DateTime.now().subtract(const Duration(seconds: 90)),
        ),
        expanded: true,
      );
      await arrive(tester);
      final pill = tester.getRect(find.byKey(const ValueKey('pill')));
      final mark = tester.getRect(find.byType(CallMarkSquircle));
      final layout = CallLayouts.joinedExpanded;
      expect(mark.size, layout.mark.size);
      expect(mark.left - pill.left, closeTo(CallPillTokens.pillMargin + layout.mark.left, 0.5));
      expect(mark.top - pill.top, closeTo(CallPillTokens.pillMargin + layout.mark.top, 0.5));

      final open = tester.getRect(find.ancestor(of: find.text('Open'), matching: find.byType(AnimatedContainer)));
      expect(
        pill.right - open.right,
        closeTo(CallPillTokens.pillMargin + CallLayouts.openRightInset, 1.5),
        reason: 'the capsule ends at the card padding',
      );
      final length = tester.getRect(find.text('01:30'));
      expect(length.left, lessThan(open.left));
      expect((length.center.dy - open.center.dy).abs(), lessThan(3), reason: 'same bottom row');

      final divider = tester.getRect(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == CallPillTokens.cardDivider),
      );
      expect(divider.top, greaterThan(mark.bottom));
      expect(divider.bottom, lessThan(open.top));
      await close(tester);
    });

    testWidgets('the subtitle is grey', (tester) async {
      await pump(tester, _event(CallState.inCall), expanded: true);
      await arrive(tester);
      final subtitle = tester.widget<Text>(find.text('FaceTime · Voice'));
      expect(subtitle.style!.color, const Color(0xFFA1A1AA));
      expect(subtitle.style!.fontSize, CallLayouts.subtitleSize);
      await close(tester);
    });

    testWidgets('the content of a collapsed pill is centred in its 41 pt, not hugging the top', (tester) async {
      await pump(
        tester,
        _event(CallState.inCall, connectedAt: DateTime.now().subtract(const Duration(minutes: 2))),
        expanded: false,
      );
      await arrive(tester);
      final pill = tester.getRect(find.byKey(const ValueKey('pill')));
      final text = tester.getRect(find.text('Aarav Mehta'));
      expect((text.center.dy - pill.center.dy).abs(), lessThan(3));
      await close(tester);
    });
  });

  group('accessibility', () {
    testWidgets('each state announces itself the way the spec words it', (tester) async {
      final handle = tester.ensureSemantics();
      final cases = <(CallEvent, String, Duration?)>[
        (
          _event(CallState.inCall, title: 'Frontend Standup', app: 'Discord'),
          'In a voice call, Frontend Standup on Discord',
          null,
        ),
        (
          _event(CallState.inCall, title: 'Q4 Planning', app: 'Microsoft Teams', video: true),
          'In a video call, Q4 Planning on Microsoft Teams',
          null,
        ),
        (_event(CallState.inCall, title: null, app: ''), 'Call in progress', null),
        (_event(CallState.ended), 'Call ended, 14:28', const Duration(minutes: 14, seconds: 28)),
        (_event(CallState.ended), 'Call ended.', null),
      ];
      for (final (event, label, length) in cases) {
        await pump(tester, event, expanded: false, length: length);
        await arrive(tester);
        expect(find.bySemanticsLabel(RegExp(RegExp.escape(label))), findsOneWidget, reason: label);
      }
      await close(tester);
      handle.dispose();
    });
  });

  group('motion', () {
    testWidgets('the ended pill settles: nothing keeps animating once it has arrived', (tester) async {
      await pump(tester, _event(CallState.ended), expanded: true, length: const Duration(minutes: 1));
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.hasRunningAnimations, isFalse);
      await close(tester);
    });

    testWidgets('a call in progress keeps one thing moving: the breathing live dot', (tester) async {
      await pump(tester, _event(CallState.inCall, connectedAt: DateTime.now()), expanded: true);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.descendant(of: find.byType(LiveDot), matching: find.byType(FadeTransition)), findsOneWidget);
      await close(tester);
    });

    testWidgets('the arrival staggers: the mark first, the Open capsule last', (tester) async {
      await pump(tester, _event(CallState.inCall, connectedAt: DateTime.now()), expanded: true);
      await tester.pump(const Duration(milliseconds: 90));
      double opacityOf(Finder f) {
        final o = find.ancestor(of: f, matching: find.byType(Opacity));
        return o.evaluate().map((e) => (e.widget as Opacity).opacity).reduce((a, b) => a < b ? a : b);
      }

      final mark = opacityOf(find.byType(CallMarkSquircle));
      final open = opacityOf(find.text('Open'));
      expect(mark, greaterThan(open), reason: 'at 90 ms the mark is further along than the button');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Open'), findsOneWidget);
      await close(tester);
    });

    testWidgets('the divider draws in from the left while the card arrives', (tester) async {
      await pump(tester, _event(CallState.inCall, connectedAt: DateTime.now()), expanded: true);
      double? scaleX() {
        final t = find.byWidgetPredicate((w) => w is Transform && w.alignment == Alignment.centerLeft);
        if (t.evaluate().isEmpty) return null;
        return (t.evaluate().first.widget as Transform).transform.getMaxScaleOnAxis();
      }

      await tester.pump(const Duration(milliseconds: 100));
      final early = scaleX();
      await tester.pump(const Duration(milliseconds: 500));
      final late = scaleX();
      expect(early, isNotNull, reason: 'the divider is drawn by a left-anchored scale while arriving');
      expect(late == null || late >= (early ?? 0), isTrue, reason: 'it only grows (or is plain once settled)');
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('an ended pill that arrives fades its handset and "Ended" up, and they end fully visible', (
      tester,
    ) async {
      await pump(tester, _event(CallState.ended), expanded: true, length: const Duration(minutes: 5));
      await tester.pump(const Duration(milliseconds: 60));
      double minOpacityOf(Finder f) {
        final o = find.ancestor(of: f, matching: find.byType(Opacity));
        return o.evaluate().isEmpty
            ? 1.0
            : o.evaluate().map((e) => (e.widget as Opacity).opacity).reduce((a, b) => a < b ? a : b);
      }

      final early = minOpacityOf(find.text('Ended'));
      await tester.pump(const Duration(milliseconds: 700));
      expect(early, lessThan(1.0), reason: 'at 60 ms the label has not faded in yet');
      expect(find.text('Ended'), findsOneWidget);
      expect(find.byIcon(Icons.phone), findsOneWidget);
      expect(minOpacityOf(find.text('Ended')), closeTo(1.0, 0.001));
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('with reduce motion on, everything fades in together and the dot stands still', (tester) async {
      await pump(tester, _event(CallState.inCall, connectedAt: DateTime.now()), expanded: true, reduceMotion: true);
      await tester.pump(const Duration(milliseconds: 50));
      final marks = find.ancestor(of: find.byType(CallMarkSquircle), matching: find.byType(Opacity)).evaluate();
      final opens = find.ancestor(of: find.text('Open'), matching: find.byType(Opacity)).evaluate();
      expect((marks.first.widget as Opacity).opacity, closeTo((opens.first.widget as Opacity).opacity, 0.001));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('a different call replaces the first with a slide, and only the new one remains', (tester) async {
      await pump(tester, _event(CallState.inCall, id: 'a', title: 'Aarav Mehta'), expanded: false);
      await arrive(tester);
      expect(find.text('Aarav Mehta'), findsOneWidget);

      await pump(tester, _event(CallState.inCall, id: 'b', title: 'Priya Kapoor'), expanded: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Priya Kapoor'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Aarav Mehta'), findsNothing);
      expect(find.text('Priya Kapoor'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });
}
