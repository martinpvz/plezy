import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../i18n/strings.g.dart';
import 'tokens.dart';

/// "Relevo": four dots on a cross that hand off a quarter-turn each second, one
/// after another, bulging outward and brightening mid-hop. Replaces the stock
/// indeterminate spinners.
///
/// One [CustomPainter] repaints from the controller (no per-frame rebuilds);
/// the controller lives in a [SingleTickerProviderStateMixin] so it stops with
/// `TickerMode(enabled: false)`. With animations disabled it shows a static
/// cross of four dots.
class KLoader extends StatefulWidget {
  /// Smallest size the dots stay legible at; anything below is clamped.
  static const double minSize = 20;

  /// Duration of one quarter-turn cycle.
  static const Duration cycle = Duration(milliseconds: 1000);

  final double size;
  final Color color;

  /// Announced to screen readers; defaults to the shared "Loading..." string.
  final String? semanticsLabel;

  const KLoader({super.key, this.size = 32, this.color = KColors.text, this.semanticsLabel});

  /// Dot geometry for a box of [size] at [elapsedMs] into the animation. Pure,
  /// so it can be checked against the design formula.
  static List<KLoaderDot> dotsAt(double size, double elapsedMs) {
    final u = size / 40;
    final c = size / 2;
    final r = 11 * u;
    final t = cycle.inMilliseconds.toDouble();
    final k = (elapsedMs / t).floor();
    final m = elapsedMs - k * t;
    return List.generate(4, (i) {
      final q = ((m - i * 110) / 520).clamp(0.0, 1.0);
      final e = _ease(q);
      final s = math.sin(q * math.pi);
      final a = (i + k + e) * math.pi / 2 - math.pi / 2;
      final d = r + s * 3 * u;
      return KLoaderDot(Offset(c + d * math.cos(a), c + d * math.sin(a)), (3.6 + 0.8 * s) * u, 0.6 + 0.4 * s);
    });
  }

  // The prototype's polynomial easeInOutCubic (Flutter's Curves version is a bezier approximation).
  static double _ease(double t) => t < .5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;

  /// The resting cross shown when animations are disabled.
  static List<KLoaderDot> staticDots(double size) {
    final u = size / 40;
    final c = size / 2;
    return List.generate(4, (i) {
      final a = i * math.pi / 2 - math.pi / 2;
      return KLoaderDot(Offset(c + 11 * u * math.cos(a), c + 11 * u * math.sin(a)), 3.6 * u, 0.8);
    });
  }

  @override
  State<KLoader> createState() => _KLoaderState();
}

class KLoaderDot {
  final Offset center;
  final double radius;
  final double opacity;
  const KLoaderDot(this.center, this.radius, this.opacity);
}

class _KLoaderState extends State<KLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: KLoader.cycle);
  bool? _running;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    if (_running != !still) {
      _running = !still;
      if (still) {
        _controller.stop();
      } else {
        _controller.repeat();
      }
    }
    final size = math.max(widget.size, KLoader.minSize);
    return Semantics(
      label: widget.semanticsLabel ?? t.common.loading,
      container: true,
      child: ExcludeSemantics(
        // Always [size], centred: a parent that hands down a tight width (a
        // sliver adapter, a stretched column) must not blow the dots up to it.
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: SizedBox.square(
            dimension: size,
            child: RepaintBoundary(child: CustomPaint(painter: _KLoaderPainter(_controller, widget.color, still))),
          ),
        ),
      ),
    );
  }
}

class _KLoaderPainter extends CustomPainter {
  final AnimationController controller;
  final Color color;
  final bool still;
  final Paint _paint = Paint()..isAntiAlias = true;

  _KLoaderPainter(this.controller, this.color, this.still) : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    final ms = (controller.lastElapsedDuration?.inMicroseconds ?? 0) / 1000.0;
    final dots = still ? KLoader.staticDots(size.width) : KLoader.dotsAt(size.width, ms);
    for (final d in dots) {
      _paint.color = color.withValues(alpha: color.a * d.opacity);
      canvas.drawCircle(d.center, d.radius, _paint);
    }
  }

  @override
  bool shouldRepaint(_KLoaderPainter old) => old.color != color || old.still != still || old.controller != controller;
}
