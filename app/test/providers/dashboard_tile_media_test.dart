import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/dashboard_tasks.dart';
import 'package:islandia/providers/dashboard_tile_media.dart';
import 'package:islandia/providers/now_playing_provider.dart';

NowPlayingTask _task({
  String title = 'Blinding Lights',
  String? artist = 'The Weeknd',
  bool isPlaying = true,
  double? duration = 200,
}) => NowPlayingTask(
  startedAt: DateTime(2026, 1, 1),
  snapshot: NowPlayingSnapshot(
    bundleIdentifier: 'com.spotify.client',
    title: title,
    artist: artist,
    isPlaying: isPlaying,
    elapsedSeconds: 50,
    durationSeconds: duration,
    timestamp: DateTime.now(),
  ),
);

DashboardActions _actions(void Function() onInteraction) => DashboardActions(
  onInteraction: onInteraction,
  onTimerPause: (_) {},
  onTimerResume: (_) {},
  onTimerCancel: (_) {},
);

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Material(child: Center(child: child)),
  ),
);

void main() {
  final sent = <MethodCall>[];

  setUp(() {
    sent.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('islandia/now-playing/control'),
          (call) async {
            sent.add(call);
            return null;
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('islandia/now-playing/control'),
          null,
        );
  });

  for (final width in [348.0, 278.0]) {
    group('tile at $width', () {
      testWidgets(
        'lays out at exactly width x 40 with title and three buttons',
        (tester) async {
          final handle = tester.ensureSemantics();
          await _pump(
            tester,
            nowPlayingTile(
              _task(),
              TileSize.secondary,
              width,
              DashboardActions.none,
            ),
          );

          expect(tester.takeException(), isNull);
          expect(tester.getSize(find.byType(SizedBox).first), Size(width, 40));
          expect(
            find.textContaining('Blinding Lights', findRichText: true),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Previous track'), findsOneWidget);
          expect(find.bySemanticsLabel('Pause'), findsOneWidget);
          expect(find.bySemanticsLabel('Next track'), findsOneWidget);
          handle.dispose();
        },
      );

      testWidgets('does not overflow with a 120-character title and artist', (
        tester,
      ) async {
        final long = List.filled(120, 'x').join();
        await _pump(
          tester,
          nowPlayingTile(
            _task(title: long, artist: long),
            TileSize.secondary,
            width,
            DashboardActions.none,
          ),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('does not overflow without an artist or duration', (
        tester,
      ) async {
        await _pump(
          tester,
          nowPlayingTile(
            _task(artist: null, duration: null),
            TileSize.secondary,
            width,
            DashboardActions.none,
          ),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('play/pause glyph follows isPlaying', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          nowPlayingTile(
            _task(isPlaying: true),
            TileSize.secondary,
            width,
            DashboardActions.none,
          ),
        );
        expect(find.byIcon(CupertinoIcons.pause_solid), findsOneWidget);
        expect(find.byIcon(CupertinoIcons.play_arrow_solid), findsNothing);
        expect(find.bySemanticsLabel('Pause'), findsOneWidget);

        await _pump(
          tester,
          nowPlayingTile(
            _task(isPlaying: false),
            TileSize.secondary,
            width,
            DashboardActions.none,
          ),
        );
        expect(find.byIcon(CupertinoIcons.play_arrow_solid), findsOneWidget);
        expect(find.byIcon(CupertinoIcons.pause_solid), findsNothing);
        expect(find.bySemanticsLabel('Play'), findsOneWidget);
        handle.dispose();
      });

      testWidgets(
        'tapping each control sends its command and reports an interaction',
        (tester) async {
          var interactions = 0;
          await _pump(
            tester,
            nowPlayingTile(
              _task(),
              TileSize.secondary,
              width,
              _actions(() => interactions++),
            ),
          );

          await tester.tap(find.byIcon(CupertinoIcons.backward_fill));
          await tester.tap(find.byIcon(CupertinoIcons.pause_solid));
          await tester.tap(find.byIcon(CupertinoIcons.forward_fill));
          await tester.pump();

          expect(interactions, 3);
          expect(sent.map((c) => c.arguments), [
            NowPlayingProvider.commandPreviousTrack,
            NowPlayingProvider.commandTogglePlayPause,
            NowPlayingProvider.commandNextTrack,
          ]);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('tapping the body does nothing by itself: the deck opens the card', (tester) async {
        var interactions = 0;
        await _pump(
          tester,
          nowPlayingTile(_task(), TileSize.secondary, width, _actions(() => interactions++)),
        );

        await tester.tapAt(tester.getTopLeft(find.byType(SizedBox).first) + const Offset(14, 17));
        await tester.pump();

        expect(interactions, 0);
        expect(sent, isEmpty);
      });

      testWidgets('places artwork, buttons and the progress line on the design grid', (tester) async {
        await _pump(
          tester,
          Center(child: nowPlayingTile(_task(), TileSize.secondary, width, DashboardActions.none)),
        );
        final row = tester.getRect(find.byType(SizedBox).first);
        final prev = tester.getRect(find.byIcon(CupertinoIcons.backward_fill));
        final play = tester.getRect(find.byIcon(CupertinoIcons.pause_solid));
        final next = tester.getRect(find.byIcon(CupertinoIcons.forward_fill));
        // The three buttons are 28 px slots, right-aligned and in order.
        expect(next.center.dx - play.center.dx, 28);
        expect(play.center.dx - prev.center.dx, 28);
        expect(row.right - next.center.dx, 11 + 14, reason: 'ends 11 from the edge, the column a download\'s Cancel button uses');
        // Progress: 2 px tall, from under the text (46 in) to 12 from the right, 3 px above the bottom edge.
        final track = tester.getRect(find.byKey(const ValueKey('now-playing-progress')));
        expect(track.height, 2);
        expect(track.left - row.left, 46);
        expect(row.right - track.right, 12);
        expect(row.bottom - track.bottom, 3);
        // The title text stops before the first button.
        final text = tester.getRect(find.textContaining('Blinding Lights', findRichText: true));
        expect(text.left - row.left, 46, reason: 'the column a download\'s name starts in');
        expect(text.right, lessThanOrEqualTo(prev.left));
      });

      testWidgets('survives a missing platform handler', (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('islandia/now-playing/control'),
              null,
            );
        var interactions = 0;
        await _pump(
          tester,
          nowPlayingTile(
            _task(),
            TileSize.secondary,
            width,
            _actions(() => interactions++),
          ),
        );
        await tester.tap(find.byIcon(CupertinoIcons.forward_fill));
        await tester.pump();
        expect(interactions, 1);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('larger tile sizes render without crashing', (tester) async {
    for (final size in [TileSize.full, TileSize.primary]) {
      await _pump(
        tester,
        nowPlayingTile(_task(), size, 348, DashboardActions.none),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SizedBox).first),
        Size(348, size.height),
      );
    }
  });

  testWidgets('the progress fill takes the accent color and defaults to white 55%', (tester) async {
    Color fillOf() {
      final track = find.byKey(const ValueKey('now-playing-progress'));
      final fill = find.descendant(of: track, matching: find.byType(DecoratedBox)).last;
      final box = tester.widget<DecoratedBox>(fill).decoration as BoxDecoration;
      return box.color!;
    }

    await _pump(tester, nowPlayingTile(_task(), TileSize.secondary, 348, DashboardActions.none));
    expect(fillOf(), const Color(0x8CFFFFFF));
    // 50 s of 200 s has elapsed, so the fill is a quarter of the 290 px track (it starts under the text, 46 in).
    final fill = find.descendant(
      of: find.byKey(const ValueKey('now-playing-progress')),
      matching: find.byType(FractionallySizedBox),
    );
    expect(tester.getSize(fill).width, closeTo(290 / 4, 3));

    await _pump(
      tester,
      nowPlayingTile(_task(), TileSize.secondary, 348, DashboardActions.none, accentColor: const Color(0xFFFF2D55)),
    );
    expect(fillOf(), const Color(0xFFFF2D55));
  });

  group('chip', () {
    Finder chip() => find.byType(Semantics).first;

    testWidgets('wide chip is 40x24', (tester) async {
      await _pump(tester, nowPlayingChip(_task(), wide: true));
      expect(tester.getSize(find.byType(SizedBox).first), const Size(40, 24));
      expect(tester.takeException(), isNull);
      expect(chip(), findsOneWidget);
    });

    // The bars are the 2.6 pt wide containers in the chip.
    List<double> barHeights(WidgetTester tester) => [
      for (final box in tester.widgetList<Container>(find.byType(Container)))
        if (box.constraints?.maxWidth == 2.6) box.constraints!.maxHeight,
    ];

    testWidgets('while playing the three bars rise and fall', (tester) async {
      await _pump(tester, nowPlayingChip(_task(), wide: true));
      await tester.pump(const Duration(milliseconds: 150));
      final first = barHeights(tester);
      expect(first, hasLength(3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(barHeights(tester), isNot(first));
    });

    testWidgets('with Reduce Motion the bars stand still', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Material(child: Center(child: nowPlayingChip(_task(), wide: true))),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      final first = barHeights(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(first, hasLength(3));
      expect(barHeights(tester), first);
    });

    testWidgets('narrow chip is 26x24', (tester) async {
      await _pump(tester, nowPlayingChip(_task(), wide: false));
      expect(tester.getSize(find.byType(SizedBox).first), const Size(26, 24));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'wide chip shows a static pause glyph when paused and has a label',
      (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          nowPlayingChip(_task(isPlaying: false), wide: true),
        );
        expect(find.byIcon(CupertinoIcons.pause_solid), findsOneWidget);
        expect(
          find.bySemanticsLabel('Now playing: Blinding Lights'),
          findsOneWidget,
        );
        handle.dispose();
      },
    );
  });

  group('roomy row (music alone, or beside the queue pager)', () {
    Widget stackedRow() => TileCorners(
      stackedMedia: true,
      child: nowPlayingTile(_task(), TileSize.secondary, 348, _actions(() {})),
    );

    testWidgets('has a 34 px artwork and the artist on its own line', (tester) async {
      await _pump(tester, stackedRow());
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(find.text('The Weeknd'), findsOneWidget, reason: 'the artist is its own line, not "Title · Artist"');
      final art = tester.getSize(find.byType(ClipRRect).first);
      expect(art.width, 34);
      expect(tester.getTopLeft(find.text('The Weeknd')).dy, greaterThan(tester.getTopLeft(find.text('Blinding Lights')).dy));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the progress line starts under the text, not under the artwork', (tester) async {
      await _pump(tester, stackedRow());
      final line = tester.getTopLeft(find.byKey(const ValueKey('now-playing-progress')));
      final text = tester.getTopLeft(find.text('Blinding Lights'));
      expect(line.dx, closeTo(text.dx, 1.5));
    });

    testWidgets('the default (beside one other task) stays one line with the small artwork', (tester) async {
      await _pump(tester, nowPlayingTile(_task(), TileSize.secondary, 348, _actions(() {})));
      expect(find.text('The Weeknd'), findsNothing, reason: 'the artist is part of the single-line text');
      expect(tester.takeException(), isNull);
    });
  });
}
