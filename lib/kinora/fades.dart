import 'package:flutter/material.dart';

import 'tokens.dart';

/// Legibility scrim behind text on artwork (the canvas' "progressive blur").
///
/// Gradient only: an eased, many-stop ramp from clear at [begin] to [tint] at
/// [end], painted as a single gradient rect. It samples nothing behind it, so
/// it costs the same whether the artwork under it is still, scrolling or
/// flying in a route transition. (It used to stack backdrop-blur bands: on a
/// 1440×3120 120 Hz panel each band was a full-width backdrop pass per frame,
/// which made Home and the detail page stutter while scrolling.)
///
/// [maxBlur] and [bands] are kept for API compatibility and ignored. Do not
/// put a [BackdropFilter] over scrolling content; real glass is reserved for
/// small floating chrome ([GlassSurface]).
class ProgressiveBlur extends StatelessWidget {
  const ProgressiveBlur({
    super.key,
    this.begin = Alignment.topCenter,
    this.end = Alignment.bottomCenter,
    this.maxBlur = 24,
    this.bands = 2,
    this.tint = const Color(0xB3000000),
    this.strength = 1,
  });

  final Alignment begin;
  final Alignment end;

  /// Ignored (the scrim no longer blurs).
  final double maxBlur;

  /// Ignored (the scrim no longer blurs).
  final int bands;
  final Color tint;

  /// 0..1: scales the tint, to fade the scrim in and out (e.g. with scroll).
  final double strength;

  /// Stops of the eased ramp (smoothstep with a soft start): no visible
  /// "edge" where the scrim begins, and most of the darkening near [end].
  static const List<double> stops = [0, 0.12, 0.25, 0.38, 0.5, 0.62, 0.75, 0.88, 1];

  /// Alpha factor (0..1) of the ramp at [t] (0..1 along begin→end).
  static double ease(double t) {
    final x = t.clamp(0.0, 1.0);
    // Smoothstep, with the first third flattened a bit more (eased gradients).
    final s = x * x * (3 - 2 * x);
    return s * (0.35 + 0.65 * x);
  }

  /// The gradient colours of a scrim toward [tint] at [strength].
  static List<Color> colorsFor(Color tint, double strength) {
    final a = tint.a * strength.clamp(0.0, 1.0);
    return [for (final t in stops) tint.withValues(alpha: a * ease(t))];
  }

  @override
  Widget build(BuildContext context) {
    final strength = this.strength.clamp(0.0, 1.0);
    if (strength <= 0 || tint.a <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: begin, end: end, colors: colorsFor(tint, strength), stops: stops),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Fades scroll content out at the top/bottom edges (canvas `.edge`/`.edgeb`)
/// so it dissolves under the glass header and tab bar.
///
/// Pages are solid [color] (black), so "fade to transparent" is painted as a
/// gradient of the page colour over the content: identical on screen, but
/// with no saveLayer. (A ShaderMask here costs a full-screen offscreen pass on
/// every scroll frame.)
class ScrollEdgeFade extends StatelessWidget {
  const ScrollEdgeFade({super.key, required this.child, this.top = 90, this.bottom = 110, this.color = KColors.bg});
  final Widget child;
  final double top;
  final double bottom;

  /// The colour of the page behind [child].
  final Color color;

  @override
  Widget build(BuildContext context) {
    final clear = color.withValues(alpha: 0);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (top > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color, clear],
                  ),
                ),
              ),
            ),
          ),
        if (bottom > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bottom,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [color, clear],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
