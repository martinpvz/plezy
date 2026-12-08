import 'package:flutter/widgets.dart';

/// A fade for a block of small widgets that costs no offscreen layer.
///
/// An [Opacity] (or [FadeTransition]) around a column of text, buttons and
/// badges is a group opacity: the engine renders the whole block into its own
/// render target and composites that, a multisampled allocation the size of
/// the block on the frame the fade starts. Under a [KRevealAlpha] the leaves
/// fade themselves instead: each multiplies the alpha of what it paints by
/// [of], so every draw goes straight to the target it would have gone to at
/// rest.
///
/// Leaves that cannot take an alpha (an image) use [KRevealFade], which is an
/// ordinary opacity around that one leaf.
class KRevealAlpha extends InheritedNotifier<Animation<double>> {
  const KRevealAlpha({super.key, required Animation<double> opacity, required super.child}) : super(notifier: opacity);

  /// Stops an ancestor's fade here: [of] is 1 below it. For a subtree that is
  /// already faded as a whole by a [KRevealFade].
  const KRevealAlpha.opaque({super.key, required super.child}) : super(notifier: null);

  /// The alpha (0..1) a leaf at [context] multiplies its colours by; 1 outside
  /// a reveal. The caller rebuilds on every tick of the fade.
  static double of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<KRevealAlpha>();
    return (scope?.notifier?.value ?? 1.0).clamp(0.0, 1.0);
  }

  /// The fade itself, for a leaf that drives an opacity from it. Does not
  /// subscribe [context] to ticks.
  static Animation<double>? animationOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KRevealAlpha>()?.notifier;
}

extension KRevealColor on Color {
  /// This colour with its alpha multiplied by [opacity].
  Color faded(double opacity) => opacity >= 1.0 ? this : withValues(alpha: a * opacity);
}

/// Fades one leaf with the enclosing [KRevealAlpha] through a real opacity:
/// for a leaf that paints a single image, which the engine fades without an
/// offscreen pass. Below it [KRevealAlpha.of] is 1 again.
class KRevealFade extends StatelessWidget {
  const KRevealFade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final opacity = KRevealAlpha.animationOf(context);
    if (opacity == null) return child;
    return FadeTransition(
      opacity: opacity,
      child: KRevealAlpha.opaque(child: child),
    );
  }
}
