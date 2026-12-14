import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/library_query.dart';
import '../../media/media_filter.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../services/settings_service.dart';
import '../../utils/app_logger.dart';
import '../../widgets/media_card.dart';
import '../../widgets/media_grid_delegate.dart';
import '../../utils/media_navigation_helper.dart';
import '../kinora.dart';
import '../page_transitions.dart';
import '../phone_layout.dart';
import '../tv/browse/tv_genre_browse.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_tokens.dart';
import 'explore_genres.dart';

/// Opens the titles of one genre tile from the Search empty state.
Future<void> openGenreBrowse(BuildContext context, KExploreGenre entry) {
  return Navigator.of(context).push<void>(kinoraPageRoute<void>(context, (_) => KGenreBrowseScreen(entry: entry)));
}

/// Columns of the genre poster grid for a grid [extent] wide. Phones: exactly
/// 3. Tablets: as many as keep a poster near the phone's width times
/// [KTablet.cardScale].
@visibleForTesting
int kinoraGenreBrowseColumns(BuildContext context, double extent, double spacing) {
  const phoneColumns = 3;
  if (!kinoraTablet(context)) return phoneColumns;
  final phoneCell = (412 - 2 * (KSpace.screenH - 3) - spacing * (phoneColumns - 1)) / phoneColumns;
  final target = phoneCell * KTablet.cardScale;
  return ((extent + spacing) / (target + spacing)).round().clamp(phoneColumns, 12);
}

/// Phone page listing a library's titles in one genre (the same selection
/// the library's Genres tab hands to Browse), as a 3-column poster grid.
class KGenreBrowseScreen extends StatefulWidget {
  const KGenreBrowseScreen({super.key, required this.entry});
  final KExploreGenre entry;

  @override
  State<KGenreBrowseScreen> createState() => _KGenreBrowseScreenState();
}

class _KGenreBrowseScreenState extends State<KGenreBrowseScreen> {
  static const int _pageSize = 60;

  final List<MediaItem> _items = [];
  int _total = 0;
  bool _loading = false;
  bool _failed = false;
  int _generation = 0;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // TV pages its own grid (KTvGenreBrowse); loading here too would request
    // the first page twice.
    if (!kinoraTvLayout(context)) unawaited(_loadMore());
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  bool get _hasMore => _items.length < _total;

  LibraryQuery _query(int offset) {
    final library = widget.entry.library;
    final kind = library.kind == MediaKind.unknown ? null : library.kind;
    return LibraryQuery(
      kind: kind,
      includeKinds: kind == null ? library.defaultBrowseKinds : const [],
      offset: offset,
      limit: _pageSize,
      filters: [
        LibraryFilter(field: MediaFilterField.genre, values: [widget.entry.genre.filterValue]),
      ],
    );
  }

  Future<void> _loadMore() async {
    if (_loading) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final library = widget.entry.library;
      final page = await widget.entry.client.fetchLibraryPagedContent(
        library.id,
        query: _query(_items.length),
        libraryKind: library.kind,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.items.isEmpty ? _items.length : page.totalCount;
        _loading = false;
      });
    } catch (e) {
      appLogger.w('Genre browse failed for ${widget.entry.genre.title}', error: e);
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 800 &&
        _hasMore &&
        !_loading &&
        !_failed) {
      unawaited(_loadMore());
    }
    return false;
  }

  /// TV: the same genre selection as a D-pad poster grid.
  Widget _buildTv() {
    final entry = widget.entry;
    final library = entry.library;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KTvGenreBrowse(
            title: entry.genre.title,
            subtitle: library.title,
            loadPage: (start, _) =>
                entry.client.fetchLibraryPagedContent(library.id, query: _query(start), libraryKind: library.kind),
            clientFor: (_) => entry.client,
            onOpen: (item) => unawaited(navigateToMediaItem(context, item)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv();
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        children: [
          ScrollEdgeFade(
            top: top + 40,
            bottom: 40,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: FlatGlassScope(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(KSpace.screenH, top + 64, KSpace.screenH, 4),
                        child: Text(widget.entry.genre.title, style: KText.largeTitle),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 16),
                        child: Text(widget.entry.library.title, style: KText.callout),
                      ),
                    ),
                    _buildGrid(),
                    SliverToBoxAdapter(child: _buildFooter()),
                    SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: top + 6,
            left: 16,
            child: Semantics(
              button: true,
              label: MaterialLocalizations.of(context).backButtonTooltip,
              child: Pressable(
                onTap: () => Navigator.of(context).maybePop(),
                child: const GlassCircle(child: Icon(Symbols.chevron_left_rounded, size: 28, color: KColors.text)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH - 3),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const spacing = KSpace.rowGap - 6;
          final columns = kinoraGenreBrowseColumns(context, constraints.crossAxisExtent, spacing);
          final cellWidth = (constraints.crossAxisExtent - spacing * (columns - 1)) / columns;
          final cellHeight = MediaGridDelegate.cellHeightFor(
            context: context,
            itemWidth: cellWidth,
            shape: CardShape.poster,
          );
          final artHeight = (cellWidth - MediaCard.gridCardPadding.horizontal) * 1.5;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: cellHeight + 8,
              crossAxisSpacing: spacing,
            ),
            itemCount: _items.length,
            itemBuilder: (context, index) {
              final item = _items[index];
              return Align(
                alignment: Alignment.topLeft,
                child: MediaCard(
                  key: ValueKey(item.globalKey),
                  item: item,
                  width: cellWidth,
                  height: artHeight,
                  viewModeOverride: ViewMode.grid,
                  cardShapeOverride: CardShape.poster,
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildFooter() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: CupertinoActivityIndicator(color: KColors.text),
      );
    }
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: KSpace.screenH),
        child: Column(
          children: [
            Text(
              t.errors.unableToLoad(context: widget.entry.genre.title),
              style: KText.callout,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Pressable(
              onTap: _loadMore,
              child: GlassCapsule(child: Text(t.common.retry, style: KText.button.copyWith(fontSize: 14))),
            ),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Text(t.messages.noResultsFound, style: KText.callout, textAlign: TextAlign.center),
      );
    }
    return const SizedBox(height: 16);
  }
}
