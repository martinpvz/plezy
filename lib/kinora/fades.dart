import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'motion.dart';

/// Progressive blur: blur that ramps from 0 to [maxBlur] along [begin]→[end],
/// approximated with a few stacked, gradient-masked blur bands (cheap; a true
/// variable blur needs a shader per frame). Place it over artwork, e.g. the
/// bottom of a hero image behind its title. [tint] darkens toward [end].
class ProgressiveBlur extends StatelessWidget {
  const ProgressiveBlur({
    super.key,
    this.begin = Alignment.topCenter,
    this.end = Alignment.bottomCenter,
    this.maxBlur = 24,
    this.bands = 3,
    this.tint = const Color(0xB3000000),
    this.strength = 1,
  });

  final Alignment begin;
  final Alignment end;
  final double maxBlur;
  final int bands;
  final Color tint;

  /// 0..1: scales the blur radius and the tint, to fade the effect in and out
  /// (e.g. with scroll). Don't wrap this widget in [Opacity] for that: a
  /// backdrop filter inside an opacity layer has nothing to blur.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final strength = this.strength.clamp(0.0, 1.0);
    if (strength <= 0) return const SizedBox.shrink();
    final tint = this.tint.withValues(alpha: this.tint.a * strength);
    final reduced = KMotion.reduced(context);
    final layers = <Widget>[];
    if (!reduced) {
      for (var i = 0; i < bands; i++) {
        final start = i / bands;
        final sigma = maxBlur * strength * (i + 1) / bands;
        // The mask is painted INSIDE the backdrop layer with dstIn, so it cuts
        // the blurred copy itself. (A ShaderMask around the BackdropFilter
        // would give the filter an empty layer to read: no blur at all, for
        // the price of an extra saveLayer per band.)
        layers.add(Positioned.fill(
          child: ClipRect(
            // Each band only blurs the part of the area it shows in.
            clipper: _BandClipper(begin, end, start),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  backgroundBlendMode: BlendMode.dstIn,
                  gradient: LinearGradient(
                    begin: begin,
                    end: end,
                    colors: const [Color(0x00000000), Color(0xFF000000)],
                    stops: [start, (start + 1 / bands).clamp(0.0, 1.0)],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ));
      }
    }
    layers.add(Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: begin, end: end, colors: [tint.withValues(alpha: 0), tint])),
      ),
    ));
    return IgnorePointer(child: Stack(children: layers));
  }
}

/// The part of the area where a band that starts at [start] (0..1 along
/// [begin]→[end]) is visible. Axis-aligned gradients only; others keep the
/// whole area.
class _BandClipper extends CustomClipper<Rect> {
  const _BandClipper(this.begin, this.end, this.start);
  final Alignment begin;
  final Alignment end;
  final double start;

  @override
  Rect getClip(Size size) {
    final full = Offset.zero & size;
    final at = Alignment.lerp(begin, end, start)!.alongSize(size);
    if (begin.x == end.x && begin.y != end.y) {
      return end.y > begin.y
          ? Rect.fromLTRB(0, at.dy.floorToDouble(), size.width, size.height)
          : Rect.fromLTRB(0, 0, size.width, at.dy.ceilToDouble());
    }
    if (begin.y == end.y && begin.x != end.x) {
      return end.x > begin.x
          ? Rect.fromLTRB(at.dx.floorToDouble(), 0, size.width, size.height)
          : Rect.fromLTRB(0, 0, at.dx.ceilToDouble(), size.height);
    }
    return full;
  }

  @override
  bool shouldReclip(_BandClipper old) => old.begin != begin || old.end != end || old.start != start;
}

/// Fades scroll content out at the top/bottom edges (canvas `.edge`/`.edgeb`)
/// so it dissolves under the glass header and tab bar. Uses a single
/// ShaderMask on the scroll view (one layer, no backdrop sampling).
class ScrollEdgeFade extends StatelessWidget {
  const ScrollEdgeFade({super.key, required this.child, this.top = 90, this.bottom = 110});
  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) {
        final h = r.height <= 0 ? 1.0 : r.height;
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
          stops: [0, (top / h).clamp(0.0, 0.5), (1 - bottom / h).clamp(0.5, 1.0), 1],
        ).createShader(r);
      },
      child: child,
    );
  }
}
