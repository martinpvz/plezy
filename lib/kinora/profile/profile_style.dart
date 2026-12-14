import 'package:flutter/material.dart';

import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';

/// Pieces shared by the phone profile screens (edit profile, avatar picker,
/// avatar confirm, crop). Painted only: no backdrop filters, so they are safe
/// inside scrolling content.

/// The edit-profile page background: `radial-gradient(ellipse at 50% 0%,
/// #262a33 0%, #0c0d10 45%, #000)`.
class KProfileBackground extends StatelessWidget {
  const KProfileBackground({super.key, required this.child});

  final Widget child;

  // CSS `ellipse at 50% 0%` with the default farthest-corner size: rx = 0.707w,
  // ry = 1.41h. A radius of 0.707 (of the width) plus a vertical stretch of
  // 2h/w about the top edge gives exactly that.
  static const _gradient = RadialGradient(
    center: Alignment.topCenter,
    radius: 0.7071,
    colors: [Color(0xFF262A33), Color(0xFF0C0D10), Color(0xFF000000)],
    stops: [0, 0.45, 1],
    transform: _EllipseTransform(),
  );

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: KColors.bg, gradient: _gradient),
      child: child,
    );
  }
}

class _EllipseTransform extends GradientTransform {
  const _EllipseTransform();

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    if (bounds.width <= 0 || bounds.height <= 0) return null;
    return Matrix4.identity()
      ..translateByDouble(0, bounds.top, 0, 1)
      ..scaleByDouble(1, 2 * bounds.height / bounds.width, 1, 1)
      ..translateByDouble(0, -bounds.top, 0, 1);
  }
}

/// A solid white pill button (`Listo`, `Guardar`, `Usar este avatar`, `Usar`).
/// Greyed out and inert when [onTap] is null.
class KWhiteButton extends StatelessWidget {
  const KWhiteButton({super.key, required this.label, required this.onTap, this.height = 36, this.fontSize = 15});

  final String label;
  final VoidCallback? onTap;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.4,
        duration: KMotion.d(context, KMotion.fast),
        child: Pressable(
          onTap: onTap,
          // Shrink-wraps under loose constraints (a Row), fills a tight width
          // (the full-width Save): a bare aligned Container would not shrink.
          child: SizedBox(
            height: height,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                borderRadius: BorderRadius.all(Radius.circular(KRadii.capsule)),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: height * 0.55),
                child: Center(
                  widthFactor: 1,
                  // Fixed-height capsule: the label scale is capped and it shrinks
                  // rather than overflowing a narrow slot.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                      style: KText.button.copyWith(fontSize: fontSize, color: const Color(0xFF000000), height: 1.1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet text button (`Cancelar`, `Ahora no`).
class KTextButton extends StatelessWidget {
  const KTextButton({super.key, required this.label, required this.onTap, this.color = KColors.text});

  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.94,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
              style: KText.body.copyWith(fontSize: 16, color: color, fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ),
    );
  }
}
