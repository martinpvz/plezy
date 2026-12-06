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
  });

  final Alignment begin;
  final Alignment end;
  final double maxBlur;
  final int bands;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    final layers = <Widget>[];
    if (!reduced) {
      for (var i = 0; i < bands; i++) {
        final start = i / bands;
        final sigma = maxBlur * (i + 1) / bands;
        layers.add(Positioned.fill(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => LinearGradient(
              begin: begin,
              end: end,
              colors: const [Color(0x00000000), Color(0xFF000000)],
              stops: [start, (start + 1 / bands).clamp(0.0, 1.0)],
            ).createShader(r),
            child: ClipRect(child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: const SizedBox.expand())),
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
