import 'dart:async';
import 'package:flutter/services.dart';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/library_query.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/app_logger.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';

/// The three views of a TV library page, as the chips name them.
enum KTvLibraryView { recommended, explore, collections }

/// Sort of the Explore grid.
enum KTvSort { added, title }

/// One library the page can show.
class KTvLibraryOption {
  const KTvLibraryOption({required this.key, required this.title});

  /// Stable id (the library's global key).
  final String key;
  final String title;
}

/// Where a TV library page gets its data; the screen builds one per library
/// from the server client, tests pass fakes.
class KTvLibrarySource {
  const KTvLibrarySource({
    required this.loadHubs,
    required this.loadPage,
    required this.loadCollections,
    required this.clientFor,
  });

  /// The Recomendado hubs (Continue Watching first).
  final Future<List<MediaHub>> Function() loadHubs;

  /// A page of the Explore grid.
  final Future<LibraryPage<MediaItem>> Function(int start, int size, KTvSort sort) loadPage;

  /// A page of the Colecciones grid.
  final Future<LibraryPage<MediaItem>> Function(int start, int size) loadCollections;

  final MediaServerClient? Function(MediaItem item) clientFor;
}

class _Paged {
  final List<MediaItem> items = [];
  int total = 0;
  bool loading = false;
  bool failed = false;
  bool loaded = false;
  int generation = 0;

  bool get hasMore => !loaded || items.length < total;

  void reset() {
    items.clear();
    total = 0;
    loading = false;
    failed = false;
    loaded = false;
    generation++;
  }
}

/// A Películas / Series / Biblioteca page of the Kinora TV design: a big
/// title (or a compact one beside the chips on Biblioteca), the chips
/// Recomendado · Explorar · Colecciones and under them the view: hub rows, a
/// poster grid or collection cards.
///
/// D-pad: chips -> content with Down, content -> chips with Up, chips -> the
/// top bar with Up ([onFocusTopBar]). Data-less: it draws what [sourceFor]
/// loads, so it is testable without servers.
///
/// Performance: no blur, hubs and grids built lazily, artwork requested at
/// the size shown, focus is the shared transform + ring.
class KTvLibraryPage extends StatefulWidget {
  const KTvLibraryPage({
    super.key,
    required this.title,
    required this.libraries,
    required this.sourceFor,
    required this.onOpen,
    required this.onFocusTopBar,
    this.compact = false,
    this.initialView = KTvLibraryView.recommended,
    this.initialLibraryKey,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    this.onLibraryChanged,
  });

  /// "Películas", "Series" (the compact header: "Biblioteca").
  final String title;

  /// The libraries the page offers; several add a switch chip.
  final List<KTvLibraryOption> libraries;
  final KTvLibrarySource Function(String libraryKey) sourceFor;
  final void Function(MediaItem item) onOpen;
  final VoidCallback onFocusTopBar;

  /// Biblioteca: the title shares the chips' row and the grid is
  /// [KTv.gridColumns] columns
  /// with titles under the posters.
  final bool compact;
  final KTvLibraryView initialView;
  final String? initialLibraryKey;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final ValueChanged<String>? onLibraryChanged;

  @override
  State<KTvLibraryPage> createState() => KTvLibraryPageState();
}

class KTvLibraryPageState extends State<KTvLibraryPage> {
  static const int _pageSize = 60;

  final List<FocusNode> _chipNodes = [];
  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey();
  final ScrollController _hubScroll = ScrollController();
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-lib-retry');

  late KTvLibraryView _view = widget.initialView;
  KTvSort _sort = KTvSort.added;
  String? _libraryKey;
  KTvLibrarySource? _source;
  String? _sourceKey;

  final _Paged _explore = _Paged();
  final _Paged _collections = _Paged();
  List<MediaHub>? _hubs;
  bool _hubsLoading = false;
  bool _hubsFailed = false;
  int _hubsGeneration = 0;

  KTvLibraryOption? get _library {
    final key = _libraryKey ?? widget.initialLibraryKey;
    final libraries = widget.libraries;
    if (libraries.isEmpty) return null;
    return libraries.where((library) => library.key == key).firstOrNull ?? libraries.first;
  }

  KTvRowFocus _rowFocus(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'lib-$id'));

  FocusNode _chipNode(int index) {
    while (_chipNodes.length <= index) {
      _chipNodes.add(FocusNode(debugLabel: 'ktv-lib-chip-${_chipNodes.length}'));
    }
    return _chipNodes[index];
  }

  @override
  void initState() {
    super.initState();
    _nav.onTopBoundary = _focusChips;
    _nav.nudge = _nudge;
    _syncLibrary();
  }

  @override
  void didUpdateWidget(KTvLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLibrary();
  }

  @override
  void dispose() {
    for (final node in _chipNodes) {
      node.dispose();
    }
    for (final row in _rows.values) {
      row.dispose();
    }
    _retryNode.dispose();
    _hubScroll.dispose();
    super.dispose();
  }

  /// Picks the source of the library on screen and loads the open view when
  /// the library changed (or first appeared).
  void _syncLibrary() {
    final library = _library;
    if (library == null) return;
    if (_sourceKey == library.key) return;
    _sourceKey = library.key;
    _libraryKey = library.key;
    _source = widget.sourceFor(library.key);
    _hubs = null;
    _hubsLoading = false;
    _hubsFailed = false;
    _hubsGeneration++;
    _explore.reset();
    _collections.reset();
    for (final row in _rows.values) {
      row.dispose();
    }
    _rows.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadView();
    });
  }

  void _loadView() {
    switch (_view) {
      case KTvLibraryView.recommended:
        if (_hubs == null && !_hubsLoading) unawaited(_loadHubs());
      case KTvLibraryView.explore:
        if (!_explore.loaded && !_explore.loading) unawaited(_loadMore(_explore));
      case KTvLibraryView.collections:
        if (!_collections.loaded && !_collections.loading) unawaited(_loadMore(_collections));
    }
  }

  Future<void> _loadHubs() async {
    final source = _source;
    if (source == null) return;
    final generation = _hubsGeneration;
    setState(() {
      _hubsLoading = true;
      _hubsFailed = false;
    });
    try {
      final hubs = await source.loadHubs();
      if (!mounted || generation != _hubsGeneration) return;
      final shown = [
        for (final hub in hubs)
          if (hub.items.isNotEmpty) hub,
      ];
      final cw = shown.indexWhere((hub) => hub.isContinueWatchingHub);
      if (cw > 0) shown.insert(0, shown.removeAt(cw));
      setState(() {
        _hubs = shown;
        _hubsLoading = false;
      });
    } catch (e) {
      appLogger.w('TV library hubs failed', error: e);
      if (!mounted || generation != _hubsGeneration) return;
      setState(() {
        _hubsLoading = false;
        _hubsFailed = true;
      });
    }
  }

  Future<void> _loadMore(_Paged paged) async {
    final source = _source;
    if (source == null || paged.loading || !paged.hasMore) return;
    final generation = paged.generation;
    final isExplore = identical(paged, _explore);
    setState(() {
      paged.loading = true;
      paged.failed = false;
    });
    try {
      final start = paged.items.length;
      final page = isExplore
          ? await source.loadPage(start, _pageSize, _sort)
          : await source.loadCollections(start, _pageSize);
      if (!mounted || generation != paged.generation) return;
      setState(() {
        paged.items.addAll(page.items);
        paged.total = page.items.isEmpty ? paged.items.length : page.totalCount;
        paged.loading = false;
        paged.loaded = true;
      });
    } catch (e) {
      appLogger.w('TV library page failed', error: e);
      if (!mounted || generation != paged.generation) return;
      setState(() {
        paged.loading = false;
        paged.failed = true;
        // A failed first page is not "loaded": Retry (and re-opening the view)
        // must be able to ask again; hasMore is false for an empty, loaded list.
        paged.loaded = paged.items.isNotEmpty;
      });
    }
  }

  void _selectView(KTvLibraryView view) {
    if (view == _view) return;
    setState(() => _view = view);
    _loadView();
  }

  void _toggleSort() {
    setState(() {
      _sort = _sort == KTvSort.added ? KTvSort.title : KTvSort.added;
      _explore.reset();
    });
    if (_view == KTvLibraryView.explore) _loadView();
  }

  void _nextLibrary() {
    final libraries = widget.libraries;
    if (libraries.length < 2) return;
    final index = libraries.indexWhere((library) => library.key == _libraryKey);
    final next = libraries[(index + 1) % libraries.length];
    setState(() => _libraryKey = next.key);
    widget.onLibraryChanged?.call(next.key);
    _syncLibrary();
  }

  void _nudge(int dir) {
    if (!_hubScroll.hasClients) return;
    _hubScroll.jumpTo((_hubScroll.offset + dir * 500).clamp(0.0, _hubScroll.position.maxScrollExtent));
  }

  // ----------------------------------------------------------------- focus ---

  int get _viewChip => _view.index;

  void _focusChips() => _chipNode(_viewChip).requestFocus();

  /// The D-pad into the page: the chip of the open view.
  bool focusInitial() {
    final node = _chipNode(_viewChip);
    if (node.context == null) return false;
    node.requestFocus();
    return true;
  }

  /// Whether the D-pad is anywhere on the page.
  bool get hasFocus =>
      _chipNodes.any((node) => node.hasFocus) ||
      _retryNode.hasFocus ||
      (_gridKey.currentState?.hasFocus ?? false) ||
      _rows.values.any((row) => row.hasFocus);

  void _focusContent() {
    if (_contentFailed && _retryNode.context != null) {
      _retryNode.requestFocus();
      return;
    }
    switch (_view) {
      case KTvLibraryView.recommended:
        // Scrolled deep, the first hubs left the lazy list: back to the top
        // first, so focus starts on the first hub, not a middle one.
        final first = _nav.targets.isEmpty ? null : _nav.targets.first;
        if (first != null && !first.mounted && _hubScroll.hasClients && _hubScroll.offset > 0) {
          _hubScroll.jumpTo(0);
          WidgetsBinding.instance
            ..addPostFrameCallback((_) {
              if (mounted) _focusContent();
            })
            ..scheduleFrame();
          return;
        }
        for (final target in _nav.targets) {
          if (target.canFocus && target.requestFocus()) return;
        }
      case KTvLibraryView.explore || KTvLibraryView.collections:
        _gridKey.currentState?.focusInitial();
    }
  }

  bool get _contentFailed => switch (_view) {
    KTvLibraryView.recommended => _hubsFailed,
    KTvLibraryView.explore => _explore.failed && _explore.items.isEmpty,
    KTvLibraryView.collections => _collections.failed && _collections.items.isEmpty,
  };

  void _retry() {
    switch (_view) {
      case KTvLibraryView.recommended:
        unawaited(_loadHubs());
      case KTvLibraryView.explore:
        _explore.failed = false;
        unawaited(_loadMore(_explore));
      case KTvLibraryView.collections:
        _collections.failed = false;
        unawaited(_loadMore(_collections));
    }
  }

  // ----------------------------------------------------------------- build ---

  String get _sortLabel => _sort == KTvSort.added ? t.discover.recentlyAdded : t.libraries.sortLabels.title;

  Widget _header(BuildContext context) {
    final libraries = widget.libraries;
    final library = _library;
    final showSort = widget.compact || _view == KTvLibraryView.explore;
    final specs = <KTvChipSpec>[
      KTvChipSpec(
        label: t.libraries.tabs.recommended,
        selected: _view == KTvLibraryView.recommended,
        onSelect: () => _selectView(KTvLibraryView.recommended),
      ),
      KTvChipSpec(
        label: t.libraries.tabs.browse,
        selected: _view == KTvLibraryView.explore,
        onSelect: () => _selectView(KTvLibraryView.explore),
      ),
      KTvChipSpec(
        label: t.libraries.tabs.collections,
        selected: _view == KTvLibraryView.collections,
        onSelect: () => _selectView(KTvLibraryView.collections),
      ),
      if (showSort)
        KTvChipSpec(label: _sortLabel, icon: Symbols.swap_vert_rounded, trailing: true, onSelect: _toggleSort),
      if (libraries.length > 1 && library != null)
        KTvChipSpec(label: library.title, trailing: !showSort, onSelect: _nextLibrary),
    ];
    final chips = KTvChipRow(
      chips: specs,
      nodes: [for (var i = 0; i < specs.length; i++) _chipNode(i)],
      onUp: widget.onFocusTopBar,
      onDown: _focusContent,
      leading: widget.compact
          ? Padding(
              padding: const EdgeInsets.only(right: 22),
              child: KTvPageTitle(widget.title, fontSize: 52, letterSpacing: -1.5),
            )
          : null,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(KTv.padH, widget.compact ? 150 : 150, KTv.padH, 0),
      child: widget.compact
          ? chips
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [KTvPageTitle(widget.title), const SizedBox(height: 22), chips],
            ),
    );
  }

  Widget _message(String text, {bool retry = false}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: KText.title.copyWith(fontSize: 30), textAlign: TextAlign.center),
          if (retry) ...[
            const SizedBox(height: 24),
            KTvFocusable(
              focusNode: _retryNode,
              scrollIntoView: false,
              borderRadius: BorderRadius.circular(28),
              onSelect: widget.onRetry ?? _retry,
              onKeyEvent: (_, event) => _retryKey(event),
              child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(28)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                  child: Text(
                    t.common.retry,
                    style: KText.button.copyWith(fontSize: 24, color: const Color(0xFF000000)),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  KeyEventResult _retryKey(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _focusChips();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _recommendedSkeleton() => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KTvRowSkeleton(wide: true, topGap: KTv.focusBleed),
        KTvRowSkeleton(hasCaption: true),
      ],
    ),
  );

  Widget _content(BuildContext context) {
    if (widget.errorMessage != null && widget.libraries.isEmpty) {
      return _message(widget.errorMessage!, retry: widget.onRetry != null);
    }
    if (widget.libraries.isEmpty) {
      return widget.loading ? _recommendedSkeleton() : _message(t.libraries.noLibrariesFound);
    }
    return switch (_view) {
      KTvLibraryView.recommended => _recommended(context),
      KTvLibraryView.explore => _explorer(context),
      KTvLibraryView.collections => _collectionsGrid(context),
    };
  }

  Widget _recommended(BuildContext context) {
    final hubs = _hubs;
    if (_hubsFailed) return _message(t.libraries.noRecommendations, retry: true);
    if (hubs == null) return _recommendedSkeleton();
    if (hubs.isEmpty) return _message(t.libraries.noRecommendations);
    final source = _source!;
    _nav.targets = [for (final hub in hubs) _rowFocus(hub.id)];
    _nav.onTopBoundary = _focusChips;
    return ListView.builder(
      controller: _hubScroll,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.only(bottom: KTv.padV * 2),
      addAutomaticKeepAlives: false,
      itemCount: hubs.length,
      itemBuilder: (context, index) {
        final hub = hubs[index];
        final wide = hub.isContinueWatchingHub;
        return KTvCardRow(
          key: ValueKey(hub.id),
          focus: _rowFocus(hub.id),
          nav: _nav,
          title: wide ? t.discover.continueWatching : hub.title,
          itemCount: hub.items.length,
          cardHeight: wide ? KTv.rowWideH : KTv.rowPosterH,
          itemExtent: wide ? KTv.rowWideW : KTv.rowPosterW,
          captionHeight: wide ? 0 : KTv.captionHeight,
          topGap: index == 0 ? 0 : KTv.sectionGap,
          itemBuilder: (context, i) {
            final item = hub.items[i];
            return KTvMediaCard(
              item: item,
              client: source.clientFor(item),
              index: i,
              width: wide ? KTv.rowWideW : KTv.rowPosterW,
              height: wide ? KTv.rowWideH : KTv.rowPosterH,
              wide: wide,
              label: !wide,
              continueOverlay: wide,
              onSelect: () => widget.onOpen(item),
            );
          },
        );
      },
    );
  }

  Widget _footer(_Paged paged) => paged.loading && paged.items.isNotEmpty
      ? const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: CupertinoActivityIndicator(color: KColors.text, radius: 12)),
        )
      : const SizedBox.shrink();

  Widget _explorer(BuildContext context) {
    final paged = _explore;
    if (paged.failed && paged.items.isEmpty) return _message(t.libraries.noItemsMatchFilters, retry: true);
    final source = _source!;
    final columns = KTv.gridColumns;
    final gap = widget.compact ? 40.0 : KTv.cardGap;
    if (paged.items.isEmpty) {
      return paged.loaded ? _message(t.libraries.thisLibraryIsEmpty) : KTvGridSkeleton(crossSpacing: gap);
    }
    final cellW = (KTv.designWidth - 2 * KTv.padH - (columns - 1) * gap) / columns;
    final posterH = cellW * 1.5;
    return KTvFocusGrid(
      key: _gridKey,
      itemCount: paged.items.length,
      columns: columns,
      cellHeight: posterH + KTv.captionHeight,
      crossSpacing: gap,
      mainSpacing: 36,
      onTopBoundary: _focusChips,
      onNearEnd: paged.hasMore && !paged.failed ? () => unawaited(_loadMore(paged)) : null,
      footer: _footer(paged),
      itemBuilder: (context, index, node) {
        final item = paged.items[index];
        return Align(
          alignment: Alignment.topLeft,
          child: KTvMediaCard(
            key: ValueKey(item.globalKey),
            item: item,
            client: source.clientFor(item),
            focusNode: node,
            width: cellW,
            height: posterH,
            label: true,
            onSelect: () => widget.onOpen(item),
          ),
        );
      },
    );
  }

  Widget _collectionsGrid(BuildContext context) {
    final paged = _collections;
    if (paged.failed && paged.items.isEmpty) return _message(t.libraries.noCollections, retry: true);
    const columns = 4;
    const gap = 32.0;
    if (paged.items.isEmpty) {
      return paged.loaded
          ? _message(t.libraries.noCollections)
          : const KTvGridSkeleton(
              columns: columns,
              crossSpacing: gap,
              mainSpacing: gap,
              cardHeight: 300,
              hasCaption: false,
              cardRadius: 20,
            );
    }
    final source = _source!;
    const cellW = (KTv.designWidth - 2 * KTv.padH - (columns - 1) * gap) / columns;
    return KTvFocusGrid(
      key: _gridKey,
      itemCount: paged.items.length,
      columns: columns,
      cellHeight: 300,
      crossSpacing: gap,
      mainSpacing: gap,
      onTopBoundary: _focusChips,
      onNearEnd: paged.hasMore && !paged.failed ? () => unawaited(_loadMore(paged)) : null,
      footer: _footer(paged),
      itemBuilder: (context, index, node) {
        final item = paged.items[index];
        return Align(
          alignment: Alignment.topLeft,
          child: KTvCollectionCard(
            key: ValueKey(item.globalKey),
            item: item,
            client: source.clientFor(item),
            focusNode: node,
            width: cellW,
            height: 300,
            onSelect: () => widget.onOpen(item),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context),
        SizedBox(height: widget.compact ? 58 - KTv.focusBleed : 36 - KTv.focusBleed),
        Expanded(child: _content(context)),
      ],
    );
  }
}

/// A collection of the Colecciones view: artwork, the title and "N títulos"
/// over a bottom scrim, at the mockup's 22 px corners.
class KTvCollectionCard extends StatelessWidget {
  const KTvCollectionCard({
    super.key,
    required this.item,
    required this.client,
    required this.focusNode,
    required this.width,
    required this.height,
    required this.onSelect,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final FocusNode focusNode;
  final double width;
  final double height;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(KTv.featuredRadius);
    final art = kinoraTvArtwork(item, wide: true);
    final count = item.leafCount ?? item.childCount;
    return KTvFocusable(
      focusNode: focusNode,
      scrollIntoView: false,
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
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 1],
                    colors: [Color(0x00000000), Color(0xD9000000)],
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 22,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KText.section.copyWith(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                    ),
                    if (count != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          t.playlists.itemCount(count: count),
                          style: KText.callout.copyWith(fontSize: 20, color: KColors.textSecondary),
                        ),
                      ),
                  ],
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
  }
}
