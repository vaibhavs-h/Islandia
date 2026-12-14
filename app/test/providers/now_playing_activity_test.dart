import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/engine/activity.dart';
import 'package:islandia/providers/audio_route_provider.dart';
import 'package:islandia/providers/now_playing_activity.dart';
import 'package:islandia/providers/now_playing_provider.dart';

void main() {
  testWidgets('expanded view does not overflow with a title, an artist, and a non-built-in audio route all shown', (
    tester,
  ) async {
    // The exact combination that overflowed: a browser tab with both a
    // real title/artist and audio routed to a Bluetooth device — three
    // stacked text lines plus artwork, progress, elapsed time, and
    // controls, all inside the one fixed 360x140 expanded box every
    // activity shares (see IslandShell._expandedSize).
    final snapshot = NowPlayingSnapshot(
      bundleIdentifier: 'com.google.Chrome',
      title: 'Flutter Course for Beginners – 37 Hour Complete Course',
      artist: 'freeCodeCamp.org',
      isPlaying: true,
      elapsedSeconds: 3,
      durationSeconds: 131961,
      timestamp: DateTime.now(),
    );
    const audioRoute = AudioRouteSnapshot(name: 'WH-CH520', isBuiltIn: false);

    final activity = buildNowPlayingActivity(snapshot, audioRoute: audioRoute, onControlPressed: () {});

    final boxKey = UniqueKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          // Material's child gets tight (fill-the-screen) constraints from
          // the default route — a SizedBox can't shrink below a tight
          // incoming constraint, so without Center here this would render
          // at the full test-surface size (800x600) and never actually
          // exercise the fixed 360x140 box every real activity is
          // rendered into (see IslandShell._sizedOverlay).
          child: Center(
            child: SizedBox(
              key: boxKey,
              width: 360,
              height: 140,
              child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded)),
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(boxKey)), const Size(360, 140));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the artwork sits at the card\'s top left (16, 14), 56 pt, clear of the controls', (tester) async {
    final snapshot = NowPlayingSnapshot(
      bundleIdentifier: 'com.google.Chrome',
      title: 'Flutter Course for Beginners – 37 Hour Complete Course',
      artist: 'freeCodeCamp.org',
      isPlaying: true,
      elapsedSeconds: 3,
      durationSeconds: 131961,
      timestamp: DateTime.now(),
    );
    const audioRoute = AudioRouteSnapshot(name: 'WH-CH520', isBuiltIn: false);
    final activity = buildNowPlayingActivity(snapshot, audioRoute: audioRoute, onControlPressed: () {});

    final boxKey = UniqueKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              key: boxKey,
              width: 360,
              height: 136,
              child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded)),
            ),
          ),
        ),
      ),
    );

    final box = tester.getRect(find.byKey(boxKey));
    final artwork = tester.getRect(find.byKey(const ValueKey('now-playing-artwork')));
    expect(artwork.left - box.left, closeTo(16, 0.5));
    expect(artwork.top - box.top, closeTo(14, 0.5));
    expect(artwork.size, const Size(56, 56));
    final play = tester.getRect(find.bySemanticsLabel('Pause'));
    expect(artwork.bottom, lessThanOrEqualTo(play.top), reason: 'the artwork never overlaps the controls row');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the controls are centered against the whole card, not just the column beside the artwork', (
    tester,
  ) async {
    final snapshot = NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: 'Baarishein',
      artist: 'Anuv Jain',
      isPlaying: true,
      elapsedSeconds: 22,
      durationSeconds: 207,
      timestamp: DateTime.now(),
    );
    final activity = buildNowPlayingActivity(snapshot, audioRoute: null, onControlPressed: () {});

    final boxKey = UniqueKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              key: boxKey,
              width: 360,
              height: 136,
              child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded)),
            ),
          ),
        ),
      ),
    );

    final boxRect = tester.getRect(find.byKey(boxKey));
    final previous = tester.getRect(find.bySemanticsLabel('Previous track'));
    final next = tester.getRect(find.bySemanticsLabel('Next track'));
    final controlsCenterX = (previous.left + next.right) / 2;

    expect(controlsCenterX, closeTo(boxRect.center.dx, 1.5));
    expect(tester.takeException(), isNull);
  });

  group('the collapsed pill\'s playing indicator', () {
    NowPlayingSnapshot snap({required bool playing}) => NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: 'Song',
      artist: 'Artist',
      isPlaying: playing,
      elapsedSeconds: 3,
      durationSeconds: 200,
      timestamp: DateTime.now(),
    );

    Future<void> pumpCollapsed(WidgetTester tester, bool playing) {
      final activity = buildNowPlayingActivity(snap(playing: playing), onControlPressed: () {});
      return tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 253,
              height: 41,
              child: Builder(builder: (context) => activity.collapsedBuilder(context, LifecycleState.collapsed)),
            ),
          ),
        ),
      );
    }

    // The four bars are the 2.5 pt wide containers.
    List<double> barHeights(WidgetTester tester) => [
      for (final box in tester.widgetList<Container>(find.byType(Container)))
        if (box.constraints?.maxWidth == 2.5) box.constraints!.maxHeight,
    ];

    testWidgets('playing shows four bars that rise and fall', (tester) async {
      await pumpCollapsed(tester, true);
      await tester.pump(const Duration(milliseconds: 200));
      final first = barHeights(tester);
      expect(first, hasLength(4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(barHeights(tester), isNot(first), reason: 'the bars are moving');
      expect(find.byIcon(Icons.play_arrow), findsNothing);
    });

    testWidgets('paused shows the play glyph and nothing keeps ticking', (tester) async {
      await pumpCollapsed(tester, false);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      expect(barHeights(tester), isEmpty);
    });

    testWidgets('with Reduce Motion the bars stand still', (tester) async {
      final activity = buildNowPlayingActivity(snap(playing: true), onControlPressed: () {});
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Material(
              child: SizedBox(
                width: 253,
                height: 41,
                child: Builder(builder: (context) => activity.collapsedBuilder(context, LifecycleState.collapsed)),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final first = barHeights(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(first, hasLength(4));
      expect(barHeights(tester), first);
    });
  });

  group('the redesigned expanded card', () {
    NowPlayingSnapshot snap({bool playing = true, double? duration = 207}) => NowPlayingSnapshot(
      bundleIdentifier: 'com.spotify.client',
      title: 'Baarishein',
      artist: 'Anuv Jain',
      isPlaying: playing,
      elapsedSeconds: 24,
      durationSeconds: duration,
      timestamp: DateTime.now(),
    );

    Future<void> pumpCard(
      WidgetTester tester,
      NowPlayingSnapshot snapshot, {
      AudioRouteSnapshot? route,
      VoidCallback? onPressed,
    }) {
      final activity = buildNowPlayingActivity(snapshot, audioRoute: route, onControlPressed: onPressed ?? () {});
      return tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 360,
                height: 136,
                child: Builder(builder: (context) => activity.expandedBuilder(context, LifecycleState.expanded)),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('times flank the progress track, and a stream with no length has no bar', (tester) async {
      await pumpCard(tester, snap());
      expect(find.text('00:24'), findsOneWidget);
      expect(find.text('03:27'), findsOneWidget);
      await pumpCard(tester, snap(duration: null));
      await tester.pump();
      expect(find.text('03:27'), findsNothing);
      // The transport row moves up to where the bar was.
      final play = tester.getRect(find.bySemanticsLabel('Pause'));
      expect(play.top, closeTo(88, 0.5));
    });

    testWidgets('paused: the artwork keeps its size but is tinted down, and the play glyph shows', (tester) async {
      await pumpCard(tester, snap(playing: false));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('now-playing-artwork'))), const Size(56, 56));
      expect(
        find.descendant(of: find.byKey(const ValueKey('now-playing-artwork')), matching: find.byType(ColorFiltered)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
    });

    testWidgets('playing: no colour filter on the artwork', (tester) async {
      await pumpCard(tester, snap());
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(of: find.byKey(const ValueKey('now-playing-artwork')), matching: find.byType(ColorFiltered)),
        findsNothing,
      );
    });

    testWidgets('the output button is a laptop for the built-in speakers and a named capsule otherwise', (
      tester,
    ) async {
      await pumpCard(tester, snap(), route: const AudioRouteSnapshot(name: 'MacBook Pro Speakers', isBuiltIn: true));
      expect(find.byIcon(Icons.laptop_mac_rounded), findsOneWidget);
      await pumpCard(tester, snap(), route: const AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false));
      await tester.pump();
      expect(find.text('AirPods Pro'), findsOneWidget);
      expect(find.byIcon(Icons.earbuds_rounded), findsOneWidget);
    });

    testWidgets('hovering the title fades an arrow in after it, and does not underline it', (tester) async {
      await pumpCard(tester, snap());
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-1, -1));
      double arrowOpacity() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: find.byIcon(Icons.north_east_rounded), matching: find.byType(AnimatedOpacity)).first,
          )
          .opacity;
      expect(arrowOpacity(), 0);
      await mouse.moveTo(tester.getCenter(find.text('Baarishein')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(arrowOpacity(), 1);
      expect(tester.widget<Text>(find.text('Baarishein')).style!.decoration, isNot(TextDecoration.underline));
    });

    group('the output picker', () {
      const channel = MethodChannel('islandia/audio-output/control');
      final selected = <int>[];
      List<Map<String, Object?>> devices = [];
      bool accept = true;

      setUp(() {
        selected.clear();
        accept = true;
        devices = [
          {'id': 1, 'name': 'MacBook Pro Speakers', 'isBuiltIn': true, 'isCurrent': true},
          {'id': 2, 'name': 'AirPods Pro', 'isBuiltIn': false, 'isCurrent': false},
          {'id': 3, 'name': 'Sony WH-CH520', 'isBuiltIn': false, 'isCurrent': false},
        ];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          if (call.method == 'list') return devices;
          if (call.method == 'select') {
            selected.add(call.arguments as int);
            return accept;
          }
          return null;
        });
      });

      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      });

      Future<void> open(WidgetTester tester, {AudioRouteSnapshot? route}) async {
        await pumpCard(
          tester,
          snap(),
          route: route ?? const AudioRouteSnapshot(name: 'MacBook Pro Speakers', isBuiltIn: true),
        );
        await tester.tap(find.byKey(const ValueKey('output-button')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300)); // the transition runs from its first frame
      }

      testWidgets('opens as a list with a check on the output in use, and Back closes it', (tester) async {
        await open(tester);
        expect(find.text('Audio Output'), findsOneWidget);
        expect(find.text('MacBook Pro Speakers'), findsOneWidget);
        expect(find.text('AirPods Pro'), findsOneWidget);
        expect(find.text('Sony WH-CH520'), findsOneWidget);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('picker-back')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Audio Output'), findsNothing);
        expect(find.text('Baarishein'), findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
      });

      testWidgets('picking a device shows Connecting…, then the check moves and it closes once the route changes', (
        tester,
      ) async {
        await open(tester);
        await tester.tap(find.text('AirPods Pro'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
        expect(selected, [2]);
        expect(find.text('Connecting…'), findsOneWidget);
        // The system reports the new route.
        await pumpCard(tester, snap(), route: const AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Connecting…'), findsNothing);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Audio Output'), findsNothing, reason: 'the picker has closed');
        await tester.pump(const Duration(seconds: 9));
      });

      testWidgets('a switch that never completes fails with a banner and Retry, which tries again', (tester) async {
        await open(tester);
        await tester.tap(find.text('Sony WH-CH520'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 4)); // past the 3 s it is given
        expect(find.text("Couldn't connect to Sony WH-CH520"), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('picker-retry')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
        expect(selected, [3, 3]);
        expect(find.text('Connecting…'), findsOneWidget);
        await tester.pump(const Duration(seconds: 12));
      });

      testWidgets('the system refusing it fails at once', (tester) async {
        accept = false;
        await open(tester);
        await tester.tap(find.text('AirPods Pro'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text("Couldn't connect to AirPods Pro"), findsOneWidget);
        await tester.pump(const Duration(seconds: 12));
      });

      testWidgets('with only one output it says there are no others', (tester) async {
        devices = [
          {'id': 1, 'name': 'MacBook Pro Speakers', 'isBuiltIn': true, 'isCurrent': true},
        ];
        await open(tester);
        expect(find.text('No other audio devices found'), findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
      });

      testWidgets('left alone it closes by itself after 8 seconds', (tester) async {
        await open(tester);
        expect(find.text('Audio Output'), findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Audio Output'), findsNothing);
      });
    });
  });

  group('the rest of the redesign', () {
    const control = MethodChannel('islandia/now-playing/control');
    const audio = MethodChannel('islandia/audio-output/control');
    final calls = <MethodCall>[];
    bool volumeSupported = true;

    setUp(() {
      calls.clear();
      volumeSupported = true;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(control, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(audio, (call) async {
        calls.add(call);
        if (call.method == 'getVolume') return {'supported': volumeSupported, 'volume': 0.5, 'muted': false};
        if (call.method == 'list') return <Object?>[];
        return true;
      });
    });

    tearDown(() {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(control, null);
      messenger.setMockMethodCallHandler(audio, null);
    });

    NowPlayingSnapshot snap({
      String bundle = 'com.spotify.client',
      String title = 'Baarishein',
      String? artist = 'Anuv Jain',
      bool playing = true,
      double? duration = 207,
    }) => NowPlayingSnapshot(
      bundleIdentifier: bundle,
      title: title,
      artist: artist,
      isPlaying: playing,
      elapsedSeconds: 24,
      durationSeconds: duration,
      timestamp: DateTime.now(),
    );

    Widget host(Widget Function(BuildContext) build) => MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 360, height: 136, child: Builder(builder: build)),
        ),
      ),
    );

    Future<void> pumpCard(WidgetTester tester, NowPlayingSnapshot snapshot, {double t = 1}) async {
      final activity = buildNowPlayingActivity(snapshot, onControlPressed: () {});
      await tester.pumpWidget(host((context) => activity.morphBuilder!(context, t)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    Size artSize(WidgetTester tester) => tester.getSize(find.byKey(const ValueKey('now-playing-artwork')));

    group('the morph between the pill and the card', () {
      testWidgets('the artwork and the title grow and move as the card opens; the rest comes in', (tester) async {
        await pumpCard(tester, snap(), t: 0);
        expect(artSize(tester), const Size(26, 26));
        expect(tester.widget<Text>(find.text('Baarishein')).style!.fontSize, 14);
        expect(find.text('Anuv Jain'), findsNothing, reason: 'the artist is not on the pill');
        expect(find.bySemanticsLabel('Pause'), findsNothing);

        await pumpCard(tester, snap(), t: 0.5);
        expect(artSize(tester).width, inExclusiveRange(26, 56));
        expect(tester.widget<Text>(find.text('Baarishein')).style!.fontSize, inExclusiveRange(14, 15));

        await pumpCard(tester, snap(), t: 1);
        expect(artSize(tester), const Size(56, 56));
        expect(tester.widget<Text>(find.text('Baarishein')).style!.fontSize, 15);
        expect(find.text('Anuv Jain'), findsOneWidget);
        expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      });
    });

    group('on the small pill', () {
      testWidgets('a click on the title reaches the pill (which opens it) instead of acting as a link', (tester) async {
        var pillTaps = 0;
        final activity = buildNowPlayingActivity(snap(), onControlPressed: () {});
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque, // the real pill has a solid black background
                  onTap: () => pillTaps++,
                  child: SizedBox(
                    width: 253,
                    height: 41,
                    child: Builder(builder: (context) => activity.morphBuilder!(context, 0)),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Baarishein'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(pillTaps, 1, reason: 'the pill got the click');
        expect(calls.where((c) => c.method == 'activateSourceApp'), isEmpty, reason: 'the music app was not opened');
      });

      testWidgets('on the open card the same click opens the music app', (tester) async {
        await pumpCard(tester, snap());
        await tester.tap(find.text('Baarishein'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(calls.where((c) => c.method == 'activateSourceApp'), hasLength(1));
      });
    });

    group('seeking', () {
      testWidgets('dragging the progress bar shows a tick and the time left; letting go seeks there', (tester) async {
        await pumpCard(tester, snap(duration: 200));
        final track = tester.getRect(find.byKey(const ValueKey('scrub-track')));
        final gesture = await tester.startGesture(Offset(track.left + 10, track.center.dy));
        await gesture.moveTo(Offset(track.left + track.width / 2, track.center.dy));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const ValueKey('scrub-tick')), findsOneWidget);
        expect(find.byKey(const ValueKey('scrub-tooltip')), findsOneWidget);
        expect(find.text('-01:40'), findsOneWidget, reason: 'half way through 3:20 leaves 1:40');
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 50));
        final seek = calls.lastWhere((c) => c.method == 'seek');
        expect((seek.arguments as Map)['seconds'], closeTo(100, 3));
        expect(find.byKey(const ValueKey('scrub-tick')), findsNothing);
        await tester.pump(const Duration(seconds: 3));
      });

      testWidgets('tapping the bar seeks to that point', (tester) async {
        await pumpCard(tester, snap(duration: 200));
        final track = tester.getRect(find.byKey(const ValueKey('scrub-track')));
        await tester.tapAt(Offset(track.left + track.width * 0.25, track.center.dy));
        await tester.pump(const Duration(milliseconds: 50));
        final seek = calls.lastWhere((c) => c.method == 'seek');
        expect((seek.arguments as Map)['seconds'], closeTo(50, 3));
        await tester.pump(const Duration(seconds: 3));
      });
    });

    group('the inline volume', () {
      testWidgets('shows a speaker and a slider; pressing the speaker mutes', (tester) async {
        await pumpCard(tester, snap());
        expect(find.byKey(const ValueKey('volume-slider')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('volume-mute')));
        await tester.pump(const Duration(milliseconds: 50));
        expect(calls.where((c) => c.method == 'setMuted').single.arguments, true);
        expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
      });

      testWidgets('dragging the slider sets the volume', (tester) async {
        await pumpCard(tester, snap());
        final slider = tester.getRect(find.byKey(const ValueKey('volume-slider')));
        await tester.tapAt(Offset(slider.left + slider.width * 0.8, slider.center.dy));
        await tester.pump(const Duration(milliseconds: 50));
        final set = calls.lastWhere((c) => c.method == 'setVolume');
        expect(set.arguments as double, closeTo(0.8, 0.05));
      });

      testWidgets('an output with no volume control has no slider', (tester) async {
        volumeSupported = false;
        await pumpCard(tester, snap());
        expect(find.byKey(const ValueKey('volume-slider')), findsNothing);
      });
    });

    group('podcast mode', () {
      testWidgets('a music app gets previous / next and no speed capsule', (tester) async {
        await pumpCard(tester, snap());
        expect(find.bySemanticsLabel('Previous track'), findsOneWidget);
        expect(find.byKey(const ValueKey('speed-capsule')), findsNothing);
      });

      testWidgets('a podcast app gets 15 second skips that seek, and a speed capsule that cycles', (tester) async {
        await pumpCard(
          tester,
          snap(bundle: 'com.apple.podcasts', title: 'Episode 42', artist: 'Design Matters', duration: 3000),
        );
        expect(find.bySemanticsLabel('Back 15 seconds'), findsOneWidget);
        expect(find.bySemanticsLabel('Forward 15 seconds'), findsOneWidget);
        expect(find.bySemanticsLabel('Previous track'), findsNothing);

        await tester.tap(find.bySemanticsLabel('Forward 15 seconds'));
        await tester.pump(const Duration(milliseconds: 50));
        var seek = calls.lastWhere((c) => c.method == 'seek');
        expect((seek.arguments as Map)['seconds'], closeTo(39, 1.5), reason: '24 s + 15 s');

        expect(find.text('1.0x'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('speed-capsule')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('1.25x'), findsOneWidget);
        expect(calls.lastWhere((c) => c.method == 'setSpeed').arguments, 1.25);
        await tester.pump(const Duration(seconds: 3));
      });

      test('which apps count as podcasts', () {
        expect(isSpokenWord(snap(bundle: 'com.apple.podcasts')), isTrue);
        expect(isSpokenWord(snap(bundle: 'com.spotify.client')), isFalse);
        expect(isSpokenWord(snap(bundle: 'com.google.Chrome')), isFalse);
      });
    });

    testWidgets('a track change: the old title slides out while the new one slides in, then only the new one is left', (
      tester,
    ) async {
      await pumpCard(tester, snap());
      await pumpCard(tester, snap(title: 'Alag Aasmaan'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Baarishein'), findsOneWidget, reason: 'still leaving');
      expect(find.text('Alag Aasmaan'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Baarishein'), findsNothing);
      expect(find.text('Alag Aasmaan'), findsOneWidget);
    });

    group('a long title', () {
      const longTitle = 'A Really Quite Long Song Title That Goes On And On Forever And Ever';

      testWidgets('fades out at its end, and scrolls once to show it after the pointer rests on it', (tester) async {
        await pumpCard(tester, snap(title: longTitle));
        expect(find.byType(ShaderMask), findsWidgets, reason: 'it overflows, so it fades out at its end');
        Offset offset() => tester
            .widgetList<Transform>(find.ancestor(of: find.text(longTitle), matching: find.byType(Transform)))
            .map((t) => t.transform.getTranslation())
            .map((v) => Offset(v.x, v.y))
            .firstWhere((o) => o.dx != 0, orElse: () => Offset.zero);
        expect(offset(), Offset.zero);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(-1, -1));
        await mouse.moveTo(const Offset(150, 28)); // on the title's visible part
        await tester.pump(const Duration(milliseconds: 700)); // the 650 ms dwell
        await tester.pump(const Duration(milliseconds: 500));
        expect(offset().dx, lessThan(0), reason: 'it is scrolling to show the end');

        await mouse.moveTo(const Offset(-1, -1));
        await tester.pump(const Duration(seconds: 3));
      });
    });
  });
}
