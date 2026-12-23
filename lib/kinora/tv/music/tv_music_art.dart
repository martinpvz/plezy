import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../tv_perf.dart';

/// The artwork of a TV music page: the cover (a square with rounded corners)
/// and the page's backdrop, the cover's own colours blurred and darkened.
///
/// The backdrop is ONE tiny bitmap, baked once per cover ([bake]: 160 x 90,
/// already blurred and darkened) and scaled up by the compositor with smooth
/// filtering, so the page never carries a live blur or a full-screen gradient.
/// When the cover changes, both fade from the old image to the new one once
/// (the new one over the old, never through black); the old bitmaps are
/// released when the fade ends, and all of them when the page closes.
class KTvMusicArt extends ChangeNotifier {
  KTvMusicArt({required TickerProvider vsync, this.fadeDuration = const Duration(milliseconds: 450)}) {
    fade = AnimationController(vsync: vsync, duration: fadeDuration, value: 1)..addStatusListener(_onFade);
  }

  /// The size of the baked backdrop; the compositor scales it to the screen.
  static const Size bakeSize = Size(160, 90);

  /// Blur of the bake, in its own pixels (about 80 canvas px on the screen).
  static const double bakeSigma = 6;

  final Duration fadeDuration;

  /// 0 (the previous images) to 1 (the current ones); at rest it is 1.
  late final AnimationController fade;

  ui.Image? _cover;
  ui.Image? _backdrop;
  ui.Image? _prevCover;
  ui.Image? _prevBackdrop;

  /// The cover and the backdrop of the current song (null: none, or not loaded yet).
  ui.Image? get cover => _cover;
  ui.Image? get backdrop => _backdrop;
  ui.Image? get previousCover => _prevCover;
  ui.Image? get previousBackdrop => _prevBackdrop;

  ImageProvider? _provider;
  Object? _key;
  bool _shown = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _gen = 0;
  bool _disposed = false;

  /// How many backdrops were baked (tests).
  @visibleForTesting
  static int debugBakes = 0;

  /// Test hook: the provider used for [path] instead of the server one.
  @visibleForTesting
  static ImageProvider? Function(String? path)? debugProvider;

  /// The cover of [item] at [side] canvas pixels, or null when it has none.
  static ImageProvider? providerFor(
    BuildContext context, {
    required MediaServerClient? client,
    required String? imagePath,
    required double side,
  }) {
    if (imagePath == null || imagePath.isEmpty) return null;
    final hook = debugProvider;
    if (hook != null) return hook(imagePath);
    return OptimizedMediaImage.serverImageProvider(
      context,
      client: client,
      imagePath: imagePath,
      width: side,
      height: side,
      imageType: ImageType.square,
    );
  }

  /// Whether the picture with [key] is the one shown (or on its way).
  bool isShowing(Object? key) => _shown && key == _key;

  /// Shows [provider] (null: no cover). [key] identifies the picture (the
  /// image path): the same key keeps what is shown.
  void show(BuildContext context, ImageProvider? provider, {Object? key}) {
    if (_disposed) return;
    if (_shown && key == _key) return;
    _shown = true;
    _key = key;
    _provider = provider;
    _unlisten();
    final gen = ++_gen;
    if (provider == null) {
      _showNone(gen);
      return;
    }
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (gen != _gen || _disposed) {
          info.dispose();
          return;
        }
        _unlisten();
        final source = info.image.clone();
        info.dispose();
        unawaited(_load(gen, source));
      },
      // A picture that already failed reports it inside addListener.
      onError: (_, _) => _showNone(gen),
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  /// No cover for the song of [gen]. Not at once: [show] runs while the page builds, and listeners rebuild.
  void _showNone(int gen) {
    scheduleMicrotask(() {
      if (gen != _gen || _disposed) return;
      _unlisten();
      _swap(null, null);
    });
  }

  Future<void> _load(int gen, ui.Image source) async {
    ui.Image? baked;
    try {
      baked = await bake(source);
    } catch (_) {
      baked = null;
    }
    if (gen != _gen || _disposed) {
      source.dispose();
      baked?.dispose();
      return;
    }
    _swap(source, baked);
  }

  void _swap(ui.Image? cover, ui.Image? backdrop) {
    _releasePrevious();
    _prevCover = _cover;
    _prevBackdrop = _backdrop;
    _cover = cover;
    _backdrop = backdrop;
    if (_prevCover == null && _prevBackdrop == null && cover == null && backdrop == null) return;
    // The first picture of the page fades in from the page's own black; later ones from the picture before.
    fade.value = 0;
    fade.forward();
    notifyListeners();
  }

  void _onFade(AnimationStatus status) {
    if (status == AnimationStatus.completed) _releasePrevious();
  }

  void _releasePrevious() {
    _prevCover?.dispose();
    _prevBackdrop?.dispose();
    _prevCover = null;
    _prevBackdrop = null;
  }

  void _unlisten() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  /// [source] cover-fitted into [bakeSize], blurred and darkened: the page's
  /// backdrop, as one small bitmap.
  static Future<ui.Image> bake(ui.Image source) async {
    final w = bakeSize.width;
    final h = bakeSize.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rect = Offset.zero & bakeSize;
    canvas.drawRect(rect, Paint()..color = const Color(0xFF000000));
    // The cover is scaled to fill the width of the 16:9 box (and cropped top and bottom, never stretched), a
    // little past it so the blur has no edges to bleed black from.
    canvas.saveLayer(
      rect,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: bakeSigma, sigmaY: bakeSigma, tileMode: TileMode.mirror),
    );
    final scale = math.max(w / source.width, h / source.height) * 1.15;
    final dw = source.width * scale;
    final dh = source.height * scale;
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    // The darkening: the whole bitmap, and more toward the bottom (where the controls sit).
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x73000000), Color(0xA6000000), Color(0xE6000000)],
          stops: [0, 0.55, 1],
        ).createShader(rect),
    );
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(w.round(), h.round());
      debugBakes++;
      return image;
    } finally {
      picture.dispose();
    }
  }

  /// Lets the bitmaps go (and the decoded cover out of the image cache).
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _gen++;
    _unlisten();
    _releasePrevious();
    _cover?.dispose();
    _backdrop?.dispose();
    _cover = null;
    _backdrop = null;
    final provider = _provider;
    _provider = null;
    KTvPerf.evict([provider]);
    fade.dispose();
    super.dispose();
  }
}

/// The page's backdrop: the baked bitmap of [art] filling its box, flat black
/// until there is one. A repaint boundary of its own, repainted only while
/// the cover fades.
class KTvMusicBackdrop extends StatelessWidget {
  const KTvMusicBackdrop({super.key, required this.art});

  final KTvMusicArt art;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(painter: _BackdropPainter(art), child: const SizedBox.expand()),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.art) : super(repaint: Listenable.merge([art, art.fade]));

  final KTvMusicArt art;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = const Color(0xFF050607));
    final t = Curves.easeInOut.transform(art.fade.value.clamp(0.0, 1.0));
    final previous = art.previousBackdrop;
    if (previous != null) _draw(canvas, rect, previous, art.backdrop == null ? 1 - t : 1);
    final current = art.backdrop;
    if (current != null) _draw(canvas, rect, current, t);
  }

  static void _draw(Canvas canvas, Rect rect, ui.Image image, double alpha) {
    if (alpha <= 0) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = false
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) => oldDelegate.art != art;
}

/// The cover of [art]: a square of [side] with rounded corners, never
/// stretched (cover-fitted). [fallbackIcon] shows over a dark tile while there
/// is no picture, fading in as the picture before it leaves.
class KTvMusicCover extends StatelessWidget {
  const KTvMusicCover({
    super.key,
    required this.art,
    required this.side,
    this.radius = 28,
    this.fallbackIcon,
    this.circle = false,
  });

  final KTvMusicArt art;
  final double side;
  final double radius;
  final IconData? fallbackIcon;

  /// A round portrait (an artist) instead of a rounded square.
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: side,
      height: side,
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: art,
          builder: (context, _) => CustomPaint(
            painter: _CoverPainter(art, radius: circle ? side / 2 : radius),
            child: art.cover == null && fallbackIcon != null
                ? FadeTransition(
                    opacity: art.fade,
                    child: Center(
                      child: Icon(fallbackIcon, size: side * 0.28, color: const Color(0x66FFFFFF)),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.art, {required this.radius}) : super(repaint: art.fade);

  final KTvMusicArt art;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.clipRRect(shape);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF111113));
    final t = Curves.easeInOut.transform(art.fade.value.clamp(0.0, 1.0));
    final previous = art.previousCover;
    if (previous != null) _draw(canvas, rect, previous, art.cover == null ? 1 - t : 1);
    final current = art.cover;
    if (current != null) _draw(canvas, rect, current, t);
  }

  static void _draw(Canvas canvas, Rect rect, ui.Image image, double alpha) {
    if (alpha <= 0) return;
    final src = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, src, rect.size);
    final from = Alignment.center.inscribe(fitted.source, Offset.zero & src);
    canvas.drawImageRect(
      image,
      from,
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
  }

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) => oldDelegate.art != art || oldDelegate.radius != radius;
}

/// Artwork request for a [MediaItem]'s own cover.
ImageProvider? kTvMusicCoverOf(BuildContext context, MediaItem item, MediaServerClient? client, double side) =>
    KTvMusicArt.providerFor(context, client: client, imagePath: item.thumbPath, side: side);
