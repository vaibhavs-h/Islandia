import 'package:flutter/services.dart';

/// The current default output device (§04/§05, alpha) — CoreAudio, a stable
/// public API, unlike Now Playing's MediaRemote detour.
class AudioRouteSnapshot {
  const AudioRouteSnapshot({required this.name, required this.isBuiltIn});

  final String name;

  /// True for the built-in speakers/headphone jack — false means the user
  /// deliberately switched to something (AirPods, a HomePod, USB, AirPlay).
  final bool isBuiltIn;
}

class AudioRouteProvider {
  AudioRouteProvider._();

  static const EventChannel _channel = EventChannel('islandia/audio-route/updates');

  /// Null if CoreAudio reports no default output device at all — rare, but
  /// fail quiet (§10) rather than crash on it.
  static Stream<AudioRouteSnapshot?> get updates {
    return _channel.receiveBroadcastStream().map((event) {
      final map = (event as Map).cast<String, Object?>();
      final name = map['name'] as String?;
      if (name == null) return null;
      return AudioRouteSnapshot(name: name, isBuiltIn: map['isBuiltIn'] as bool? ?? false);
    }).handleError((Object _) {});
  }
}

/// What kind of thing an output is, for its glyph.
enum AudioOutputKind { laptop, earbuds, headphones, speaker }

AudioOutputKind audioOutputKindFor(String name, {required bool isBuiltIn}) {
  if (isBuiltIn) return AudioOutputKind.laptop;
  final lowered = name.toLowerCase();
  if (lowered.contains('airpods')) return AudioOutputKind.earbuds;
  if (lowered.contains('headphone') || lowered.contains('headset') || lowered.contains('beats') || lowered.contains('wh-') || lowered.contains('buds')) {
    return AudioOutputKind.headphones;
  }
  return AudioOutputKind.speaker;
}

/// One sound output the Mac can play to.
class AudioOutputDevice {
  const AudioOutputDevice({required this.id, required this.name, required this.isBuiltIn, required this.isCurrent});

  final int id;
  final String name;
  final bool isBuiltIn;
  final bool isCurrent;

  AudioOutputKind get kind => audioOutputKindFor(name, isBuiltIn: isBuiltIn);
}

/// The Now Playing card's output picker: which outputs there are, and switching the Mac's sound to one.
class AudioOutputControl {
  AudioOutputControl._();

  static const MethodChannel _channel = MethodChannel('islandia/audio-output/control');

  static Future<List<AudioOutputDevice>> list() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('list') ?? const [];
      return [
        for (final item in raw)
          AudioOutputDevice(
            id: (item['id'] as num).toInt(),
            name: item['name'] as String? ?? '',
            isBuiltIn: item['isBuiltIn'] as bool? ?? false,
            isCurrent: item['isCurrent'] as bool? ?? false,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Makes [id] the output; false if the system refused.
  static Future<bool> select(int id) async {
    try {
      return await _channel.invokeMethod<bool>('select', id) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// The volume of the output the Mac is playing to.
class AudioVolume {
  const AudioVolume({required this.supported, required this.volume, required this.muted});

  /// False for an output that sets its own volume (some HDMI and Bluetooth devices).
  final bool supported;

  /// 0..1.
  final double volume;
  final bool muted;
}

extension AudioVolumeControl on AudioOutputControl {
  static Future<AudioVolume> read() async {
    try {
      final map = await AudioOutputControl._channel.invokeMapMethod<String, Object?>('getVolume');
      if (map == null) return const AudioVolume(supported: false, volume: 0, muted: false);
      return AudioVolume(
        supported: map['supported'] as bool? ?? false,
        volume: (map['volume'] as num?)?.toDouble() ?? 0,
        muted: map['muted'] as bool? ?? false,
      );
    } catch (_) {
      return const AudioVolume(supported: false, volume: 0, muted: false);
    }
  }

  static Future<void> setVolume(double value) async {
    try {
      await AudioOutputControl._channel.invokeMethod('setVolume', value);
    } catch (_) {}
  }

  static Future<void> setMuted(bool muted) async {
    try {
      await AudioOutputControl._channel.invokeMethod('setMuted', muted);
    } catch (_) {}
  }
}
