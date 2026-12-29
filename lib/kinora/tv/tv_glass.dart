import 'package:flutter/material.dart';

/// The glass of the phone and desktop player, for the TV's: a grey tint, lighter at the top, and a rim of light that
/// fades from the top left corner to the bottom right one.
///
/// Never a blur. On a TV the video is a native surface under Flutter's, so a blur would have nothing to read, and
/// Skia repaints the whole window for it.
///
/// A control the D-pad is on is not glass but solid white; it does not use this.
class KTvGlassDecoration extends Decoration {
  const KTvGlassDecoration({this.radius, this.bright = false});

  /// Null rounds the ends all the way: a circle or a capsule.
  final double? radius;

  /// A lighter tint: the tab that is chosen while the D-pad is somewhere else.
  final bool bright;

  static const _tint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x944A4A52), Color(0x9426262C)],
  );
  static const _brightTint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x6BFFFFFF), Color(0x47FFFFFF)],
  );
  static const _rim = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x80FFFFFF), Color(0x1FFFFFFF), Color(0x12FFFFFF), Color(0x3DFFFFFF)],
    stops: [0, 0.35, 0.7, 1],
  );
  static const double _rimWidth = 1.5;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _KTvGlassPainter(this);

  @override
  bool operator ==(Object other) => other is KTvGlassDecoration && other.radius == radius && other.bright == bright;

  @override
  int get hashCode => Object.hash(radius, bright);
}

class _KTvGlassPainter extends BoxPainter {
  _KTvGlassPainter(this.decoration);

  final KTvGlassDecoration decoration;

  /// The shaders of the last rect painted: an unmoved control makes them once.
  Rect? _rect;
  final _fill = Paint();
  final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = KTvGlassDecoration._rimWidth;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    if (rect != _rect) {
      _rect = rect;
      _fill.shader = (decoration.bright ? KTvGlassDecoration._brightTint : KTvGlassDecoration._tint).createShader(rect);
      _stroke.shader = KTvGlassDecoration._rim.createShader(rect);
    }
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(decoration.radius ?? rect.shortestSide / 2));
    canvas
      ..drawRRect(shape, _fill)
      ..drawRRect(shape.deflate(KTvGlassDecoration._rimWidth / 2), _stroke);
  }
}
