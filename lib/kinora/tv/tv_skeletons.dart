import 'package:flutter/material.dart';

import 'tv_tokens.dart';

/// Flat dark surface skeletons for Kinora TV pages while their data loads.
/// Mirrors `_KinoraRowSkeleton` on the phone: zero animation and zero blur so
/// scrolling or loading never wakes up unnecessary raster passes.
const Color _kSkeletonFill = Color(0x14FFFFFF);

/// A horizontal row skeleton: a bar where the section title sits and a row of
/// rounded cards (plus optional caption bars under posters).
class KTvRowSkeleton extends StatelessWidget {
  const KTvRowSkeleton({
    super.key,
    this.wide = false,
    this.hasCaption = false,
    this.topGap = KTv.sectionGap,
    this.cardCount = 6,
  });

  final bool wide;
  final bool hasCaption;
  final double topGap;
  final int cardCount;

  @override
  Widget build(BuildContext context) {
    final cardW = wide ? KTv.rowWideW : KTv.rowPosterW;
    final cardH = wide ? KTv.rowWideH : KTv.rowPosterH;
    final radius = wide ? KTv.wideRadius : KTv.posterRadius;
    final card = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(radius))),
          child: SizedBox(width: cardW, height: cardH),
        ),
        if (hasCaption) ...[
          const SizedBox(height: KTv.captionGap),
          DecoratedBox(
            decoration: const BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(6))),
            child: SizedBox(width: cardW * 0.68, height: 22),
          ),
        ],
      ],
    );

    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.only(top: topGap, left: KTv.padH),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(8))),
              child: SizedBox(width: 320, height: 32),
            ),
            const SizedBox(height: KTv.titleToRow),
            SizedBox(
              height: cardH + (hasCaption ? KTv.captionHeight : 0),
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  maxWidth: double.infinity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < cardCount; i++) ...[if (i > 0) const SizedBox(width: KTv.cardGap), card],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A poster or square grid skeleton matching [KTvFocusGrid] metrics on the
/// 1920 x 1080 TV canvas.
class KTvGridSkeleton extends StatelessWidget {
  const KTvGridSkeleton({
    super.key,
    this.columns = KTv.gridColumns,
    this.rows = 2,
    this.square = false,
    this.hasCaption = true,
    this.crossSpacing = KTv.cardGap,
    this.mainSpacing = 36,
    this.topPadding = KTv.focusBleed,
    this.cardHeight,
    this.cardRadius = KTv.posterRadius,
  });

  final int columns;
  final int rows;
  final bool square;
  final bool hasCaption;
  final double crossSpacing;
  final double mainSpacing;
  final double topPadding;
  final double? cardHeight;
  final double cardRadius;

  @override
  Widget build(BuildContext context) {
    final cellW = (KTv.designWidth - 2 * KTv.padH - (columns - 1) * crossSpacing) / columns;
    final artH = cardHeight ?? (square ? cellW : cellW * 1.5);
    final card = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(cardRadius))),
          child: SizedBox(width: cellW, height: artH),
        ),
        if (hasCaption) ...[
          const SizedBox(height: KTv.captionGap),
          DecoratedBox(
            decoration: const BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(6))),
            child: SizedBox(width: cellW * 0.72, height: 22),
          ),
        ],
      ],
    );

    return ExcludeSemantics(
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxHeight: double.infinity,
          child: Padding(
            padding: EdgeInsets.fromLTRB(KTv.padH, topPadding, KTv.padH, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var r = 0; r < rows; r++) ...[
                  if (r > 0) SizedBox(height: mainSpacing),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < columns; c++) ...[if (c > 0) SizedBox(width: crossSpacing), card],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hero skeleton for [KinoraTvDetail] while metadata is still arriving.
class KTvDetailHeroSkeleton extends StatelessWidget {
  const KTvDetailHeroSkeleton({super.key});

  static Widget _bar(double width, double height, {double radius = 10}) => DecoratedBox(
    decoration: BoxDecoration(color: _kSkeletonFill, borderRadius: BorderRadius.all(Radius.circular(radius))),
    child: SizedBox(width: width, height: height),
  );

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 900,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _bar(480, 110, radius: 18),
            const SizedBox(height: 34),
            _bar(140, 22, radius: 6),
            const SizedBox(height: 12),
            _bar(380, 26, radius: 6),
            const SizedBox(height: 24),
            Row(children: [_bar(52, 30, radius: 7), const SizedBox(width: 12), _bar(78, 30, radius: 7)]),
            const SizedBox(height: 38),
            Row(
              children: [
                _bar(280, 84, radius: 42),
                const SizedBox(width: 22),
                _bar(84, 84, radius: 42),
                const SizedBox(width: 22),
                _bar(84, 84, radius: 42),
              ],
            ),
            const SizedBox(height: 30),
            _bar(720, 24, radius: 6),
            const SizedBox(height: 12),
            _bar(660, 24, radius: 6),
            const SizedBox(height: 12),
            _bar(440, 24, radius: 6),
          ],
        ),
      ),
    );
  }
}
