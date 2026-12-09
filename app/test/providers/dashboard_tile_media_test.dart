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

  for (final width in [336.0, 268.0]) {
    group('tile at $width', () {
      testWidgets(
        'lays out at exactly width x 34 with title and three buttons',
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
          expect(tester.getSize(find.byType(SizedBox).first), Size(width, 34));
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

      testWidgets('tapping the body activates the source app', (tester) async {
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

        await tester.tapAt(
          tester.getTopLeft(find.byType(GestureDetector).first) +
              const Offset(14, 17),
        );
        await tester.pump();

        expect(interactions, 1);
        expect(sent.single.method, 'activateSourceApp');
        expect(sent.single.arguments, 'com.spotify.client');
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
        nowPlayingTile(_task(), size, 336, DashboardActions.none),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SizedBox).first),
        Size(336, size.height),
      );
    }
  });

  group('chip', () {
    Finder chip() => find.byType(Semantics).first;

    testWidgets('wide chip is 40x24', (tester) async {
      await _pump(tester, nowPlayingChip(_task(), wide: true));
      expect(tester.getSize(find.byType(SizedBox).first), const Size(40, 24));
      expect(tester.takeException(), isNull);
      expect(chip(), findsOneWidget);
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
}
