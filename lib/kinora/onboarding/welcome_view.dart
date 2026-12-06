import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../i18n/strings.g.dart';
import '../motion.dart';
import '../pressable.dart';
import '../splash/kinora_logo.dart';
import '../tokens.dart';

/// First-run welcome (docs/design/Bienvenida.dc.html): a slowly drifting,
/// tilted wall of poster frames behind the logo, tagline and "Get started".
/// No artwork exists before a server is connected, so the frames are painted
/// glass tiles carrying a faint K.
class KWelcomeView extends StatelessWidget {
  const KWelcomeView({super.key, required this.onStart, this.footer});

  final VoidCallback onStart;

  /// Extra content under the brand marks (errors, debug actions).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ColoredBox(
      color: KColors.bg,
      child: Stack(
        children: [
          const Positioned.fill(child: RepaintBoundary(child: _PosterWall())),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x33000000), Color(0x00000000), Color(0xCC000000), Color(0xFF000000)],
                    stops: [0, 0.25, 0.55, 0.72],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom + 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const KinoraLogo(height: 44),
                    const SizedBox(width: 12),
                    Text('Kinora', style: KText.largeTitle.copyWith(fontSize: 40, letterSpacing: -1, height: 1)),
                  ],
                ),
                const SizedBox(height: 28),
                Text(
                  t.welcome.tagline,
                  textAlign: TextAlign.center,
                  style: KText.title.copyWith(fontSize: 22, height: 1.25),
                ),
                const SizedBox(height: 12),
                Text(
                  t.welcome.subtitle,
                  textAlign: TextAlign.center,
                  style: KText.body.copyWith(fontSize: 15, color: const Color(0x99FFFFFF)),
                ),
                const SizedBox(height: 30),
                KPrimaryButton(label: t.welcome.getStarted, onPressed: onStart),
                const SizedBox(height: 22),
                const KWorksWith(),
                if (footer != null) ...[const SizedBox(height: 12), footer!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// White capsule primary button with black text (Kinora's main action).
class KPrimaryButton extends StatelessWidget {
  const KPrimaryButton({super.key, required this.label, required this.onPressed, this.height = 52});

  final String label;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Pressable(
        onTap: onPressed,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: KMotion.fast,
          child: Container(
            height: height,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xF5FFFFFF),
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6))],
            ),
            child: Text(label, style: KText.button.copyWith(fontSize: 17, color: const Color(0xFF000000))),
          ),
        ),
      ),
    );
  }
}

/// "Works with" + Plex and Jellyfin marks.
class KWorksWith extends StatelessWidget {
  const KWorksWith({super.key});

  @override
  Widget build(BuildContext context) {
    const mark = ColorFilter.mode(Color(0xD9FFFFFF), BlendMode.srcIn);
    final label = KText.caption.copyWith(fontSize: 13, color: KColors.textTertiary);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(t.welcome.worksWith, style: label),
        const SizedBox(width: 12),
        SvgPicture.asset('assets/kinora/brands/plex.svg', height: 20, colorFilter: mark, semanticsLabel: 'Plex'),
        const SizedBox(width: 12),
        SvgPicture.asset('assets/kinora/brands/jellyfin.svg', height: 14, colorFilter: mark),
        const SizedBox(width: 5),
        Text(
          'Jellyfin',
          style: label.copyWith(color: const Color(0xD9FFFFFF), fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Tilted grid of poster frames drifting diagonally, very slowly. The grid is
/// painted once (RepaintBoundary) and only translated per frame.
class _PosterWall extends StatefulWidget {
  const _PosterWall();

  @override
  State<_PosterWall> createState() => _PosterWallState();
}

class _PosterWallState extends State<_PosterWall> with SingleTickerProviderStateMixin {
  static const double _cellW = 150;
  static const double _cellH = 225;
  static const double _gap = 18;

  late final AnimationController _drift = AnimationController(vsync: this, duration: const Duration(seconds: 40));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KMotion.reduced(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final span = math.max(size.width, size.height) * 1.9;
            final wall = RepaintBoundary(
              child: CustomPaint(size: Size(span, span), painter: const _WallPainter(_cellW, _cellH, _gap)),
            );
            return OverflowBox(
              maxWidth: span,
              maxHeight: span,
              child: Transform.rotate(
                angle: -0.2,
                child: AnimatedBuilder(
                  animation: _drift,
                  // One cell period, so the loop is seamless.
                  builder: (context, child) =>
                      Transform.translate(offset: Offset(0, -_drift.value * (_cellH + _gap)), child: child),
                  child: wall,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WallPainter extends CustomPainter {
  const _WallPainter(this.w, this.h, this.gap);
  final double w;
  final double h;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final logo = Paint()..color = const Color(0x0FFFFFFF);
    final cols = (size.width / (w + gap)).ceil() + 1;
    final rows = (size.height / (h + gap)).ceil() + 1;
    for (var c = 0; c < cols; c++) {
      // Alternate columns are offset half a cell, like a staggered wall.
      final dy = c.isOdd ? -(h + gap) / 2 : 0.0;
      for (var r = 0; r < rows; r++) {
        final rect = Rect.fromLTWH(c * (w + gap), r * (h + gap) + dy, w, h);
        final rr = RRect.fromRectAndRadius(rect, const Radius.circular(12));
        final shade = ((c * 7 + r * 13) % 5) / 5;
        fill.shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(const Color(0xFF1A1A1E), const Color(0xFF26262C), shade)!, const Color(0xFF0A0A0B)],
        ).createShader(rect);
        canvas.drawRRect(rr, fill);
        rim.shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x40FFFFFF), Color(0x0AFFFFFF), Color(0x00FFFFFF), Color(0x1AFFFFFF)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(rect);
        canvas.drawRRect(rr.deflate(0.5), rim);
        final lh = h * 0.18;
        final lw = lh * KinoraLogoPath.aspectRatio;
        canvas.drawPath(KinoraLogoPath.fitted(Rect.fromCenter(center: rect.center, width: lw, height: lh)), logo);
      }
    }
  }

  @override
  bool shouldRepaint(_WallPainter old) => false;
}
