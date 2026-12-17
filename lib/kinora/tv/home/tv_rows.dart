import 'package:flutter/foundation.dart' show ValueListenable;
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
import '../../home/card_overlays.dart';
import '../../home/top10_row.dart';
import '../../resume_progress.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_home_info.dart';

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

/// Tells the cards of a row whether the row holds the D-pad: the Home puts one
/// above each of its rows, and a card with no focus of its own dims a little
/// while its row is the active one. A page without it (the detail page) draws
/// no dimming.
class KTvRowActive extends InheritedWidget {
  const KTvRowActive({super.key, required this.active, required super.child});

  final ValueListenable<bool> active;

  static ValueListenable<bool>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KTvRowActive>()?.active;

  @override
  bool updateShouldNotify(KTvRowActive oldWidget) => active != oldWidget.active;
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
    this.continueCaption = false,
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

  /// Wide Continue Watching card of the TV Home: the progress bar inside the
  /// artwork's bottom and, under it, the title with "T1 · E3 · Quedan 21 min".
  final bool continueCaption;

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
              if (continueCaption)
                Positioned.fill(child: _ContinueProgress(item: item))
              else if (continueOverlay)
                Positioned.fill(
                  child: KContinueCardOverlay(item: item, scale: scale),
                )
              else
                Positioned.fill(
                  child: KCardWatchOverlay(item: item, wide: wide, scale: scale),
                ),
              // The other cards of the active row step back a little: a dark
              // tint over the card, so no layer is blended.
              if (index != null || focusNode != null)
                Positioned.fill(
                  child: _CardDim(
                    node: focusNode ?? KTvRowScope.maybeOf(context)?.focus.nodeAt(index!),
                    radius: radius,
                  ),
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
    if (!label && !continueCaption) return card;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          card,
          const SizedBox(height: KTv.captionGap),
          if (continueCaption)
            _ContinueCaption(item: item, node: focusNode, row: index)
          else
            _CardCaption(item: item, node: focusNode, row: index),
        ],
      ),
    );
  }
}

/// The title (and year) under a poster: dim at rest, bright once the card has
/// focus, like the mockup's grid. Listens to the card's focus node, so only
/// this text repaints when focus moves.
class _CardCaption extends StatelessWidget {
  const _CardCaption({required this.item, this.node, this.row});

  final MediaItem item;
  final FocusNode? node;

  /// Position in the enclosing row, when the card has no node of its own.
  final int? row;

  @override
  Widget build(BuildContext context) {
    final focusNode = node ?? (row == null ? null : KTvRowScope.maybeOf(context)?.focus.nodeAt(row!));
    Widget text(bool focused) => Text(
      item.displayTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: KText.callout.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: focused ? KColors.text : KColors.textSecondary,
      ),
    );
    if (focusNode == null) return text(false);
    return ListenableBuilder(listenable: focusNode, builder: (context, _) => text(focusNode.hasFocus));
  }
}

/// The dark tint over a card of the active row that does not have focus
/// (about the mockup's 75 % opacity over the dark page). Listens to the card's
/// node and the row's flag only, so a focus move rebuilds two small boxes.
class _CardDim extends StatelessWidget {
  const _CardDim({required this.node, required this.radius});

  final FocusNode? node;
  final BorderRadius radius;

  static const Color tint = Color(0x40000000);

  @override
  Widget build(BuildContext context) {
    final active = KTvRowActive.maybeOf(context);
    final node = this.node;
    if (active == null || node == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge([active, node]),
        builder: (context, _) => DecoratedBox(
          decoration: BoxDecoration(
            color: active.value && !node.hasFocus ? tint : const Color(0x00000000),
            borderRadius: radius,
          ),
        ),
      ),
    );
  }
}

/// Inside a Continue Watching card (Inicio2.dc.html): a soft fade at the
/// bottom and the progress bar over it, nothing else. An unstarted episode
/// (the next one) has no bar.
class _ContinueProgress extends StatelessWidget {
  const _ContinueProgress({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final duration = item.durationMs;
    if (!item.hasResumeProgress || duration == null || duration <= 0) return const SizedBox.shrink();
    final progress = ((item.viewOffsetMs ?? 0) / duration).clamp(0.03, 1.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0x00000000), Color(0xA6000000)],
              stops: [0, 0.62, 1],
            ),
          ),
        ),
        Positioned(left: 20, right: 20, bottom: 18, child: KProgressBar(value: progress, height: 6)),
      ],
    );
  }
}

/// The two lines under a Continue Watching card: the title and "T1 · E3 ·
/// Quedan 21 min" / "Quedan 48 min". Bright once the card has focus, dim
/// otherwise; listens to the card's node only.
class _ContinueCaption extends StatelessWidget {
  const _ContinueCaption({required this.item, this.node, this.row});

  final MediaItem item;
  final FocusNode? node;
  final int? row;

  @override
  Widget build(BuildContext context) {
    final focusNode = node ?? (row == null ? null : KTvRowScope.maybeOf(context)?.focus.nodeAt(row!));
    final caption = KTvHomeInfo.continueCaption(item);
    Widget lines(bool focused) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          caption.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: KText.callout.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            height: 1.2,
            color: focused ? KColors.text : const Color(0xB3FFFFFF),
          ),
        ),
        if (caption.detail != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              caption.detail!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KText.callout.copyWith(fontSize: 18, height: 1.2, color: const Color(0x99FFFFFF)),
            ),
          ),
      ],
    );
    if (focusNode == null) return lines(false);
    return ListenableBuilder(listenable: focusNode, builder: (context, _) => lines(focusNode.hasFocus));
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
  });

  final MediaItem item;
  final MediaServerClient? client;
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
