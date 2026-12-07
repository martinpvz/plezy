import 'package:flutter/material.dart';

import '../fades.dart';

/// Full-bleed detail hero (Apple TV style): [artwork] fills [height]; the
/// lower part gets a tinted scrim ([ProgressiveBlur], gradient only);
/// [content] sits centred at the bottom.
///
/// Pulling down past the top of [scrollController] stretches the artwork
/// from its bottom edge (Apple's zoom-on-overscroll). The stretch is a single
/// [Transform] driven by the controller — no rebuilds of the hero, no layout.
class KDetailHero extends StatelessWidget {
  const KDetailHero({
    super.key,
    required this.height,
    required this.scrollController,
    required this.artwork,
    required this.content,
    this.tint = const Color(0x99000000),
  });

  final double height;
  final ScrollController scrollController;
  final Widget artwork;
  final Widget content;

  /// Darkest colour of the scrim (bottom). Apple tints it with the
  /// artwork's palette; Plezy has no palette extraction, so neutral by default.
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Artwork: stretched from the bottom while overscrolled at the top.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: scrollController,
              builder: (context, child) {
                final pixels = scrollController.hasClients && scrollController.positions.length == 1
                    ? scrollController.position.pixels
                    : 0.0;
                // Always a Transform, also at scale 1: returning the bare
                // child while not overscrolled changes the tree's shape, which
                // unmounts and remounts the whole artwork (its image state and
                // first-load fade included) every time the page bounces at the
                // top.
                final scale = pixels >= 0 ? 1.0 : (height - pixels) / height;
                return Transform.scale(scale: scale, alignment: Alignment.bottomCenter, child: child);
              },
              child: RepaintBoundary(child: ClipRect(child: artwork)),
            ),
          ),
          // Legibility scrim under the title (a gradient: nothing here reads
          // the backdrop, so scrolling and the route flight stay cheap).
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height * 0.66,
            child: ProgressiveBlur(tint: tint),
          ),
          // Bottom seam: fade into the page's black so the hero has no edge.
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 64,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xFF000000)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(left: 20, right: 20, bottom: 18, child: content),
        ],
      ),
    );
  }
}
