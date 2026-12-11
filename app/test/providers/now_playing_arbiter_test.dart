import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/now_playing_arbiter.dart';
import 'package:islandia/providers/now_playing_provider.dart';

const _spotify = 'com.spotify.client';
const _chrome = 'com.google.Chrome';

NowPlayingSnapshot _song(String bundle, String title, {bool playing = true, double elapsed = 10}) {
  return NowPlayingSnapshot(
    bundleIdentifier: bundle,
    title: title,
    artist: 'Artist',
    isPlaying: playing,
    elapsedSeconds: elapsed,
    durationSeconds: 200,
    timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
  );
}

void main() {
  late StreamController<NowPlayingSnapshot?> source;
  late StreamController<Set<String>> audio;
  late NowPlayingArbiter arbiter;
  late List<NowPlayingSnapshot?> shown;
  var audioListeners = 0;

  setUp(() {
    audioListeners = 0;
    source = StreamController<NowPlayingSnapshot?>.broadcast();
    audio = StreamController<Set<String>>.broadcast(onListen: () => audioListeners++, onCancel: () => audioListeners--);
    arbiter = NowPlayingArbiter(source: source.stream, audio: () => audio.stream);
    shown = [];
    arbiter.stream.listen(shown.add);
  });

  tearDown(() async {
    await arbiter.dispose();
    await source.close();
    await audio.close();
  });

  Future<void> settle() => pumpEventQueue();

  test('the system\'s current player is shown as it reports, and nothing is probed', () async {
    source.add(_song(_spotify, 'Song A'));
    await settle();
    expect(shown.last!.title, 'Song A');
    expect(audioListeners, 0, reason: 'no second player, so no audio polling');
    expect(arbiter.controlTarget, isNull);
  });

  test('Spotify comes back when YouTube takes over and then stops', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    await settle();
    expect(shown.last!.title, 'A video');

    // The video ends and the system reports nothing.
    source.add(null);
    await settle();
    audio.add({_spotify});
    await settle();

    expect(shown.last, isNotNull);
    expect(shown.last!.bundleIdentifier, _spotify);
    expect(shown.last!.title, 'Song A');
    expect(shown.last!.isPlaying, isTrue);
    expect(arbiter.controlTarget, _spotify, reason: 'its buttons must drive Spotify, not the paused tab');
    // Its progress carries on from where it was, not from the old timestamp.
    expect(shown.last!.currentElapsed(), greaterThan(const Duration(seconds: 14)));
  });

  test('a paused video does not hide the player still going behind it', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    source.add(_song(_chrome, 'A video', playing: false));
    await settle();
    audio.add({_spotify});
    await settle();
    expect(shown.last!.bundleIdentifier, _spotify);
  });

  test('a player that went quiet behind the scenes is not brought back', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    await settle();
    source.add(null);
    await settle();
    // Spotify was paused while the video was current: no audio from it.
    audio.add({});
    await settle();
    expect(shown.last, isNull);
    expect(arbiter.controlTarget, isNull);
  });

  test('the player that is back is let go when it goes quiet, and when the system reports it again', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    source.add(null);
    await settle();
    audio.add({_spotify});
    await settle();
    expect(shown.last!.bundleIdentifier, _spotify);

    // Paused from the pill: the next reading has no audio from it.
    audio.add({});
    await settle();
    expect(shown.last, isNull);
    expect(arbiter.controlTarget, isNull);

    // Playing again, and now the system reports it itself.
    source.add(_song(_spotify, 'Song A', playing: true));
    await settle();
    expect(shown.last!.bundleIdentifier, _spotify);
    expect(arbiter.controlTarget, isNull);
  });

  test('one quiet reading between tracks is forgiven for a player that is not being shown', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    source.add(null);
    await settle();
    audio.add({}); // a gap between tracks
    await settle();
    expect(shown.last, isNull);
    audio.add({_spotify});
    await settle();
    expect(shown.last?.bundleIdentifier, _spotify);
  });

  test('stops probing once there is nothing left to bring back', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    source.add(null);
    await settle();
    expect(audioListeners, 1);

    audio.add({});
    audio.add({});
    await settle();
    expect(audioListeners, 0);
  });

  test('while the current player is playing it always wins over a remembered one', () async {
    source.add(_song(_spotify, 'Song A'));
    source.add(_song(_chrome, 'A video'));
    await settle();
    audio.add({_spotify, _chrome});
    await settle();
    expect(shown.last!.bundleIdentifier, _chrome);
  });
}
