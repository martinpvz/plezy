import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/rasterized_gradient.dart';
import '../../home/featured_collection.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_rows.dart';

/// Seasonal featured collection row for [KinoraTvHome] (Christmas, Halloween,
/// seasonal hubs): framed inside an inset rounded showcase panel that sits
/// cleanly in the 660 px lower stage below the follow-focus header, reuses
/// [KSeasonSky]'s pre-baked night-sky texture (zero blur), draws the Playfair
/// Display italic serif heading, the 240 x 360 poster row with captions, and
/// a trailing focusable "Explorar todo" tile.
class KTvFeaturedCollection extends StatelessWidget {
  const KTvFeaturedCollection({
    super.key,
    required this.hub,
    required this.theme,
    required this.focus,
    required this.nav,
    required this.clientFor,
    required this.onOpen,
    this.onExplore,
    this.onFocused,
    this.scrollTop = KTv.rowScrollTop,
  });

  final MediaHub hub;
  final KSeasonTheme theme;
  final KTvRowFocus focus;
  final KTvNav nav;
  final MediaServerClient? Function(MediaItem? item) clientFor;
  final void Function(MediaItem item) onOpen;
  final VoidCallback? onExplore;
  final ValueChanged<MediaItem>? onFocused;
  final double scrollTop;

  static const double _frameInsetH = KTv.padH - 24;
  static const double _frameRadius = 28;
  static const double _innerPadH = 24;

  @override
  Widget build(BuildContext context) {
    final items = hub.items;
    final hasExplore = onExplore != null;
    final itemCount = items.length + (hasExplore ? 1 : 0);
    focus
      ..count = itemCount
      ..slot = KTv.rowPosterW + KTv.cardGap;
    final count = hub.size > items.length ? hub.size : items.length;

    return KTvRowHost(
      focus: focus,
      nav: nav,
      scrollTop: scrollTop,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_frameInsetH, KTv.sectionGap - 28, _frameInsetH, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(_frameRadius)),
            border: const Border.fromBorderSide(BorderSide(color: Color(0x28FFFFFF), width: 1.5)),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 36, offset: Offset(0, 14))],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(_frameRadius)),
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(child: KSeasonSky(theme: theme, fade: 0)),
                ),
                // A strip stretched over the card: a live gradient this size is
                // shaded again on every repaint of the page.
                const Positioned.fill(
                  child: RasterizedGradient(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x18000000), Color(0x00000000), Color(0x40000000)],
                      stops: [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _innerPadH),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  t.kinoraHome.featuredCollection.toUpperCase(),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: KTv.textSmall,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 2.4,
                                    color: Color(0xC7FFFFFF),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  '•',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: KTv.textSmall,
                                    color: Color(0x80FFFFFF),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  t.kinoraHome.seasonalCount(n: count),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: KTv.textSmall,
                                    color: Color(0xB3FFFFFF),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              theme.titleFor(hub),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Playfair Display',
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w600,
                                fontVariations: const [FontVariation('wght', 600)],
                                fontSize: 42,
                                height: 1.06,
                                color: KColors.text,
                                shadows: [Shadow(color: theme.titleGlow, blurRadius: 28)],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: KTv.rowPosterH + KTv.captionHeight + 2 * KTv.focusBleed,
                        child: ListView.builder(
                          controller: focus.scroll,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          addAutomaticKeepAlives: false,
                          addSemanticIndexes: false,
                          itemExtent: KTv.rowPosterW + KTv.cardGap,
                          padding: const EdgeInsets.fromLTRB(_innerPadH, KTv.focusBleed, 0, KTv.focusBleed),
                          itemCount: itemCount,
                          itemBuilder: (context, index) {
                            if (hasExplore && index == items.length) {
                              return Padding(
                                padding: const EdgeInsets.only(right: KTv.cardGap),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: KTvFocusable(
                                    index: index,
                                    borderRadius: const BorderRadius.all(Radius.circular(KTv.posterRadius)),
                                    semanticLabel: t.kinoraHome.exploreAll,
                                    onSelect: onExplore,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: const Color(0x24FFFFFF),
                                        borderRadius: const BorderRadius.all(Radius.circular(KTv.posterRadius)),
                                        border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                                      ),
                                      child: SizedBox(
                                        width: KTv.rowPosterW,
                                        height: KTv.rowPosterH,
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            const AppIcon(
                                              Symbols.arrow_forward_rounded,
                                              size: 40,
                                              weight: 600,
                                              color: KColors.text,
                                            ),
                                            const SizedBox(height: 14),
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 16),
                                              child: Text(
                                                t.kinoraHome.exploreAll,
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: KText.callout.copyWith(
                                                  fontSize: KTv.textSmall,
                                                  fontWeight: FontWeight.w600,
                                                  color: KColors.text,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }
                            final item = items[index];
                            return Padding(
                              padding: const EdgeInsets.only(right: KTv.cardGap),
                              child: KTvMediaCard(
                                item: item,
                                client: clientFor(item),
                                index: index,
                                width: KTv.rowPosterW,
                                height: KTv.rowPosterH,
                                label: true,
                                onFocused: onFocused,
                                onSelect: () => onOpen(item),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
