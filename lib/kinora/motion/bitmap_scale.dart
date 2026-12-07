import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Scales [child] by [scale] about its centre, as a bitmap while it moves.
///
/// Impeller rasterises glyphs for the scale they are drawn at (in steps of a
/// fraction of a percent), and keeps each of them in the glyph atlas. Text
/// under a plain animated [Transform.scale] is therefore rasterised again on
/// nearly every frame of the animation, and every press, flight or settle
/// leaves a few hundred one-off glyphs behind; once the atlas is full it is
/// rebuilt from scratch, which stalls the raster thread for 40 to 160 ms.
///
/// With [bitmap] the transform is applied as a matrix image filter instead:
/// the child is rasterised at its real size (the glyphs it already has) and
/// the picture is scaled. At rest ([scale] 1) there is no filter and no extra
/// layer, whatever [bitmap] says.
///
/// Leave [bitmap] off for a child that reads its backdrop (glass): inside the
/// filter's layer there is nothing behind it to read. See [kReadsBackdrop].
class KBitmapScale extends StatelessWidget {
  const KBitmapScale({
    super.key,
    required this.scale,
    this.bitmap = true,
    this.alignment = Alignment.center,
    this.child,
  });

  final double scale;
  final bool bitmap;
  final AlignmentGeometry alignment;
  final Widget? child;

  /// The filter for a transform by [scale]: none at rest or without [bitmap].
  static FilterQuality? filterFor(double scale, {bool bitmap = true}) =>
      bitmap && scale != 1 ? FilterQuality.low : null;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: scale,
      alignment: alignment,
      filterQuality: filterFor(scale, bitmap: bitmap),
      child: child,
    );
  }
}

/// A spring's value for a press: exactly 1 once it has come to rest next to
/// it. A spring stops within its tolerance of the target, not on it, and a
/// card left at 0.9996 would keep its text at a scale of its own.
double kRestingScale(AnimationController controller) {
  final value = controller.value;
  return !controller.isAnimating && (value - 1).abs() < 0.002 ? 1.0 : value;
}

/// Whether anything under [root] reads its backdrop (real glass).
bool kReadsBackdrop(RenderObject? root) {
  if (root == null) return false;
  var found = false;
  void visit(RenderObject node) {
    if (found) return;
    if (node is RenderBackdropFilter) {
      found = true;
      return;
    }
    node.visitChildren(visit);
  }

  visit(root);
  return found;
}
