import 'dart:typed_data';
import 'package:flutter/painting.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/artwork_accent.dart';

Uint8List _solid(int r, int g, int b, {int pixels = 64}) {
  final out = Uint8List(pixels * 4);
  for (var i = 0; i < pixels; i++) {
    out[i * 4] = r;
    out[i * 4 + 1] = g;
    out[i * 4 + 2] = b;
    out[i * 4 + 3] = 255;
  }
  return out;
}

void main() {
  test('a red cover gives a red accent, lifted so it reads on black', () {
    final c = accentFromRgba(_solid(200, 20, 30))!;
    expect(c.r, greaterThan(c.g));
    expect(c.r, greaterThan(c.b));
    final lightness = HSLColor.fromColor(c).lightness;
    expect(lightness, inInclusiveRange(0.61, 0.79));
  });

  test('black, white and grey covers have no accent', () {
    expect(accentFromRgba(_solid(0, 0, 0)), isNull);
    expect(accentFromRgba(_solid(255, 255, 255)), isNull);
    expect(accentFromRgba(_solid(128, 128, 128)), isNull);
  });

  test('the dominant hue wins, not the average of everything', () {
    // Mostly blue with a little red: the result is blue, not a muddy purple.
    final bytes = Uint8List.fromList([..._solid(20, 40, 220, pixels: 90), ..._solid(220, 30, 30, pixels: 10)]);
    final c = accentFromRgba(bytes)!;
    expect(c.b, greaterThan(c.r));
    expect(c.b, greaterThan(c.g));
  });

  test('transparent pixels are ignored', () {
    final bytes = _solid(200, 20, 30);
    for (var i = 3; i < bytes.length; i += 4) {
      bytes[i] = 0;
    }
    expect(accentFromRgba(bytes), isNull);
  });
}
