import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'tokens.dart';

/// Liquid Glass surface.
///
/// Performance rules (keep it fluid on mid-range Android):
/// * Uses [BackdropFilter.grouped]; a [BackdropGroup] is installed at the app
///   root so every glass element on screen shares ONE backdrop read (Impeller).
///   Impeller can also run the filter once for the whole group, but only when
///   every member asks for the same filter: glass that is on screen together
///   (the tab bar, its Search circle and Home's avatar ring) must use the same
///   [blur] and [saturation]. Filters are shared instances ([filterFor]).
/// * Blur + saturation in a single composed [ui.ImageFilter].
/// * The specular rim is a cheap painted gradient stroke, not a shader.
/// * On the reduced performance tier / reduced motion it falls back to an
///   opaque-ish tint with no backdrop sampling at all.
/// * Never put glass inside a widget that rebuilds every frame; wrap the
///   moving content in a RepaintBoundary instead.
/// * Never sample the backdrop from inside scrolling content: a glass control
///   that scrolls re-reads (and re-blurs) what is behind it on every scroll
///   frame. Scrollables are wrapped in [FlatGlassScope], under which glass
///   paints a denser tint and the rim only. Real backdrop glass is for small
///   floating chrome (tab bar, search field, back/share circles, sheets,
///   player controls).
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
    this.backdrop = true,
  });

  /// More transparent variant used by the tab bar (canvas `.gn`).
  const GlassSurface.nav({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(KRadii.capsule)),
    this.shape = BoxShape.rectangle,
    this.padding,
  }) : blur = navBlur,
       saturation = navSaturation,
       tint = KColors.glassTintNav,
       rim = true,
       shadow = true,
       backdrop = true;

  /// The tab bar's glass (canvas `.gn`). Floating chrome that shares the
  /// screen with the tab bar uses the same values.
  static const double navBlur = 18;
  static const double navSaturation = 2.2;

  static final Map<(double, double), ui.ImageFilter> _filters = {};

  /// The backdrop filter for [blur] and [saturation]: one instance per pair,
  /// so glass with the same look is the same filter to the engine.
  static ui.ImageFilter filterFor(double blur, double saturation) => _filters.putIfAbsent(
    (blur, saturation),
    () => ui.ImageFilter.compose(
      outer: _saturate(saturation),
      inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
    ),
  );

  final Widget child;
  final BorderRadius borderRadius;
  final BoxShape shape;
  final double blur;
  final double saturation;
  final Color tint;
  final bool rim;
  final bool shadow;
  final EdgeInsetsGeometry? padding;

  /// Whether the surface blurs what is behind it. False where nothing Flutter
  /// draws is behind it (the Android player: the video is a native surface
  /// under a transparent Flutter view, so the filter would blur transparent
  /// pixels at the full price of a backdrop pass). The tint, rim and shadow
  /// are the same either way.
  final bool backdrop;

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

  /// Fill used instead of [tint] when there is no backdrop blur behind it
  /// ([FlatGlassScope]): denser, so controls stay legible over artwork.
  static Color flatTint(Color tint) => tint.withValues(alpha: (tint.a * 1.5 + 0.12).clamp(0.0, 0.85));

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    final flat = !reduced && FlatGlassScope.of(context);
    final isCircle = shape == BoxShape.circle;
    Widget content = padding != null ? Padding(padding: padding!, child: child) : child;

    content = DecoratedBox(
      decoration: BoxDecoration(
        color: reduced
            ? KColors.glassFallback
            : flat
            ? flatTint(tint)
            : tint,
        shape: shape,
        borderRadius: isCircle ? null : borderRadius,
      ),
      position: DecorationPosition.background,
      child: rim
          ? CustomPaint(foregroundPainter: _RimPainter(isCircle ? null : borderRadius), child: content)
          : content,
    );

    if (!reduced && !flat && backdrop) {
      final filter = filterFor(blur, saturation);
      final hasGroup = BackdropGroup.of(context) != null;
      content = hasGroup
          ? BackdropFilter.grouped(filter: filter, child: content)
          : BackdropFilter(filter: filter, child: content);
      content = isCircle ? ClipOval(child: content) : ClipRRect(borderRadius: borderRadius, child: content);
    }

    // No soft shadow on flat glass: it moves with the scroll, and over the
    // black page it would hardly show anyway.
    if (shadow && !flat) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: isCircle ? null : borderRadius,
          boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: content,
      );
    }
    return content;
  }
}

/// Marks a subtree (a scrollable's content) where [GlassSurface] must not
/// read the backdrop: it paints a denser tint and its rim instead. Wrap every
/// scroll view that carries glass controls; keep the floating chrome above it
/// outside the scope.
class FlatGlassScope extends InheritedWidget {
  const FlatGlassScope({super.key, required super.child, this.flat = true});

  /// False re-enables backdrop glass below (e.g. a floating overlay inside).
  final bool flat;

  /// Whether glass at [context] must stay flat.
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FlatGlassScope>()?.flat ?? false;

  @override
  bool updateShouldNotify(FlatGlassScope oldWidget) => oldWidget.flat != flat;
}

/// Glass circle button (back, share, search…). [size] defaults to 44.
class GlassCircle extends StatelessWidget {
  const GlassCircle({super.key, required this.child, this.size = 44, this.nav = false});
  final Widget child;
  final double size;
  final bool nav;

  @override
  Widget build(BuildContext context) {
    final inner = SizedBox.square(
      dimension: size,
      child: Center(child: child),
    );
    return nav
        ? GlassSurface.nav(shape: BoxShape.circle, child: inner)
        : GlassSurface(shape: BoxShape.circle, child: inner);
  }
}

/// Glass capsule (chips, "MÁS", pill buttons).
class GlassCapsule extends StatelessWidget {
  const GlassCapsule({
    super.key,
    required this.child,
    this.height = 34,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });
  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
    child: SizedBox(
      height: height,
      child: Padding(
        padding: padding,
        child: Center(widthFactor: 1, child: child),
      ),
    ),
  );
}

/// Specular edge: bright top-left, faint bottom-right (canvas inset shadows).
class _RimPainter extends CustomPainter {
  _RimPainter(this.radius);
  final BorderRadius? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = radius == null
        ? RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide / 2))
        : radius!.toRRect(rect);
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
