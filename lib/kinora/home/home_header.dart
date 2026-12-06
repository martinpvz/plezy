import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../fades.dart';
import '../glass.dart';
import '../motion.dart';

/// Fixed Home header: white Kinora K top-left, the profile avatar in a thick
/// glass ring top-right (canvas `.ring`), over a progressive-blur strip that
/// fades in once content starts passing underneath.
///
/// The strip is invisible (and not painted at all, so no backdrop sampling)
/// while the page rests at the top over the hero; it ramps in over the first
/// 140pt of scroll. Only the strip's [Opacity] rebuilds on scroll.
class KinoraHomeHeader extends StatelessWidget {
  const KinoraHomeHeader({super.key, required this.scrollController, required this.avatar, required this.logoLabel});

  final ScrollController scrollController;

  /// The avatar control (already wrapped in [KGlassAvatarRing] and its menu).
  final Widget avatar;

  /// Accessibility label for the logo.
  final String logoLabel;

  static const double contentHeight = 64;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top + contentHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + contentHeight + 36,
            child: IgnorePointer(
              // Strength, not Opacity: a backdrop blur inside an opacity layer
              // has nothing to blur. Only rebuilds over the first 140 px.
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: scrollController,
                  builder: (context, _) {
                    final offset = scrollController.hasClients ? scrollController.offset : 0.0;
                    return ProgressiveBlur(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      maxBlur: 16,
                      bands: 2,
                      tint: const Color(0x99000000),
                      strength: (offset / 140).clamp(0.0, 1.0),
                    );
                  },
                ),
              ),
            ),
          ),
          Positioned(
            left: 22,
            top: top + 20,
            child: Semantics(label: logoLabel, image: true, child: const _Logo()),
          ),
          Positioned(right: 16, top: top + 6, child: avatar),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/kinora/logo.svg', height: 26, excludeFromSemantics: true);
}

/// Real-glass variant of the settings `KAvatarRing` (one floating control, so
/// a backdrop read is fine). The canvas `.ring`: a 52pt glass disc whose 7pt rim frames a 38pt avatar.
class KGlassAvatarRing extends StatelessWidget {
  const KGlassAvatarRing({super.key, required this.child, this.size = 52, this.avatarSize = 38});

  final Widget child;
  final double size;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    return GlassSurface(
      shape: BoxShape.circle,
      blur: 12,
      saturation: 1.8,
      tint: reduced ? const Color(0xD91C1C1F) : const Color(0x59121216),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: Color(0x59000000), spreadRadius: 1),
                BoxShadow(color: Color(0x73000000), blurRadius: 4, offset: Offset(0, 1)),
              ],
            ),
            child: SizedBox.square(
              dimension: avatarSize,
              child: ClipOval(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
