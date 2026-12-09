import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../services/settings_service.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../home/card_overlays.dart';
import '../../home/top10_row.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// The title (and quiet subtitle) over a row, as in the TV design: 32 / 700
/// white, 20 at 55 % under it, on the page's side padding.
class KTvSectionTitle extends StatelessWidget {
  const KTvSectionTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
      child: Semantics(
        header: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KText.section.copyWith(fontSize: 32, letterSpacing: -0.4, height: 1.2),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KText.callout.copyWith(fontSize: 20, color: KColors.textTertiary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One horizontal row of the TV Home: a [KTvSectionTitle] over a lazily built
/// list whose cards are [KTvFocusable]s (give each its `index`).
///
/// The row is a [KTvRowHost] on [focus]: it tells the focus how many cards it
/// has, and the page scrolls so the row sits under the top bar whenever a
/// card in it gains focus. [itemExtent] fixes each slot's width (cards of one
/// size); leave it null for slots of different widths (the Top 10 numbers).
class KTvCardRow extends StatelessWidget {
  const KTvCardRow({
    super.key,
    required this.focus,
    required this.nav,
    this.title,
    this.subtitle,
    required this.itemCount,
    required this.cardHeight,
    required this.itemBuilder,
    this.itemExtent,
    this.topGap = KTv.sectionGap,
  });

  final KTvRowFocus focus;
  final KTvNav nav;

  /// Null: a row without a heading (the episodes under their season capsule).
  final String? title;
  final String? subtitle;
  final int itemCount;
  final double cardHeight;
  final double? itemExtent;
  final double topGap;

  /// Builds card [index]; the row pads it with the gap on its right.
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    focus
      ..count = itemCount
      ..slot = (itemExtent ?? KTv.wideCardW) + KTv.cardGap;
    return KTvRowHost(
      focus: focus,
      nav: nav,
      child: Padding(
        padding: EdgeInsets.only(top: (topGap - KTv.focusBleed).clamp(0, double.infinity)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(top: KTv.focusBleed),
                child: KTvSectionTitle(title: title!, subtitle: subtitle),
              ),
            SizedBox(
              height: cardHeight + 2 * KTv.focusBleed,
              child: ListView.builder(
                controller: focus.scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                addAutomaticKeepAlives: false,
                addSemanticIndexes: false,
                itemExtent: itemExtent == null ? null : itemExtent! + KTv.cardGap,
                // A card or two ahead is built and decoded before it scrolls in.
                scrollCacheExtent: const ScrollCacheExtent.pixels(KTv.wideCardW * 1.5),
                padding: const EdgeInsets.fromLTRB(KTv.padH, KTv.focusBleed, KTv.padH - KTv.cardGap, KTv.focusBleed),
                itemCount: itemCount,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(right: KTv.cardGap),
                  child: itemBuilder(context, index),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Which artwork a TV card shows for [item].
({String? path, ImageType type}) kinoraTvArtwork(MediaItem item, {required bool wide}) {
  if (!wide) {
    return (path: item.posterThumb(mode: EpisodePosterMode.seriesPoster), type: ImageType.poster);
  }
  if (item.isEpisode) {
    final thumb = item.thumbPath;
    if (thumb != null && thumb.isNotEmpty) return (path: thumb, type: ImageType.thumb);
  }
  final art = item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;
  if (art != null) return (path: art, type: ImageType.art);
  return (path: item.thumbPath, type: ImageType.thumb);
}

/// A TV card: the artwork decoded at the card's own size (never a full
/// poster), the item's watch state over it, and the TV focus. Opens the item
/// through [onSelect].
///
/// [wide] is the 16:9 Continue Watching card (title and progress inside it,
/// as on the phone); otherwise a poster.
class KTvMediaCard extends StatelessWidget {
  const KTvMediaCard({
    super.key,
    required this.item,
    required this.client,
    this.index,
    required this.onSelect,
    this.wide = false,
    this.continueOverlay = false,
    this.focusNode,
    this.width,
    this.height,
    this.label = false,
  });

  final MediaItem item;
  final MediaServerClient? client;

  /// Position in the enclosing row; null for a card in a grid (give it a
  /// [focusNode] instead).
  final int? index;
  final VoidCallback onSelect;
  final bool wide;

  /// Grid cards: the grid's own focus node, a size other than the row's, and
  /// the title under the artwork (the Library grid).
  final FocusNode? focusNode;
  final double? width;
  final double? height;
  final bool label;

  /// Wide card of Continue Watching: title, progress and "Siguiente episodio".
  final bool continueOverlay;

  @override
  Widget build(BuildContext context) {
    final width = this.width ?? (wide ? KTv.wideCardW : KTv.posterW);
    final height = this.height ?? (wide ? KTv.wideCardH : KTv.posterH);
    final radius = BorderRadius.circular(wide ? KTv.wideRadius : KTv.posterRadius);
    final art = kinoraTvArtwork(item, wide: wide);
    const scale = 1.5;
    final card = KTvFocusable(
      index: index,
      focusNode: focusNode,
      scrollIntoView: focusNode == null,
      borderRadius: radius,
      semanticLabel: item.displayTitle,
      onSelect: onSelect,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: OptimizedMediaImage(
                  client: client,
                  imagePath: art.path,
                  width: width,
                  height: height,
                  imageType: art.type,
                  fadeInDuration: const Duration(milliseconds: 120),
                  placeholder: (_, _) => const PlaceholderContainer(),
                  errorWidget: (_, _, _) => const PlaceholderContainer(),
                ),
              ),
              if (continueOverlay)
                Positioned.fill(
                  child: KContinueCardOverlay(item: item, scale: scale),
                )
              else
                Positioned.fill(
                  child: KCardWatchOverlay(item: item, wide: wide, scale: scale),
                ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!label) return card;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          card,
          const SizedBox(height: 14),
          Text(
            item.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KText.callout.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: KColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One Top 10 slot: the big outlined rank number with the poster over its
/// right side ([KTop10Rank] at the TV's size), the poster a [KTvMediaCard].
class KTvTop10Item extends StatelessWidget {
  const KTvTop10Item({
    super.key,
    required this.item,
    required this.client,
    required this.rank,
    required this.index,
    required this.onSelect,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final int rank;
  final int index;
  final VoidCallback onSelect;

  /// How far the poster covers the number's right side.
  static const double overlap = 30;

  /// The number's size is `KTv.rankFontSize`; the slot is as tall as the
  /// poster and as wide as the digits plus the poster.
  static double slotWidth(int rank) => KTop10Rank.of(rank, size: KTv.rankFontSize).width - overlap + KTv.posterW;

  @override
  Widget build(BuildContext context) {
    final glyph = KTop10Rank.of(rank, size: KTv.rankFontSize);
    final posterLeft = glyph.width - overlap;
    return SizedBox(
      width: posterLeft + KTv.posterW,
      height: KTv.posterH,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The number's baseline sits on the poster's bottom edge.
          Positioned(
            left: 0,
            top: KTv.posterH - glyph.baseline,
            width: glyph.width,
            height: glyph.height,
            child: ExcludeSemantics(
              child: RepaintBoundary(child: CustomPaint(painter: KTop10RankPainter(glyph), willChange: false)),
            ),
          ),
          Positioned(
            left: posterLeft,
            top: 0,
            child: Semantics(
              label: '$rank',
              child: KTvMediaCard(item: item, client: client, index: index, onSelect: onSelect),
            ),
          ),
        ],
      ),
    );
  }
}
