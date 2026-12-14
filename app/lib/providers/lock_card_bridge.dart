import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'audio_route_provider.dart';
import 'now_playing_activity.dart' show isSpokenWord;
import 'now_playing_provider.dart';
import 'now_playing_visibility_gate.dart';

/// Feeds the native lock-screen card (LockScreenCard.swift) and runs its buttons.
///
/// Dart owns what is playing: the Now Playing arbiter already brings back the right player after
/// a YouTube tab interrupts Spotify. The shell hands this each reading ([nowPlaying], [audioRoute]);
/// it forwards a compact map to the card when something worth showing changes. The card's play,
/// previous and next buttons come back as a `command` call and run through the same playback
/// commands as the pill, so a player brought back from behind the system's current one is the one
/// that responds.
///
/// A paused player stays on the lock screen for [hideAfterPaused] (five minutes, longer than the
/// pill's minute: a locked Mac is usually just a pause), then the card goes.
class LockCardBridge {
  LockCardBridge({
    MethodChannel? channel,
    Future<void> Function(int command)? sendCommand,
    Future<void> Function(Duration position)? seek,
    Future<void> Function(double rate)? setSpeed,
    Duration hideAfterPaused = const Duration(minutes: 5),
  }) : _channel = channel ?? const MethodChannel('islandia/lock-card'),
       _sendCommand = sendCommand ?? NowPlayingProvider.send,
       _seek = seek ?? NowPlayingProvider.seek,
       _setSpeed = setSpeed ?? NowPlayingProvider.setSpeed {
    _gate = NowPlayingVisibilityGate(hideAfterPaused: hideAfterPaused, onHide: _push);
  }

  final MethodChannel _channel;
  final Future<void> Function(int command) _sendCommand;
  final Future<void> Function(Duration position) _seek;
  final Future<void> Function(double rate) _setSpeed;
  late final NowPlayingVisibilityGate _gate;

  NowPlayingSnapshot? _snapshot;
  AudioRouteSnapshot? _route;

  /// What the card was last given of the artwork, so it is only sent when it changes.
  String? _trackKey;
  Uint8List? _artwork;

  void start() {
    _channel.setMethodCallHandler(_onCall);
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    _gate.dispose();
  }

  /// The pill's Now Playing reading, null when nothing is playing anywhere.
  void nowPlaying(NowPlayingSnapshot? snapshot) {
    _snapshot = snapshot;
    if (snapshot == null) {
      _gate.reset();
    } else {
      _gate.update(isPlaying: snapshot.isPlaying);
    }
    _push();
  }

  /// Where the sound is going, for the glyph at the card's trailing edge.
  void audioRoute(AudioRouteSnapshot? route) {
    _route = route;
    if (_snapshot != null) _push();
  }

  Future<void> _onCall(MethodCall call) async {
    if (call.method != 'command') return;
    // A seek or a speed change from the card's progress bar, 15 second skips and speed capsule.
    final arguments = call.arguments;
    if (arguments is Map) {
      switch (arguments['kind']) {
        case 'seek':
          final seconds = (arguments['seconds'] as num?)?.toDouble();
          if (seconds != null) await _seek(Duration(milliseconds: (seconds * 1000).round()));
        case 'speed':
          final rate = (arguments['rate'] as num?)?.toDouble();
          if (rate != null) await _setSpeed(rate);
      }
      return;
    }
    final command = switch (call.arguments) {
      'previous' => NowPlayingProvider.commandPreviousTrack,
      'toggle' => NowPlayingProvider.commandTogglePlayPause,
      'next' => NowPlayingProvider.commandNextTrack,
      _ => null,
    };
    if (command != null) await _sendCommand(command);
  }

  void _push() {
    final snapshot = _snapshot;
    final visible = snapshot != null && !_gate.isHidden;
    final Map<String, Object?> map;
    if (!visible) {
      map = {'visible': false};
    } else {
      map = {
        'visible': true,
        'title': snapshot.title,
        'artist': snapshot.artist ?? '',
        'bundle': snapshot.bundleIdentifier,
        'isPlaying': snapshot.isPlaying,
        'spokenWord': isSpokenWord(snapshot),
        'elapsed': snapshot.elapsedSeconds,
        'duration': snapshot.durationSeconds,
        'timestampMs': snapshot.timestamp?.millisecondsSinceEpoch,
        'outputName': _route?.name ?? '',
        'outputBuiltIn': _route?.isBuiltIn ?? true,
        ..._artworkFields(snapshot),
      };
    }
    _send(map);
  }

  /// The artwork goes over only when it is new: with a new track, or when it arrives or changes
  /// after the track did (players often send it a moment late). A new track with no artwork
  /// clears the old one.
  Map<String, Object?> _artworkFields(NowPlayingSnapshot snapshot) {
    final key = '${snapshot.bundleIdentifier}|${snapshot.title}|${snapshot.artist}';
    final bytes = snapshot.artworkBytes;
    final changedTrack = key != _trackKey;
    _trackKey = key;
    if (bytes != null && (changedTrack || !listEquals(bytes, _artwork))) {
      _artwork = bytes;
      return {'artwork': bytes};
    }
    if (bytes == null && changedTrack) {
      _artwork = null;
      return {'clearArtwork': true};
    }
    return const {};
  }

  Future<void> _send(Map<String, Object?> map) async {
    try {
      await _channel.invokeMethod<void>('update', map);
    } on MissingPluginException {
      // No native card (a test, or another platform): nothing to show it on.
    } on PlatformException {
      // The card is best-effort; a failure here must never reach the rest of the app.
    }
  }
}
