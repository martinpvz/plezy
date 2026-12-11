import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../widgets/app_icon.dart';
import '../../home/featured_collection.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_rows.dart';

/// Seasonal featured collection row for [KinoraTvHome] (Christmas, Halloween,
/// seasonal hubs): reuses [KSeasonSky]'s pre-baked night-sky texture (zero blur),
/// draws the Playfair Display italic serif heading, the 240 x 360 poster row
/// with captions, and a trailing focusable "Explorar todo" tile.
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
  });

  final MediaHub hub;
  final KSeasonTheme theme;
  final KTvRowFocus focus;
  final KTvNav nav;
  final MediaServerClient? Function(MediaItem? item) clientFor;
  final void Function(MediaItem item) onOpen;
  final VoidCallback? onExplore;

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
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(child: KSeasonSky(theme: theme)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 88, bottom: 88),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.kinoraHome.featuredCollection.toUpperCase(),
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3.6,
                          color: Color(0xB8FFFFFF),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        theme.titleFor(hub),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Playfair Display',
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          fontVariations: const [FontVariation('wght', 600)],
                          fontSize: 64,
                          height: 1.04,
                          color: KColors.text,
                          shadows: [Shadow(color: theme.titleGlow, blurRadius: 32)],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        t.kinoraHome.seasonalCount(n: count),
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 22, color: Color(0xB3FFFFFF)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: KTv.rowPosterH + KTv.captionHeight + 2 * KTv.focusBleed,
                  child: ListView.builder(
                    controller: focus.scroll,
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    addAutomaticKeepAlives: false,
                    addSemanticIndexes: false,
                    itemExtent: KTv.rowPosterW + KTv.cardGap,
                    padding: const EdgeInsets.fromLTRB(
                      KTv.padH,
                      KTv.focusBleed,
                      KTv.padH - KTv.cardGap,
                      KTv.focusBleed,
                    ),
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
                                            fontSize: 22,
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
    );
  }
}
