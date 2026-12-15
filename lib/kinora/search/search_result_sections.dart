import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_person.dart';
import '../../media/search_hit.dart';
import '../../services/settings_service.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/media_card.dart';
import '../../widgets/media_grid_delegate.dart';
import '../../widgets/optimized_media_image.dart';
import '../kinora.dart';
import '../phone_layout.dart';

/// One section of the phone search results: every hit of one media kind, or
/// the people.
sealed class KSearchSection {
  const KSearchSection();
}

final class KMediaSection extends KSearchSection {
  KMediaSection(this.kind, this.items);
  final MediaKind kind;
  final List<MediaItem> items;
}

final class KPeopleSection extends KSearchSection {
  KPeopleSection(this.people);
  final List<MediaPerson> people;
}

/// The title of a section / filter chip of [kind], the same on every layout.
/// `clip` and `photo` rows are listed under "All" and have no label of their
/// own.
String kSearchKindLabel(MediaKind kind) => switch (kind) {
  MediaKind.movie => t.libraries.groupings.movies,
  MediaKind.show => t.libraries.groupings.shows,
  MediaKind.season => t.libraries.groupings.seasons,
  MediaKind.episode => t.libraries.groupings.episodes,
  MediaKind.artist => t.libraries.groupings.artists,
  MediaKind.album => t.libraries.groupings.albums,
  MediaKind.track => t.libraries.groupings.tracks,
  MediaKind.collection => t.libraries.tabs.collections,
  MediaKind.playlist => t.libraries.tabs.playlists,
  MediaKind.clip || MediaKind.photo || MediaKind.folder || MediaKind.unknown => kind.id,
};

/// Groups ranked [hits] into sections, ordered by each section's best-ranked
/// hit so the strongest match leads.
List<KSearchSection> groupSearchHits(List<SearchHit> hits) {
  final sections = <KSearchSection>[];
  final byKind = <MediaKind, KMediaSection>{};
  KPeopleSection? people;
  for (final hit in hits) {
    switch (hit) {
      case MediaSearchHit(:final item):
        final section = byKind[item.kind];
        if (section != null) {
          section.items.add(item);
        } else {
          final created = KMediaSection(item.kind, [item]);
          byKind[item.kind] = created;
          sections.add(created);
        }
      case PersonSearchHit(:final person):
        if (people != null) {
          people.people.add(person);
        } else {
          final created = KPeopleSection([person]);
          people = created;
          sections.add(created);
        }
    }
  }
  return sections;
}

/// Section title + horizontal shelf of results, Apple TV style.
class KSearchSectionShelf extends StatelessWidget {
  const KSearchSectionShelf({
    super.key,
    required this.section,
    required this.title,
    this.showServerName = false,
    this.libraryNameFor,
    this.onRefresh,
    this.onListRefresh,
  });

  final KSearchSection section;
  final String title;
  final bool showServerName;
  final String? Function(MediaItem item)? libraryNameFor;
  final void Function(MediaItem source)? onRefresh;
  final VoidCallback? onListRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.sectionGap - 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 10),
            child: Text(title, style: KText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          RepaintBoundary(
            child: switch (section) {
              KMediaSection(:final kind, :final items) => _MediaShelf(
                kind: kind,
                items: items,
                showServerName: showServerName,
                libraryNameFor: libraryNameFor,
                onRefresh: onRefresh,
                onListRefresh: onListRefresh,
              ),
              KPeopleSection(:final people) => _PeopleShelf(people: people),
            },
          ),
        ],
      ),
    );
  }
}

class _MediaShelf extends StatelessWidget {
  const _MediaShelf({
    required this.kind,
    required this.items,
    required this.showServerName,
    required this.libraryNameFor,
    required this.onRefresh,
    required this.onListRefresh,
  });

  final MediaKind kind;
  final List<MediaItem> items;
  final bool showServerName;
  final String? Function(MediaItem item)? libraryNameFor;
  final void Function(MediaItem source)? onRefresh;
  final VoidCallback? onListRefresh;

  CardShape get _shape => switch (kind) {
    MediaKind.episode || MediaKind.clip => CardShape.wide,
    MediaKind.artist || MediaKind.album || MediaKind.track || MediaKind.photo => CardShape.square,
    _ => CardShape.poster,
  };

  @override
  Widget build(BuildContext context) {
    final shape = _shape;
    // Tablets: the phone card scaled by cardScale (exactly 1.0 on phones).
    final k = kinoraTablet(context) ? KTablet.cardScale : 1.0;
    final cardWidth =
        switch (shape) {
          CardShape.wide => 232.0,
          CardShape.square => 142.0,
          CardShape.poster => 124.0,
        } *
        k;
    final artWidth = cardWidth - MediaCard.gridCardPadding.horizontal;
    final artHeight = switch (shape) {
      CardShape.wide => artWidth * 9 / 16,
      CardShape.square => artWidth,
      CardShape.poster => artWidth * 1.5,
    };
    final rowHeight = MediaGridDelegate.cellHeightFor(context: context, itemWidth: cardWidth, shape: shape);

    return SizedBox(
      height: rowHeight,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH - 3),
        itemCount: items.length,
        addAutomaticKeepAlives: false,
        itemExtent: cardWidth + KSpace.rowGap - 6,
        itemBuilder: (context, index) {
          final item = items[index];
          return Align(
            alignment: Alignment.topLeft,
            child: MediaCard(
              key: ValueKey(item.globalKey),
              item: item,
              width: cardWidth,
              height: artHeight,
              viewModeOverride: ViewMode.grid,
              cardShapeOverride: shape,
              showServerName: showServerName,
              libraryName: libraryNameFor?.call(item),
              onRefresh: onRefresh,
              onListRefresh: onListRefresh,
            ),
          );
        },
      ),
    );
  }
}

class _PeopleShelf extends StatelessWidget {
  const _PeopleShelf({required this.people});
  final List<MediaPerson> people;

  static const double _avatar = 84;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return SizedBox(
      height: _avatar + 10 + scaler.scale(13) * 1.25 * 2 + 4,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
        itemCount: people.length,
        addAutomaticKeepAlives: false,
        itemExtent: _avatar + 18,
        itemBuilder: (context, index) {
          final person = people[index];
          return Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: _avatar + 6,
              child: Semantics(
                button: true,
                label: person.name,
                excludeSemantics: true,
                child: Pressable(
                  onTap: () => unawaited(
                    navigateToPersonMedia(
                      context,
                      personId: person.id,
                      name: person.name,
                      thumbPath: person.thumbPath,
                      serverId: person.serverId,
                      serverName: person.serverName,
                      backend: person.backend,
                    ),
                  ),
                  child: Column(
                    children: [
                      SizedBox.square(
                        dimension: _avatar,
                        child: ClipOval(
                          child: ColoredBox(
                            color: KColors.surface,
                            child: OptimizedMediaImage(
                              client: context.tryGetMediaClientForServer(person.serverId),
                              imagePath: person.thumbPath,
                              width: _avatar,
                              height: _avatar,
                              fit: BoxFit.cover,
                              fadeInDuration: KMotion.d(context, KMotion.normal),
                              fallbackIcon: Symbols.person_rounded,
                              imageType: ImageType.avatar,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        person.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          height: 1.25,
                          color: KColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
