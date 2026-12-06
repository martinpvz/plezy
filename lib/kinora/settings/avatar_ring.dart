import 'package:flutter/material.dart';

/// Glass ring around a profile avatar (canvas `.ring`): a dark radial fill
/// that brightens at the edge, a hairline rim and specular highlights. Painted
/// (no backdrop sampling), so it is cheap enough for grids and list rows.
class KAvatarRing extends StatelessWidget {
  const KAvatarRing({super.key, required this.size, required this.child, this.inset});

  final double size;
  final Widget child;

  /// Gap between the ring's edge and [child]; defaults to ~11 % of [size].
  final double? inset;

  @override
  Widget build(BuildContext context) {
    final gap = inset ?? size * 0.113;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: const _RingPainter(),
        child: Padding(padding: EdgeInsets.all(gap), child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final c = rect.center;
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x59121216), Color(0x59121216), Color(0x1FFFFFFF)],
          stops: [0, 0.6, 1],
        ).createShader(rect),
    );
    // Specular: bright top-left, softer bottom-right (inset shadows).
    canvas.drawCircle(
      c,
      r - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x59FFFFFF), Color(0x0AFFFFFF), Color(0x00FFFFFF), Color(0x29FFFFFF)],
          stops: [0, 0.4, 0.6, 1],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x47FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => false;
}
