import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'tokens.dart';

/// Liquid Glass surface.
///
/// Performance rules (keep it fluid on mid-range Android):
/// * Uses [BackdropFilter.grouped]; a [BackdropGroup] is installed at the app
///   root so every glass element on screen shares ONE backdrop read (Impeller).
/// * Blur + saturation in a single composed [ui.ImageFilter].
/// * The specular rim is a cheap painted gradient stroke, not a shader.
/// * On the reduced performance tier / reduced motion it falls back to an
///   opaque-ish tint with no backdrop sampling at all.
/// * Never put glass inside a widget that rebuilds every frame; wrap the
///   moving content in a RepaintBoundary instead.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(KRadii.capsule)),
    this.shape = BoxShape.rectangle,
    this.blur = 14,
    this.saturation = 2.1,
    this.tint = KColors.glassTint,
    this.rim = true,
    this.shadow = true,
    this.padding,
  });

  /// More transparent variant used by the tab bar (canvas `.gn`).
  const GlassSurface.nav({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(KRadii.capsule)),
    this.shape = BoxShape.rectangle,
    this.padding,
  })  : blur = 18,
        saturation = 2.2,
        tint = KColors.glassTintNav,
        rim = true,
        shadow = true;

  final Widget child;
  final BorderRadius borderRadius;
  final BoxShape shape;
  final double blur;
  final double saturation;
  final Color tint;
  final bool rim;
  final bool shadow;
  final EdgeInsetsGeometry? padding;

  static ui.ColorFilter _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return ui.ColorFilter.matrix(<double>[
      r * i + s, g * i, b * i, 0, 0, //
      r * i, g * i + s, b * i, 0, 0,
      r * i, g * i, b * i + s, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    final isCircle = shape == BoxShape.circle;
    Widget content = padding != null ? Padding(padding: padding!, child: child) : child;

    content = DecoratedBox(
      decoration: BoxDecoration(color: reduced ? KColors.glassFallback : tint, shape: shape, borderRadius: isCircle ? null : borderRadius),
      position: DecorationPosition.background,
      child: rim ? CustomPaint(foregroundPainter: _RimPainter(isCircle ? null : borderRadius), child: content) : content,
    );

    if (!reduced) {
      final filter = ui.ImageFilter.compose(outer: _saturate(saturation), inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp));
      final hasGroup = BackdropGroup.of(context) != null;
      content = hasGroup ? BackdropFilter.grouped(filter: filter, child: content) : BackdropFilter(filter: filter, child: content);
      content = isCircle ? ClipOval(child: content) : ClipRRect(borderRadius: borderRadius, child: content);
    }

    if (shadow) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: isCircle ? null : borderRadius,
          boxShadow: const [BoxShadow(color: Color(0x52000000), blurRadius: 26, offset: Offset(0, 8))],
        ),
        child: content,
      );
    }
    return content;
  }
}

/// Glass circle button (back, share, search…). [size] defaults to 44.
class GlassCircle extends StatelessWidget {
  const GlassCircle({super.key, required this.child, this.size = 44, this.nav = false});
  final Widget child;
  final double size;
  final bool nav;

  @override
  Widget build(BuildContext context) {
    final inner = SizedBox.square(dimension: size, child: Center(child: child));
    return nav ? GlassSurface.nav(shape: BoxShape.circle, child: inner) : GlassSurface(shape: BoxShape.circle, child: inner);
  }
}

/// Glass capsule (chips, "MÁS", pill buttons).
class GlassCapsule extends StatelessWidget {
  const GlassCapsule({super.key, required this.child, this.height = 34, this.padding = const EdgeInsets.symmetric(horizontal: 14)});
  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
        child: SizedBox(height: height, child: Padding(padding: padding, child: Center(widthFactor: 1, child: child))),
      );
}

/// Specular edge: bright top-left, faint bottom-right (canvas inset shadows).
class _RimPainter extends CustomPainter {
  _RimPainter(this.radius);
  final BorderRadius? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = radius == null ? RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide / 2)) : radius!.toRRect(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x66FFFFFF), Color(0x14FFFFFF), Color(0x0AFFFFFF), Color(0x24FFFFFF)],
        stops: [0, 0.35, 0.7, 1],
      ).createShader(rect);
    canvas.drawRRect(rr.deflate(0.5), paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
}
