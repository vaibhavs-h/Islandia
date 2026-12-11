import 'dart:async';

import 'now_playing_provider.dart';

/// Decides which player the Now Playing pill follows.
///
/// macOS only reports one "current" player. When a second app starts (a
/// YouTube tab while Spotify plays) it takes that slot, and when it stops the
/// system does not hand the slot back: Spotify is still playing but is never
/// reported again until it changes state itself, so the pill used to empty.
///
/// This remembers every player it has seen playing. When the current one is
/// paused or gone, it asks which apps are actually putting out audio ([audio],
/// from CoreAudio) and brings back the most recent remembered player that still
/// is. A remembered player that has gone quiet is forgotten.
class NowPlayingArbiter {
  NowPlayingArbiter({required this._source, required this._audio});

  final Stream<NowPlayingSnapshot?> _source;
  final Stream<Set<String>> Function() _audio;

  final StreamController<NowPlayingSnapshot?> _controller = StreamController<NowPlayingSnapshot?>.broadcast();
  StreamSubscription<NowPlayingSnapshot?>? _sourceSub;
  StreamSubscription<Set<String>>? _audioSub;
  bool _started = false;

  NowPlayingSnapshot? _current;

  /// Every player last seen playing, the most recent last.
  final Map<String, NowPlayingSnapshot> _playing = {};

  /// The apps putting out audio as of the last reading; null before the first.
  Set<String>? _outputting;
  final Map<String, int> _silentReadings = {};

  String? _fallbackBundle;
  String? _lastFallbackSignature;

  /// What the pill shows, with the paused/empty case already resolved.
  Stream<NowPlayingSnapshot?> get stream {
    _start();
    return _controller.stream;
  }

  /// The app the pill's controls must drive: a player brought back from behind
  /// the system's current one, or null for the system's current player.
  String? get controlTarget => _fallbackBundle;

  void _start() {
    if (_started) return;
    _started = true;
    _sourceSub = _source.listen(_onSource, onError: (Object _) {});
  }

  void _onSource(NowPlayingSnapshot? snapshot) {
    _current = snapshot;
    if (snapshot != null) {
      _playing.remove(snapshot.bundleIdentifier);
      if (snapshot.isPlaying) {
        _playing[snapshot.bundleIdentifier] = snapshot;
        _silentReadings.remove(snapshot.bundleIdentifier);
      }
    }
    _decide();
  }

  void _onAudio(Set<String> outputting) {
    _outputting = outputting;
    final current = _current?.bundleIdentifier;
    for (final bundle in _playing.keys.toList()) {
      if (bundle == current && (_current?.isPlaying ?? false)) continue;
      if (outputting.contains(bundle)) {
        _silentReadings.remove(bundle);
        continue;
      }
      // A track change can leave a gap; one quiet reading is forgiven, unless
      // this is the player being shown: going quiet is then the real news.
      final misses = (_silentReadings[bundle] ?? 0) + 1;
      _silentReadings[bundle] = misses;
      if (misses >= 2 || bundle == _fallbackBundle) {
        _playing.remove(bundle);
        _silentReadings.remove(bundle);
      }
    }
    _decide();
  }

  void _decide() {
    final current = _current;
    if (current != null && current.isPlaying) {
      _release(current);
      return;
    }
    final others = _playing.keys.where((bundle) => bundle != current?.bundleIdentifier).toList();
    if (others.isEmpty) {
      _release(current);
      return;
    }
    // Something else was playing: find out whether it still is.
    _audioSub ??= _audio().listen(_onAudio, onError: (Object _) {});
    final outputting = _outputting;
    if (outputting == null) {
      _release(current);
      return;
    }
    final alive = others.where(outputting.contains).toList();
    if (alive.isEmpty) {
      _release(current);
      return;
    }
    final bundle = alive.last;
    final back = _playing[bundle]!;
    final signature = '$bundle|${back.title}|${back.artist}';
    _fallbackBundle = bundle;
    if (signature == _lastFallbackSignature) return;
    _lastFallbackSignature = signature;
    _controller.add(_rebased(back));
  }

  /// The system's own current player is what the pill shows.
  void _release(NowPlayingSnapshot? current) {
    _fallbackBundle = null;
    _lastFallbackSignature = null;
    final othersPlaying = _playing.keys.any((b) => b != current?.bundleIdentifier);
    if (!othersPlaying) {
      _audioSub?.cancel();
      _audioSub = null;
      _outputting = null;
      _silentReadings.clear();
    }
    _controller.add(current);
  }

  /// The brought-back player's progress as of now, from where it was when last
  /// reported.
  static NowPlayingSnapshot _rebased(NowPlayingSnapshot s) {
    return NowPlayingSnapshot(
      bundleIdentifier: s.bundleIdentifier,
      title: s.title,
      artist: s.artist,
      album: s.album,
      isPlaying: true,
      elapsedSeconds: s.currentElapsed().inMilliseconds / 1000,
      durationSeconds: s.durationSeconds,
      timestamp: DateTime.now(),
      artworkBytes: s.artworkBytes,
    );
  }

  Future<void> dispose() async {
    await _sourceSub?.cancel();
    await _audioSub?.cancel();
    await _controller.close();
  }
}
