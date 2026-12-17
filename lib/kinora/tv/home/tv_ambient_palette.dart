import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../tokens.dart';

/// Three tone-mapped dark-surface colours pulled from a title's artwork to drive
/// the full-screen Plex-style ambient backdrop wash behind [KinoraTvHome].
@immutable
class KTvAmbientColors {
  const KTvAmbientColors({required this.primary, required this.secondary, required this.deep});

  /// Main warm/cool tint (upper glow and top-right atmospheric wash).
  final Color primary;

  /// Supporting secondary accent (deeper opposing glow).
  final Color secondary;

  /// Very dark anchor blending seamlessly into [KColors.bg].
  final Color deep;

  /// Calm neutral palette used before artwork arrives or for grayscale stills.
  static const KTvAmbientColors neutral = KTvAmbientColors(
    primary: Color(0xFF151924),
    secondary: Color(0xFF0E1017),
    deep: KColors.bg,
  );

  static KTvAmbientColors lerp(KTvAmbientColors a, KTvAmbientColors b, double t) => KTvAmbientColors(
    primary: Color.lerp(a.primary, b.primary, t) ?? b.primary,
    secondary: Color.lerp(a.secondary, b.secondary, t) ?? b.secondary,
    deep: Color.lerp(a.deep, b.deep, t) ?? b.deep,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KTvAmbientColors && primary == other.primary && secondary == other.secondary && deep == other.deep;

  @override
  int get hashCode => Object.hash(primary, secondary, deep);
}

/// Fast, blur-free ambient colour extractor for TV artwork with a bounded LRU
/// session cache. Downsamples the artwork to 16 x 9 (~576 bytes) rather than
/// running live GPU blurs so low-RAM Android TV devices pay near-zero cost.
abstract final class KTvAmbientPalette {
  static const int _maxCache = 48;
  static const int _sampleWidth = 16;
  static const int _sampleHeight = 9;
  static const int _hueBuckets = 12;

  static final LinkedHashMap<String, KTvAmbientColors> _cache = LinkedHashMap<String, KTvAmbientColors>();

  /// Returns the cached palette for [key] if already sampled, refreshing LRU order.
  static KTvAmbientColors? cached(String key) {
    final hit = _cache.remove(key);
    if (hit != null) _cache[key] = hit;
    return hit;
  }

  static void _putCache(String key, KTvAmbientColors value) {
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > _maxCache) {
      _cache.remove(_cache.keys.first);
    }
  }

  @visibleForTesting
  static void debugReset() => _cache.clear();

  /// Samples [image] into a 16 x 9 RGBA buffer, computes a tone-mapped palette,
  /// stores it under [cacheKey], and disposes [image] (plus intermediate GPU objects).
  static Future<KTvAmbientColors> extract(String cacheKey, ui.Image image) async {
    ui.Picture? picture;
    ui.Image? tiny;
    try {
      final hit = cached(cacheKey);
      if (hit != null) return hit;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(0, 0, _sampleWidth.toDouble(), _sampleHeight.toDouble()),
        Paint()..filterQuality = FilterQuality.low,
      );
      picture = recorder.endRecording();
      tiny = await picture.toImage(_sampleWidth, _sampleHeight);
      final byteData = await tiny.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = byteData == null
          ? KTvAmbientColors.neutral
          : fromRgbaBytes(
              byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes),
              _sampleWidth,
              _sampleHeight,
            );
      _putCache(cacheKey, result);
      return result;
    } catch (_) {
      return KTvAmbientColors.neutral;
    } finally {
      picture?.dispose();
      tiny?.dispose();
      image.dispose();
    }
  }

  /// Extracts a dark-scrimmed [KTvAmbientColors] palette from raw RGBA bytes.
  static KTvAmbientColors fromRgbaBytes(Uint8List bytes, int width, int height) {
    final pixelCount = width * height;
    if (pixelCount <= 0 || bytes.length < pixelCount * 4) return KTvAmbientColors.neutral;

    final weightSum = Float64List(_hueBuckets);
    final cosSum = Float64List(_hueBuckets);
    final sinSum = Float64List(_hueBuckets);
    final satSum = Float64List(_hueBuckets);
    final litSum = Float64List(_hueBuckets);

    for (var i = 0; i < pixelCount; i++) {
      final o = i * 4;
      final a = bytes[o + 3];
      if (a < 128) continue;
      final hsl = HSLColor.fromColor(Color.fromARGB(255, bytes[o], bytes[o + 1], bytes[o + 2]));
      if (hsl.lightness < 0.08 || hsl.lightness > 0.92 || hsl.saturation < 0.08) continue;

      final weight = 0.35 + hsl.saturation * 1.4;
      final bucket = ((hsl.hue % 360.0) / (360.0 / _hueBuckets)).floor().clamp(0, _hueBuckets - 1);
      final rad = hsl.hue * (math.pi / 180.0);
      weightSum[bucket] += weight;
      cosSum[bucket] += math.cos(rad) * weight;
      sinSum[bucket] += math.sin(rad) * weight;
      satSum[bucket] += hsl.saturation * weight;
      litSum[bucket] += hsl.lightness * weight;
    }

    var primaryIdx = -1;
    var bestWeight = 0.0;
    for (var b = 0; b < _hueBuckets; b++) {
      if (weightSum[b] > bestWeight) {
        bestWeight = weightSum[b];
        primaryIdx = b;
      }
    }
    if (primaryIdx < 0 || bestWeight <= 0) return KTvAmbientColors.neutral;

    double meanHue(int b) {
      final deg = math.atan2(sinSum[b], cosSum[b]) * (180.0 / math.pi);
      return (deg + 360.0) % 360.0;
    }

    double hueDistance(double a, double b) {
      final diff = (a - b).abs() % 360.0;
      return diff > 180.0 ? 360.0 - diff : diff;
    }

    final primaryHue = meanHue(primaryIdx);
    final primarySat = (satSum[primaryIdx] / bestWeight).clamp(0.28, 0.62);
    final primaryLit = (litSum[primaryIdx] / bestWeight).clamp(0.16, 0.25);

    var secondaryIdx = -1;
    var secondWeight = bestWeight * 0.12;
    for (var b = 0; b < _hueBuckets; b++) {
      if (b == primaryIdx || weightSum[b] <= secondWeight) continue;
      if (hueDistance(primaryHue, meanHue(b)) >= 28.0) {
        secondWeight = weightSum[b];
        secondaryIdx = b;
      }
    }

    final double secondaryHue;
    final double secondarySat;
    final double secondaryLit;
    if (secondaryIdx >= 0) {
      final w = weightSum[secondaryIdx];
      secondaryHue = meanHue(secondaryIdx);
      secondarySat = (satSum[secondaryIdx] / w).clamp(0.24, 0.54);
      secondaryLit = (litSum[secondaryIdx] / w).clamp(0.10, 0.16);
    } else {
      secondaryHue = (primaryHue + 24.0) % 360.0;
      secondarySat = (primarySat * 0.85).clamp(0.24, 0.54);
      secondaryLit = (primaryLit * 0.65).clamp(0.10, 0.16);
    }

    return KTvAmbientColors(
      primary: HSLColor.fromAHSL(1.0, primaryHue, primarySat, primaryLit).toColor(),
      secondary: HSLColor.fromAHSL(1.0, secondaryHue, secondarySat, secondaryLit).toColor(),
      deep: HSLColor.fromAHSL(1.0, primaryHue, primarySat, 0.05).toColor(),
    );
  }
}
