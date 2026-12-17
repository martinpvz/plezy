import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/home/tv_ambient_palette.dart';

Uint8List _rgbaGrid(int width, int height, List<Color> Function(int x, int y) colorAt) {
  final bytes = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final c = colorAt(x, y).first;
      final offset = (y * width + x) * 4;
      bytes[offset] = (c.r * 255).round();
      bytes[offset + 1] = (c.g * 255).round();
      bytes[offset + 2] = (c.b * 255).round();
      bytes[offset + 3] = (c.a * 255).round();
    }
  }
  return bytes;
}

void main() {
  group('KTvAmbientPalette.fromRgbaBytes', () {
    test('returns neutral palette for empty, transparent, or pure black/white pixels', () {
      expect(KTvAmbientPalette.fromRgbaBytes(Uint8List(0), 16, 9), KTvAmbientColors.neutral);

      final black = _rgbaGrid(16, 9, (_, _) => [Colors.black]);
      expect(KTvAmbientPalette.fromRgbaBytes(black, 16, 9), KTvAmbientColors.neutral);

      final white = _rgbaGrid(16, 9, (_, _) => [Colors.white]);
      expect(KTvAmbientPalette.fromRgbaBytes(white, 16, 9), KTvAmbientColors.neutral);

      final transparent = _rgbaGrid(16, 9, (_, _) => [const Color(0x00FF0000)]);
      expect(KTvAmbientPalette.fromRgbaBytes(transparent, 16, 9), KTvAmbientColors.neutral);
    });

    test('extracts dominant warm hue clamped to dark high-contrast TV lightness', () {
      final crimson = _rgbaGrid(16, 9, (_, _) => [const Color(0xFFE50914)]);
      final colors = KTvAmbientPalette.fromRgbaBytes(crimson, 16, 9);

      final primaryHsl = HSLColor.fromColor(colors.primary);
      final secondaryHsl = HSLColor.fromColor(colors.secondary);
      final deepHsl = HSLColor.fromColor(colors.deep);

      // Crimson stays near red hue (0° / 360°) and tone-mapped dark for white text legibility.
      expect(primaryHsl.hue < 20 || primaryHsl.hue > 340, isTrue);
      expect(primaryHsl.lightness, inInclusiveRange(0.15, 0.26));
      expect(primaryHsl.saturation, inInclusiveRange(0.27, 0.63));
      expect(secondaryHsl.lightness, inInclusiveRange(0.09, 0.17));
      expect(deepHsl.lightness, lessThan(0.07));
    });

    test('picks a distinct secondary accent hue when a split palette is present', () {
      // Mostly deep teal/blue on top/left, warm amber accent on bottom/right.
      final split = _rgbaGrid(16, 9, (x, _) => [x < 11 ? const Color(0xFF1E88E5) : const Color(0xFFFF8F00)]);
      final colors = KTvAmbientPalette.fromRgbaBytes(split, 16, 9);

      final primaryHue = HSLColor.fromColor(colors.primary).hue;
      final secondaryHue = HSLColor.fromColor(colors.secondary).hue;
      final diff = (primaryHue - secondaryHue).abs();
      final circularDiff = diff > 180 ? 360 - diff : diff;

      expect(primaryHue, inInclusiveRange(195, 225)); // Blue primary
      expect(secondaryHue, inInclusiveRange(20, 50)); // Amber secondary
      expect(circularDiff, greaterThanOrEqualTo(28));
    });

    test('KTvAmbientColors.lerp interpolates smoothly between palettes', () {
      const a = KTvAmbientColors(primary: Color(0xFF000000), secondary: Color(0xFF000000), deep: Color(0xFF000000));
      const b = KTvAmbientColors(primary: Color(0xFF640000), secondary: Color(0xFF006400), deep: Color(0xFF000064));

      final mid = KTvAmbientColors.lerp(a, b, 0.5);
      expect((mid.primary.r * 255).round(), closeTo(50, 2));
      expect((mid.secondary.g * 255).round(), closeTo(50, 2));
      expect((mid.deep.b * 255).round(), closeTo(50, 2));
    });
  });
}
