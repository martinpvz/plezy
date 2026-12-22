import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../focus/input_mode_tracker.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_person.dart';
import '../../media/search_hit.dart';
import '../../services/settings_service.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/card_inflation_budget.dart';
import '../../widgets/focusable_media_card.dart';
import '../../widgets/media_card.dart';
import '../../widgets/media_grid_delegate.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/skeleton_media_card.dart';
import '../../widgets/sliver_child_memo.dart';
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
    this.onNavigateUp,
  });

  final KSearchSection section;
  final String title;
  final bool showServerName;
  final String? Function(MediaItem item)? libraryNameFor;
  final void Function(MediaItem source)? onRefresh;
  final VoidCallback? onListRefresh;

  /// Desktop: Up from a card of this shelf (the first one on the page goes
  /// back to the sidebar's search field).
  final VoidCallback? onNavigateUp;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.sectionGap - 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 10 - _ringRoom(context)),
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
                onNavigateUp: onNavigateUp,
              ),
              KPeopleSection(:final people) => _PeopleShelf(people: people),
            },
          ),
        ],
      ),
    );
  }
}

/// Desktop: room over the cards for the keyboard ring of the focused one, which grows past the shelf's top edge.
/// Taken from the gap under the title, so nothing moves.
double _ringRoom(BuildContext context) => kinoraDesktop(context) ? 6 : 0;

/// One shelf of cards. A shelf lands in the frame its results do, and a
/// phone's results are several shelves of fresh cards: built together that was
/// ~600 widgets in one frame. Home's remedies apply here too: the row waits for
/// a [CardInflationBudget] slot (one shelf a frame), nothing is built beyond
/// the viewport, and cards come from a memo, so a rebuild of the page (the
/// keyboard moving) or a new answer with the same items costs nothing, and
/// a new answer swaps its cards a few a frame instead of all at once.
class _MediaShelf extends StatefulWidget {
  const _MediaShelf({
    required this.kind,
    required this.items,
    required this.showServerName,
    required this.libraryNameFor,
    required this.onRefresh,
    required this.onListRefresh,
    required this.onNavigateUp,
  });

  final MediaKind kind;
  final List<MediaItem> items;
  final bool showServerName;
  final String? Function(MediaItem item)? libraryNameFor;
  final void Function(MediaItem source)? onRefresh;
  final VoidCallback? onListRefresh;
  final VoidCallback? onNavigateUp;

  @override
  State<_MediaShelf> createState() => _MediaShelfState();
}

class _MediaShelfState extends State<_MediaShelf> with SkeletonUpgradeScheduler {
  final SliverChildMemo<MediaItem> _cardMemo = SliverChildMemo<MediaItem>();
  bool _admitted = false;

  CardShape get _shape => switch (widget.kind) {
    MediaKind.episode || MediaKind.clip => CardShape.wide,
    MediaKind.artist || MediaKind.album || MediaKind.track || MediaKind.photo => CardShape.square,
    _ => CardShape.poster,
  };

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final items = widget.items;
    final showServerName = widget.showServerName;
    final libraryNameFor = widget.libraryNameFor;
    final onRefresh = widget.onRefresh;
    final onListRefresh = widget.onListRefresh;
    final onNavigateUp = widget.onNavigateUp;
    final desktop = kinoraDesktop(context);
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
    final keyboardMode = InputModeTracker.isKeyboardMode(context);
    // Everything the card closures capture: a change flushes the memo.
    final epoch = (
      shape,
      cardWidth,
      artHeight,
      showServerName,
      libraryNameFor,
      onRefresh,
      onListRefresh,
      keyboardMode,
      desktop,
      onNavigateUp,
    );

    final ringRoom = _ringRoom(context);
    return SizedBox(
      height: rowHeight + ringRoom,
      child: BudgetedRow(
        show: _admitted,
        generation: 0,
        onAdmitted: () => _admitted = true,
        builder: (context) => ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(KSpace.screenH - 3, ringRoom, KSpace.screenH - 3, 0),
          itemCount: items.length,
          addAutomaticKeepAlives: false,
          // Cards inflate as they scroll in, as in a Home row, not a few
          // beyond each edge in the frame the shelf lands.
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          itemExtent: cardWidth + KSpace.rowGap - 6,
          itemBuilder: (context, index) {
            final item = items[index];
            return realizeBudgeted(
              _cardMemo,
              context,
              index,
              item,
              epoch: epoch,
              keyboardMode: keyboardMode,
              swapEpoch: epoch,
              skeleton: () => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: cardWidth, child: const SkeletonMediaCard()),
              ),
              build: () => Align(
                alignment: Alignment.topLeft,
                // Desktop: the cards take the keyboard (Down from the sidebar's
                // search field, arrows along the shelf, Enter opens).
                child: desktop
                    ? FocusableMediaCard(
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
                        onNavigateUp: onNavigateUp,
                      )
                    : MediaCard(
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
              ),
            );
          },
        ),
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
      child: BudgetedRow(
        show: false,
        generation: 0,
        onAdmitted: () {},
        builder: (context) => ListView.builder(
          scrollDirection: Axis.horizontal,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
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
      ),
    );
  }
}
