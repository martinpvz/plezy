import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// A full-box [Gradient] (radial, or any other shape [RasterizedGradient]'s
/// strip cannot hold) drawn as one small bitmap stretched over its box.
///
/// Skia shades a live gradient again every frame, and its raster cache never
/// keeps one (it scores a rect by area only), so a full-screen radial costs a
/// full-screen pass (~5 ms on the Fire TV Stick 4K Max) every time anything on
/// the page repaints. A soft gradient has no detail: it is rendered once at
/// about a quarter of the box in each direction (0.5 MB for 1920 x 1080) and
/// drawn as a bilinear-stretched image, which costs a flat textured quad.
///
/// The bitmap is shared by every box with the same gradient and size and is
/// never disposed (it is small and a frame in flight may still hold it). Until
/// it is ready, and where it cannot be made, the gradient is painted live.
class KTvBakedGradient extends StatefulWidget {
  const KTvBakedGradient({super.key, required this.gradient, this.bakeWidth = 480});

  final Gradient gradient;

  /// Width of the bitmap, in pixels; the height follows the box's aspect.
  final double bakeWidth;

  /// How many gradients were rendered (tests).
  @visibleForTesting
  static int debugBakes = 0;

  /// Forgets every bitmap (tests).
  @visibleForTesting
  static void debugClear() {
    _cache.clear();
    _pending.clear();
    debugBakes = 0;
  }

  static final Map<(Gradient, int, int), ui.Image> _cache = {};
  static final Map<(Gradient, int, int), Future<ui.Image?>> _pending = {};
  static const int _maxEntries = 16;

  static Future<ui.Image?> _bake(Gradient gradient, Size box, int width, int height) {
    final key = (gradient, width, height);
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    return _pending[key] ??= () async {
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.scale(width / box.width, height / box.height);
        final rect = Offset.zero & box;
        canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect, textDirection: TextDirection.ltr));
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(width, height);
          if (_cache.length >= _maxEntries) _cache.remove(_cache.keys.first);
          _cache[key] = image;
          debugBakes++;
          return image;
        } finally {
          picture.dispose();
        }
      } catch (_) {
        return null; // Keep painting live.
      } finally {
        unawaited(_pending.remove(key));
      }
    }();
  }

  @override
  State<KTvBakedGradient> createState() => _KTvBakedGradientState();
}

class _KTvBakedGradientState extends State<KTvBakedGradient> {
  Size? _box;
  (Gradient, int, int)? _key;
  ui.Image? _image;

  void _resolve(Size box) {
    final width = math.max(2, math.min(widget.bakeWidth, box.width).round());
    final height = math.max(2, (width * box.height / box.width).round());
    final key = (widget.gradient, width, height);
    if (key == _key && box == _box) return;
    _key = key;
    _box = box;
    _image = KTvBakedGradient._cache[key];
    if (_image != null) return;
    KTvBakedGradient._bake(widget.gradient, box, width, height).then((image) {
      if (!mounted || image == null || _key != key) return;
      setState(() => _image = image);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        if (box.isEmpty || !box.isFinite) return const SizedBox.shrink();
        _resolve(box);
        return CustomPaint(
          size: box,
          painter: _GradientPainter(image: _image, gradient: widget.gradient),
        );
      },
    );
  }
}

class _GradientPainter extends CustomPainter {
  const _GradientPainter({required this.image, required this.gradient});

  final ui.Image? image;
  final Gradient gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final image = this.image;
    if (image == null) {
      canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect, textDirection: TextDirection.ltr));
      return;
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()
        ..filterQuality = FilterQuality.low
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_GradientPainter old) => image != old.image || gradient != old.gradient;
}
