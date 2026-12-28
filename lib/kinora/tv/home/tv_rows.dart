import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../services/settings_service.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/media_progress_bar.dart';
import '../../../widgets/placeholder_container.dart';
import '../../../widgets/rasterized_gradient.dart';
import '../../home/card_overlays.dart';
import '../../home/top10_row.dart';
import '../../resume_progress.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_home_info.dart';

/// The title (and quiet subtitle) over a row, as in the TV design: 32 / 700
/// white, a small line at 55 % under it, on the page's side padding. It steps back while another row has the D-pad
/// ([KTvRowTitleDim]).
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
        child: KTvRowTitleDim(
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
                    style: KText.callout.copyWith(fontSize: KTv.textSmall, color: KColors.textTertiary),
                  ),
                ),
            ],
          ),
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
    this.captionHeight = 0,
    this.scrollTop = KTv.rowScrollTop,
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

  /// Extra height under the cards for a caption ([KTvMediaCard.label]).
  final double captionHeight;

  /// Where the row starts on screen once focus scrolls it into view; see
  /// [KTvRowHost.scrollTop].
  final double scrollTop;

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
      scrollTop: scrollTop,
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
              height: cardHeight + captionHeight + 2 * KTv.focusBleed,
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
    this.square = false,
    this.localFilePath,
    this.continueOverlay = false,
    this.focusNode,
    this.width,
    this.height,
    this.label = false,
    this.onFocused,
    this.titled = false,
    this.continueCaption = false,
    this.newLabel = false,
  });

  final MediaItem item;
  final MediaServerClient? client;

  /// Position in the enclosing row; null for a card in a grid (give it a
  /// [focusNode] instead).
  final int? index;
  final VoidCallback onSelect;
  final bool wide;
  final bool square;
  final String? localFilePath;

  /// Grid cards: the grid's own focus node, a size other than the row's, and
  /// the title under the artwork (the Library grid).
  final FocusNode? focusNode;
  final double? width;
  final double? height;
  final bool label;

  /// Wide card of Continue Watching: title, progress and "Siguiente episodio".
  final bool continueOverlay;

  /// The card gained focus: the Home follows it with its header and backdrop.
  final ValueChanged<MediaItem>? onFocused;

  /// Wide card of the TV Home: the title's logo (its name when it has none) inside the artwork with the progress bar
  /// under it, and one line below the card. The card says what it is on its own, without reading under it.
  final bool titled;

  /// The line below a [titled] card is Continue Watching's: "T1 · E3 · Quedan 21 min".
  final bool continueCaption;

  /// Whether the card may carry its one label ("Episodio nuevo", [KTvHomeInfo.cardLabelFor]).
  final bool newLabel;

  @override
  Widget build(BuildContext context) {
    final width = this.width ?? (wide ? KTv.wideCardW : KTv.posterW);
    final height = this.height ?? (wide ? KTv.wideCardH : (square ? width : KTv.posterH));
    final radius = BorderRadius.circular(wide ? KTv.wideRadius : KTv.posterRadius);
    final art = kinoraTvArtwork(item, wide: wide);
    final imageType = square && !wide ? ImageType.square : art.type;
    // The overlays are drawn for the 416 px card / 180 px poster at 1.5x;
    // follow larger cards.
    final scale = 1.5 * width / (wide ? KTv.wideCardW : KTv.posterW);
    final card = KTvFocusable(
      index: index,
      focusNode: focusNode,
      scrollIntoView: focusNode == null,
      borderRadius: radius,
      semanticLabel: item.displayTitle,
      onSelect: onSelect,
      onFocusChange: onFocused == null
          ? null
          : (focused) {
              if (focused) onFocused!(item);
            },
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // KTvFocusable already isolates the card behind a RepaintBoundary.
              OptimizedMediaImage(
                client: client,
                imagePath: art.path,
                localFilePath: localFilePath,
                width: width,
                height: height,
                imageType: imageType,
                fadeInDuration: const Duration(milliseconds: 120),
                placeholder: (_, _) => const PlaceholderContainer(),
                errorWidget: (_, _, _) => const PlaceholderContainer(),
              ),
              if (titled) ...[
                Positioned.fill(
                  child: _CardTitle(item: item, client: client),
                ),
                if (item.isWatched && !item.hasResumeProgress)
                  Positioned.fill(
                    child: KCardWatchOverlay(item: item, wide: wide, scale: scale),
                  ),
              ] else if (continueOverlay)
                Positioned.fill(
                  child: KContinueCardOverlay(item: item, scale: scale),
                )
              else
                Positioned.fill(
                  child: KCardWatchOverlay(item: item, wide: wide, scale: scale),
                ),
              if (newLabel)
                if (KTvHomeInfo.cardLabelFor(item, short: !wide) case final text?)
                  Positioned(left: 14, top: 14, right: 14, child: _CardLabel(text)),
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
    final caption = titled
        ? (continueCaption ? KTvHomeInfo.continueCaption(item) : KTvHomeInfo.wideCaption(item))
        : (label ? item.displayTitle : null);
    if (caption == null) return card;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          card,
          const SizedBox(height: KTv.captionGap),
          _CardCaption(caption, node: focusNode, row: index),
        ],
      ),
    );
  }
}

/// The line under a card: dim at rest, bright once the card has focus, like the mockup's grid. Listens to the card's
/// focus node, so only this text repaints when focus moves.
class _CardCaption extends StatelessWidget {
  const _CardCaption(this.text, {this.node, this.row});

  final String text;
  final FocusNode? node;

  /// Position in the enclosing row, when the card has no node of its own.
  final int? row;

  @override
  Widget build(BuildContext context) {
    final focusNode = node ?? (row == null ? null : KTvRowScope.maybeOf(context)?.focus.nodeAt(row!));
    Widget line(bool focused) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: KText.callout.copyWith(
        fontSize: KTv.textSmall,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: focused ? KColors.text : KColors.textSecondary,
      ),
    );
    if (focusNode == null) return line(false);
    return ListenableBuilder(listenable: focusNode, builder: (context, _) => line(focusNode.hasFocus));
  }
}

/// The one label of a card ("Episodio nuevo"): a dark capsule in the corner of the artwork.
class _CardLabel extends StatelessWidget {
  const _CardLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: const BoxDecoration(color: Color(0xB3000000), borderRadius: BorderRadius.all(Radius.circular(20))),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: KTv.textSmall,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              height: 1,
              color: KColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// Inside a wide card: a soft fade at the bottom, the title's logo over it and, for something started, the progress
/// bar. The fade is a strip stretched over the card: a live gradient would be shaded again on every frame of a scroll.
class _CardTitle extends StatelessWidget {
  const _CardTitle({required this.item, required this.client});

  final MediaItem item;
  final MediaServerClient? client;

  static const double _inset = 20;

  /// The logo's box: also what is asked of the server and decoded, so a card costs one small picture more.
  static const Size _logo = Size(270, 84);

  static const LinearGradient _fade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x00000000), Color(0x00000000), Color(0x73000000), Color(0xCC000000)],
    stops: [0, 0.35, 0.7, 1],
  );

  @override
  Widget build(BuildContext context) {
    final duration = item.durationMs;
    final progress = item.hasResumeProgress && duration != null && duration > 0
        ? ((item.viewOffsetMs ?? 0) / duration).clamp(0.03, 1.0)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          const RasterizedGradient(gradient: _fade),
          Positioned(
            left: _inset,
            bottom: progress == null ? _inset : 42,
            child: ExcludeSemantics(
              child: ClearLogoImage(
                client: client,
                logoPath: item.clearLogoPath,
                width: _logo.width,
                height: _logo.height,
                fallbackWidth: constraints.maxWidth - 2 * _inset,
                alignment: Alignment.bottomLeft,
                fadeInDuration: const Duration(milliseconds: 120),
                fallbackBuilder: (context) => Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    item.grandparentTitle ?? item.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      height: 1.1,
                      color: KColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (progress != null)
            Positioned(
              left: _inset,
              right: _inset,
              bottom: 18,
              child: KProgressBar(value: progress, height: 6),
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
    this.onFocused,
    this.newLabel = false,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final bool newLabel;
  final int rank;
  final int index;
  final VoidCallback onSelect;
  final ValueChanged<MediaItem>? onFocused;

  /// How far the poster covers the number's right side.
  static const double overlap = 40;

  /// The number's size is `KTv.rowRankFontSize`; the slot is as tall as the
  /// poster and as wide as the digits plus the poster.
  static double slotWidth(int rank) => KTop10Rank.of(rank, size: KTv.rowRankFontSize).width - overlap + KTv.rowPosterW;

  @override
  Widget build(BuildContext context) {
    final glyph = KTop10Rank.of(rank, size: KTv.rowRankFontSize);
    final posterLeft = glyph.width - overlap;
    return SizedBox(
      width: posterLeft + KTv.rowPosterW,
      height: KTv.rowPosterH,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The number's baseline sits on the poster's bottom edge.
          Positioned(
            left: 0,
            top: KTv.rowPosterH - glyph.baseline,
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
              child: KTvMediaCard(
                item: item,
                client: client,
                index: index,
                width: KTv.rowPosterW,
                height: KTv.rowPosterH,
                newLabel: newLabel,
                onSelect: onSelect,
                onFocused: onFocused,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
