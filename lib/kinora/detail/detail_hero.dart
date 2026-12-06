import 'package:flutter/material.dart';

import '../fades.dart';

/// Full-bleed detail hero (Apple TV style): [artwork] fills [height]; the
/// lower part gets a tinted [ProgressiveBlur]; [content] sits centred at the
/// bottom.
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

  /// Darkest colour of the blur band (bottom). Apple tints it with the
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
                if (pixels >= 0) return child!;
                final scale = (height - pixels) / height;
                return Transform.scale(scale: scale, alignment: Alignment.bottomCenter, child: child);
              },
              child: RepaintBoundary(child: ClipRect(child: artwork)),
            ),
          ),
          // The only heavy layer of the page: kept in its own boundary so the
          // content above it repaints independently.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height * 0.66,
            child: RepaintBoundary(child: ProgressiveBlur(maxBlur: 22, bands: 3, tint: tint)),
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
