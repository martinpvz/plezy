import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../utils/app_logger.dart';
import 'channel_catalog.dart';

/// The channels' logos, decoded once and held for the life of the app.
///
/// A logo drawn through the image cache can be evicted by a screen full of
/// posters (a channel's page) and then comes back a few frames late, after
/// its tile has already been painted without it. Held here, a logo is drawn
/// in the same frame as its tile, every time: nothing is resolved, decoded
/// or parsed at paint.
abstract final class KChannelLogos {
  /// Bitmap logos are kept at most this wide: three times the widest a logo
  /// is ever drawn (160 logical pixels, on a channel's page).
  static const int _maxBitmapWidth = 480;

  static final Map<String, ui.Image> _bitmaps = {};
  static final Map<String, PictureInfo> _vectors = {};
  static final ValueNotifier<bool> _ready = ValueNotifier(false);
  static Future<void>? _loading;

  /// Whether every logo that could be loaded is held. The Home row waits
  /// for it, so a tile is never shown before its logo.
  static ValueListenable<bool> get ready => _ready;

  static ui.Image? bitmapOf(KChannel channel) => _bitmaps[channel.logoAsset];
  static PictureInfo? vectorOf(KChannel channel) => _vectors[channel.logoAsset];

  /// Loads every channel's logo (once; later calls return the same future).
  /// Decoding happens off the UI thread. A logo that fails to load is left
  /// to [KChannelLogo]'s asynchronous fallback.
  static Future<void> preload({AssetBundle? bundle}) => _loading ??= _load(bundle ?? rootBundle);

  static Future<void> _load(AssetBundle bundle) async {
    await Future.wait([
      for (final channel in KChannelCatalog.channels)
        () async {
          final asset = channel.logoAsset;
          try {
            if (channel.logoIsBitmap) {
              final data = await bundle.load(asset);
              final buffer = await ui.ImmutableBuffer.fromUint8List(data.buffer.asUint8List());
              final codec = await ui.instantiateImageCodecWithSize(
                buffer,
                getTargetSize: (width, height) => width > _maxBitmapWidth
                    ? ui.TargetImageSize(width: _maxBitmapWidth)
                    : ui.TargetImageSize(width: width, height: height),
              );
              try {
                _bitmaps[asset] = (await codec.getNextFrame()).image;
              } finally {
                codec.dispose();
              }
            } else {
              _vectors[asset] = await vg.loadPicture(SvgAssetLoader(asset, assetBundle: bundle), null);
            }
          } catch (e) {
            appLogger.d('Channels: logo $asset not preloaded', error: e);
          }
        }(),
    ]);
    _ready.value = true;
  }

  /// Forgets everything, so a test can start from a cold app.
  @visibleForTesting
  static void resetForTesting() {
    for (final image in _bitmaps.values) {
      image.dispose();
    }
    for (final info in _vectors.values) {
      info.picture.dispose();
    }
    _bitmaps.clear();
    _vectors.clear();
    _loading = null;
    _ready.value = false;
  }
}

/// Paints a held logo in one colour, fitted and centred in the box.
class KChannelLogoPainter extends CustomPainter {
  const KChannelLogoPainter({this.bitmap, this.vector, required this.color}) : assert(bitmap != null || vector != null);

  final ui.Image? bitmap;
  final PictureInfo? vector;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final source = bitmap != null ? Size(bitmap!.width.toDouble(), bitmap!.height.toDouble()) : vector!.size;
    if (source.isEmpty || size.isEmpty) return;
    final fitted = applyBoxFit(BoxFit.contain, source, size);
    final target = Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    final tint = Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn);
    final image = bitmap;
    if (image != null) {
      canvas.drawImageRect(image, Offset.zero & source, target, tint..filterQuality = FilterQuality.medium);
      return;
    }
    canvas
      ..saveLayer(target, tint)
      ..translate(target.left, target.top)
      ..scale(target.width / source.width, target.height / source.height)
      ..drawPicture(vector!.picture)
      ..restore();
  }

  @override
  bool shouldRepaint(KChannelLogoPainter old) =>
      !identical(old.bitmap, bitmap) || !identical(old.vector, vector) || old.color != color;
}
