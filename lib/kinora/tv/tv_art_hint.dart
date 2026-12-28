import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../media/media_item.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../media/ids.dart';
import '../../widgets/optimized_media_image.dart';
import 'home/tv_home_follow.dart' show kTvFollowBackdropRequest;
import 'tv_tokens.dart';

/// What a title page shows in the instant it opens, before its own artwork has
/// been downloaded: a picture the viewer was already looking at.
///
/// A title page used to fade the previous page to black and then wait there for
/// the artwork, half a second to two on a home server. The pixels are already
/// on this device, though:
///  * the title's artwork itself, when the Home was following it (its backdrop,
///    or the hero): same picture, same framing, only less sharp ([soft] false);
///  * otherwise the picture inside the card that was pressed, reduced to a wash
///    of its colours ([soft] true): a poster blown up to a TV reads as light and
///    colour, never as a poorly scaled picture.
///
/// Taken synchronously when the route is created, from the decoded images in
/// memory: no request, no decode. Owns [image]; the route disposes it.
class KTvArtHint {
  KTvArtHint._(this.image, {required this.soft});

  /// Wraps [image] as it is (tests).
  @visibleForTesting
  KTvArtHint.of(this.image, {this.soft = false});

  final ui.Image image;
  final bool soft;
  bool _disposed = false;

  /// Whether [image] can still be drawn.
  bool get usable => !_disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    image.dispose();
  }

  /// The best picture in memory for [item], or null (nothing decoded): asked
  /// from the page that is about to be covered, whose focused card is the one
  /// that was pressed.
  static KTvArtHint? forItem(MediaItem item) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null || !context.mounted) return null;
    try {
      final art = _decodedArtwork(context, item);
      if (art != null) return KTvArtHint._(art, soft: false);
      final card = _largestPicture(context.findRenderObject());
      if (card == null) return null;
      return KTvArtHint._(_wash(card), soft: true);
    } catch (_) {
      // A hint is never worth failing the navigation for.
      return null;
    }
  }

  /// [item]'s backdrop at one of the sizes the Home asks for, if it is decoded.
  static ui.Image? _decodedArtwork(BuildContext context, MediaItem item) {
    final path = item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;
    if (path == null) return null;
    final client = context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));
    final heroHeight = kinoraTvHeroHeight(MediaQuery.sizeOf(context));
    for (final size in [Size(KTv.designWidth, heroHeight), kTvFollowBackdropRequest]) {
      final provider = OptimizedMediaImage.serverImageProvider(
        context,
        client: client,
        imagePath: path,
        width: size.width,
        height: size.height,
        imageType: ImageType.art,
      );
      if (provider == null) continue;
      final image = _inMemory(context, provider);
      if (image != null) return image;
    }
    return null;
  }

  /// [provider]'s image if the image cache holds it decoded; never starts a load.
  static ui.Image? _inMemory(BuildContext context, ImageProvider provider) {
    final configuration = createLocalImageConfiguration(context);
    Object? key;
    provider.obtainKey(configuration).then((value) => key = value);
    final cacheKey = key;
    if (cacheKey == null || !PaintingBinding.instance.imageCache.containsKey(cacheKey)) return null;
    ui.Image? image;
    final stream = provider.resolve(configuration);
    final listener = ImageStreamListener((info, _) {
      image ??= info.image.clone();
      info.dispose();
    }, onError: (_, _) {});
    stream
      ..addListener(listener)
      ..removeListener(listener);
    return image;
  }

  /// The biggest decoded picture under [root].
  static ui.Image? _largestPicture(RenderObject? root) {
    ui.Image? best;
    var bestArea = 0.0;
    void visit(RenderObject node) {
      if (node is RenderImage) {
        final image = node.image;
        final area = node.hasSize ? node.size.width * node.size.height : 0.0;
        if (image != null && area > bestArea) {
          best = image;
          bestArea = area;
        }
        return;
      }
      node.visitChildren(visit);
    }

    if (root != null) visit(root);
    return best;
  }

  static const Size _grain = Size(16, 9);
  static const Size _washSize = Size(320, 180);

  /// [source] averaged down to a handful of pixels and drawn back smoothly.
  static ui.Image _wash(ui.Image source) {
    final grain = _draw(source, _grain, FilterQuality.medium);
    try {
      return _draw(grain, _washSize, FilterQuality.high);
    } finally {
      grain.dispose();
    }
  }

  static ui.Image _draw(ui.Image source, Size size, FilterQuality quality) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final scale = math.max(size.width / source.width, size.height / source.height);
    final crop = Size(size.width / scale, size.height / scale);
    canvas.drawImageRect(
      source,
      Alignment.center.inscribe(crop, Offset.zero & Size(source.width.toDouble(), source.height.toDouble())),
      Offset.zero & size,
      Paint()..filterQuality = quality,
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(size.width.round(), size.height.round());
    } finally {
      picture.dispose();
    }
  }
}
