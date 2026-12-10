import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

final Map<int, Color?> _accentCache = {};

/// A cheap fingerprint of the artwork bytes so the same cover is only ever
/// analysed once.
int _fingerprint(Uint8List bytes) {
  var h = bytes.length;
  final step = math.max(1, bytes.length ~/ 64);
  for (var i = 0; i < bytes.length; i += step) {
    h = (h * 31 + bytes[i]) & 0x3fffffff;
  }
  return h;
}

/// The colour that best stands for an album cover, or null when the cover has no
/// real colour (black, white, grey) so callers can fall back to a neutral.
///
/// Not a plain average, which turns most covers muddy brown: the image is
/// shrunk to a few hundred pixels, each coloured pixel votes for its hue
/// (twelve 30° buckets) weighted by how vivid and bright it is, and the
/// winning bucket's weighted mean is kept. The result is then lifted and capped
/// so it reads on black without glaring. Runs once per cover (cached), off the
/// frame.
Future<Color?> artworkAccent(Uint8List bytes) async {
  final key = _fingerprint(bytes);
  if (_accentCache.containsKey(key)) return _accentCache[key];
  Color? result;
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    codec.dispose();
    if (data != null) result = accentFromRgba(data.buffer.asUint8List());
  } catch (_) {
    result = null;
  }
  if (_accentCache.length > 64) _accentCache.clear();
  return _accentCache[key] = result;
}

/// The voting step on its own, over raw RGBA pixels, so it can be tested.
Color? accentFromRgba(Uint8List rgba) {
  final weight = List<double>.filled(12, 0);
  final sumR = List<double>.filled(12, 0);
  final sumG = List<double>.filled(12, 0);
  final sumB = List<double>.filled(12, 0);
  var pixels = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    pixels++;
    final r = rgba[i] / 255, g = rgba[i + 1] / 255, b = rgba[i + 2] / 255;
    final hsv = HSVColor.fromColor(Color.from(alpha: 1, red: r, green: g, blue: b));
    if (hsv.value < 0.15 || hsv.saturation < 0.18) continue; // near black / white / grey
    final w = hsv.saturation * hsv.value;
    final bucket = (hsv.hue ~/ 30) % 12;
    weight[bucket] += w;
    sumR[bucket] += r * w;
    sumG[bucket] += g * w;
    sumB[bucket] += b * w;
  }
  if (pixels == 0) return null;
  var best = 0;
  for (var i = 1; i < 12; i++) {
    if (weight[i] > weight[best]) best = i;
  }
  // Too little real colour in the whole picture: stay neutral.
  if (weight[best] / pixels < 0.03) return null;
  final mean = Color.from(
    alpha: 1,
    red: sumR[best] / weight[best],
    green: sumG[best] / weight[best],
    blue: sumB[best] / weight[best],
  );
  final hsl = HSLColor.fromColor(mean);
  return hsl
      .withLightness(hsl.lightness.clamp(0.62, 0.78))
      .withSaturation(math.min(hsl.saturation, 0.85))
      .toColor();
}
