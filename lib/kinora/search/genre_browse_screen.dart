import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../services/settings_service.dart';
import '../../widgets/media_card.dart';
import '../../widgets/sliver_cross_axis_layout_builder.dart';
import '../../widgets/media_grid_delegate.dart';
import '../../utils/media_navigation_helper.dart';
import '../data/k_genre_browse_controller.dart';
import '../../media/media_item.dart';
import '../kinora.dart';
import '../page_transitions.dart';
import '../phone_layout.dart';
import '../tv/browse/tv_genre_browse.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_tokens.dart';
import 'explore_genres.dart';
import '../loader.dart';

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

/// Phone page listing the titles of one genre (the same selection the
/// library's Genres tab hands to Browse, merged over every library that has it), as a 3-column poster grid.
class KGenreBrowseScreen extends StatefulWidget {
  const KGenreBrowseScreen({super.key, required this.entry});
  final KExploreGenre entry;

  @override
  State<KGenreBrowseScreen> createState() => _KGenreBrowseScreenState();
}

class _KGenreBrowseScreenState extends State<KGenreBrowseScreen> {
  /// The one paging controller both layouts render.
  late final KGenreBrowseController _controller = KGenreBrowseController.forGenre(widget.entry);

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _controller.ensureLoaded();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical && notification.metrics.extentAfter < 800 && _controller.hasMore) {
      _controller.loadMore();
    }
    return false;
  }

  /// TV: the same genre selection as a D-pad poster grid.
  Widget _buildTv() {
    final entry = widget.entry;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KTvGenreBrowse(
            title: entry.genre.title,
            subtitle: entry.librariesTitle,
            controller: _controller,
            clientFor: (item) => entry.clientForServer(item.serverId),
            onOpen: (item) => unawaited(navigateToMediaItem(context, item)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv();
    return ListenableBuilder(listenable: _controller, builder: (context, _) => _buildPhone(context));
  }

  Widget _buildPhone(BuildContext context) {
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
                        child: Text(widget.entry.librariesTitle, style: KText.callout),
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
    final items = _controller.items;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH - 3),
      // Cross-axis only: a plain SliverLayoutBuilder re-runs on every scroll tick.
      sliver: SliverCrossAxisLayoutBuilder(
        builder: (context, crossAxisExtent) {
          const spacing = KSpace.rowGap - 6;
          final columns = kinoraGenreBrowseColumns(context, crossAxisExtent, spacing);
          final cellWidth = (crossAxisExtent - spacing * (columns - 1)) / columns;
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
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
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
    if (_controller.isLoading) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: KLoader(size: 24));
    }
    if (_controller.failed) {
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
              onTap: _controller.retry,
              child: GlassCapsule(child: Text(t.common.retry, style: KText.button.copyWith(fontSize: 14))),
            ),
          ],
        ),
      );
    }
    if (_controller.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Text(t.messages.noResultsFound, style: KText.callout, textAlign: TextAlign.center),
      );
    }
    return const SizedBox(height: 16);
  }
}
