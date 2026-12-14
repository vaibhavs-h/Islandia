import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/audio_route_provider.dart';
import 'package:islandia/providers/lock_card_bridge.dart';
import 'package:islandia/providers/now_playing_provider.dart';

const _channel = MethodChannel('islandia/lock-card');

NowPlayingSnapshot _track({
  String title = '2 MUCH \$ (feat. THE-DREAM)',
  String artist = 'Don Toliver',
  bool isPlaying = true,
  Uint8List? artwork,
  double? duration = 182,
}) {
  return NowPlayingSnapshot(
    bundleIdentifier: 'com.spotify.client',
    title: title,
    artist: artist,
    isPlaying: isPlaying,
    elapsedSeconds: 117,
    durationSeconds: duration,
    timestamp: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    artworkBytes: artwork,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final updates = <Map<Object?, Object?>>[];

  setUp(() {
    updates.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'update') updates.add(Map<Object?, Object?>.from(call.arguments as Map));
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('what the card can ask for', () {
    Future<void> press(Object? arguments) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
          _channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall('command', arguments)),
          (_) {},
        );

    test('a seek from the progress bar becomes a seek of the player', () async {
      Duration? sought;
      final bridge = LockCardBridge(seek: (position) async => sought = position)..start();
      await press({'kind': 'seek', 'seconds': 100.5});
      expect(sought, const Duration(milliseconds: 100500));
      bridge.dispose();
    });

    test('a speed change from the speed capsule sets the playback speed', () async {
      double? speed;
      final bridge = LockCardBridge(setSpeed: (rate) async => speed = rate)..start();
      await press({'kind': 'speed', 'rate': 1.25});
      expect(speed, 1.25);
      bridge.dispose();
    });

    test('the transport buttons still send their commands', () async {
      final sent = <int>[];
      final bridge = LockCardBridge(sendCommand: (command) async => sent.add(command))..start();
      await press('next');
      await press('previous');
      await press('toggle');
      expect(sent, [
        NowPlayingProvider.commandNextTrack,
        NowPlayingProvider.commandPreviousTrack,
        NowPlayingProvider.commandTogglePlayPause,
      ]);
      bridge.dispose();
    });

    test('the card is told whether it is a podcast app (15 second skips and a speed capsule)', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track());
      await settle();
      expect(updates.last['spokenWord'], isFalse);
      bridge.nowPlaying(
        NowPlayingSnapshot(
          bundleIdentifier: 'com.apple.podcasts',
          title: 'Episode 42',
          artist: 'Design Matters',
          isPlaying: true,
          elapsedSeconds: 10,
          durationSeconds: 3000,
          timestamp: DateTime.now(),
        ),
      );
      await settle();
      expect(updates.last['spokenWord'], isTrue);
      bridge.dispose();
    });
  });

  group('what the card is told', () {
    test('a playing track goes over with its fields', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track());
      await settle();

      expect(updates, hasLength(1));
      final map = updates.single;
      expect(map['visible'], isTrue);
      expect(map['title'], '2 MUCH \$ (feat. THE-DREAM)');
      expect(map['artist'], 'Don Toliver');
      expect(map['bundle'], 'com.spotify.client');
      expect(map['isPlaying'], isTrue);
      expect(map['elapsed'], 117);
      expect(map['duration'], 182);
      expect(map['timestampMs'], 1700000000000);
      bridge.dispose();
    });

    test('nothing playing anywhere hides the card', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track());
      bridge.nowPlaying(null);
      await settle();

      expect(updates.last, {'visible': false});
      bridge.dispose();
    });

    test('a stream with no duration goes over with a null duration', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track(duration: null));
      await settle();

      expect(updates.single['duration'], isNull);
      bridge.dispose();
    });

    test('the output device goes over, and a change re-sends the current track', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track());
      bridge.audioRoute(const AudioRouteSnapshot(name: 'AirPods Pro', isBuiltIn: false));
      await settle();

      expect(updates, hasLength(2));
      expect(updates.last['outputName'], 'AirPods Pro');
      expect(updates.last['outputBuiltIn'], isFalse);
      expect(updates.last['title'], '2 MUCH \$ (feat. THE-DREAM)');
      bridge.dispose();
    });

    test('an output change with nothing playing sends nothing', () async {
      final bridge = LockCardBridge()..start();
      bridge.audioRoute(const AudioRouteSnapshot(name: 'MacBook Pro Speakers', isBuiltIn: true));
      await settle();

      expect(updates, isEmpty);
      bridge.dispose();
    });
  });

  group('artwork is only sent when it changes', () {
    final cover = Uint8List.fromList([1, 2, 3, 4]);
    final other = Uint8List.fromList([9, 8, 7]);

    test('the first reading carries it, an update to the same track does not', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track(artwork: cover));
      bridge.nowPlaying(_track(artwork: cover, isPlaying: false));
      await settle();

      expect(updates.first['artwork'], cover);
      expect(updates.last.containsKey('artwork'), isFalse);
      expect(updates.last.containsKey('clearArtwork'), isFalse);
      bridge.dispose();
    });

    test('artwork that arrives a moment after the track is sent when it does', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track());
      bridge.nowPlaying(_track(artwork: cover));
      await settle();

      expect(updates.first.containsKey('artwork'), isFalse);
      expect(updates.last['artwork'], cover);
      bridge.dispose();
    });

    test('a new track with different artwork replaces it', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track(artwork: cover));
      bridge.nowPlaying(_track(title: 'Next', artwork: other));
      await settle();

      expect(updates.last['artwork'], other);
      bridge.dispose();
    });

    test('a new track with no artwork clears the old one', () async {
      final bridge = LockCardBridge()..start();
      bridge.nowPlaying(_track(artwork: cover));
      bridge.nowPlaying(_track(title: 'Next'));
      await settle();

      expect(updates.last['clearArtwork'], isTrue);
      expect(updates.last.containsKey('artwork'), isFalse);
      bridge.dispose();
    });
  });

  group('a paused player stays for five minutes', () {
    test('then the card is told to go, and a play brings it back', () {
      fakeAsync((async) {
        final bridge = LockCardBridge()..start();
        bridge.nowPlaying(_track(isPlaying: false));
        async.flushMicrotasks();
        expect(updates.last['visible'], isTrue);

        async.elapse(const Duration(minutes: 4, seconds: 59));
        expect(updates.last['visible'], isTrue, reason: 'still within the five minutes');

        async.elapse(const Duration(seconds: 2));
        expect(updates.last, {'visible': false});

        bridge.nowPlaying(_track());
        async.flushMicrotasks();
        expect(updates.last['visible'], isTrue);
        bridge.dispose();
      });
    });

    test('a paused player that is playing again before then never goes', () {
      fakeAsync((async) {
        final bridge = LockCardBridge()..start();
        bridge.nowPlaying(_track(isPlaying: false));
        async.elapse(const Duration(minutes: 3));
        bridge.nowPlaying(_track());
        async.elapse(const Duration(minutes: 10));
        async.flushMicrotasks();

        expect(updates.last['visible'], isTrue);
        bridge.dispose();
      });
    });
  });

  group('the card\'s buttons', () {
    Future<void> press(String command) async {
      final codec = const StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        codec.encodeMethodCall(MethodCall('command', command)),
        (_) {},
      );
    }

    test('previous, play/pause and next run the matching playback commands', () async {
      final sent = <int>[];
      final bridge = LockCardBridge(sendCommand: (id) async => sent.add(id))..start();

      await press('previous');
      await press('toggle');
      await press('next');

      expect(sent, [
        NowPlayingProvider.commandPreviousTrack,
        NowPlayingProvider.commandTogglePlayPause,
        NowPlayingProvider.commandNextTrack,
      ]);
      bridge.dispose();
    });

    test('an unknown command is ignored', () async {
      final sent = <int>[];
      final bridge = LockCardBridge(sendCommand: (id) async => sent.add(id))..start();

      await press('rewind');

      expect(sent, isEmpty);
      bridge.dispose();
    });
  });
}
