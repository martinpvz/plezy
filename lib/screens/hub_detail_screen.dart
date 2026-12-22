import '../kinora/phone_layout.dart';
import 'dart:async';
import '../kinora/glass.dart';
import '../kinora/tokens.dart';
import '../kinora/tv/browse/tv_media_grid_page.dart';
import '../kinora/tv/tv_layout.dart';
import '../kinora/tv/tv_menu.dart';
import '../kinora/tv/tv_tokens.dart';
import '../media/catalog_item_ref.dart';
import '../media/ids.dart';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../media/library_query.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../media/media_sort.dart';
import '../services/settings_service.dart';
import '../widgets/settings_builder.dart';
import '../widgets/system_bottom_inset.dart';
import '../utils/app_logger.dart';
import '../utils/continuation_pagination_coordinator.dart';
import '../utils/error_message_utils.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/platform_detector.dart';
import '../utils/media_server_http_client.dart';
import '../utils/plex_library_section_utils.dart';
import '../utils/provider_extensions.dart';
import '../widgets/focusable_media_card.dart';
import '../widgets/media_card_sliver_layout.dart';
import '../widgets/desktop_app_bar.dart';
import '../widgets/loading_indicator_box.dart';
import '../widgets/overlay_sheet.dart';
import '../focus/focusable_action_bar.dart';
import '../focus/key_event_utils.dart';
import '../mixins/grid_focus_node_mixin.dart';
import '../mixins/paginated_item_loader.dart';
import 'libraries/sort_bottom_sheet.dart';
import 'libraries/content_state_builder.dart';
import '../mixins/refreshable.dart';
import '../i18n/strings.g.dart';
import 'focusable_detail_screen_mixin.dart';
import '../utils/sort_key.dart';

/// Screen to display full content of a recommendation hub
class HubDetailScreen extends StatefulWidget {
  final MediaHub hub;
  final Future<List<MediaItem>> Function()? loadItems;

  /// Reads the hub's titles a page at a time, as the grid is scrolled, for hubs
  /// that are not a server hub (the server's own paging cannot be asked for
  /// them). Wins over [loadItems].
  final Future<LibraryPage<MediaItem>> Function(int start, int size)? loadPage;
  final bool isInContinueWatching;
  final bool usesContinueWatchingAction;
  final VoidCallback? onRemoveFromContinueWatching;

  const HubDetailScreen({
    super.key,
    required this.hub,
    this.loadItems,
    this.loadPage,
    this.isInContinueWatching = false,
    bool? usesContinueWatchingAction,
    this.onRemoveFromContinueWatching,
  }) : usesContinueWatchingAction = usesContinueWatchingAction ?? isInContinueWatching;

  @override
  State<HubDetailScreen> createState() => _HubDetailScreenState();
}

class _HubDetailScreenState extends State<HubDetailScreen>
    with Refreshable, GridFocusNodeMixin, FocusableDetailScreenMixin, PaginatedItemLoader<MediaItem, HubDetailScreen> {
  static const int _pageSize = 200;

  List<MediaItem> _items = [];
  List<MediaItem> _filteredItems = [];
  List<MediaSort> _sortOptions = [];
  MediaSort? _selectedSort;
  bool _isSortDescending = false;
  bool _isLoading = false;
  String? _errorMessage;
  bool _replaceContinuationItems = false;
  bool _usesPaginatedLoader = false;
  bool _nextHubPageCheckScheduled = false;

  late final ContinuationPaginationCoordinator<MediaItem> _continuation = ContinuationPaginationCoordinator<MediaItem>(
    loadPage: _fetchContinuationPage,
    onPage: _applyContinuationPage,
    onStateChanged: _handleContinuationStateChanged,
    onError: (error, stackTrace) =>
        appLogger.w('Failed to finish loading hub content', error: error, stackTrace: stackTrace),
  );

  /// Key for getting a context below OverlaySheetHost
  final GlobalKey _overlayChildKey = GlobalKey();
  final FocusNode _continuationRetryFocusNode = FocusNode(debugLabel: 'hub_continuation_retry');

  @override
  bool get hasItems => _filteredItems.isNotEmpty;

  @override
  List<FocusableAction> getAppBarActions() {
    return [
      FocusableAction(icon: Symbols.swap_vert_rounded, tooltip: t.libraries.sort, onPressed: _showSortBottomSheet),
    ];
  }

  FocusNode _focusNodeForIndex(int index) => focusNodeForIndex(
    index,
    firstItemFocusNode,
    prefix: 'hub_detail_item',
    itemIdentity: _filteredItems[index].globalKey,
  );

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_scheduleNextHubPageCheck);
    _items = widget.hub.items;
    _filteredItems = widget.hub.items;
    if (widget.hub.more) {
      _loadMoreItems();
    }
    _loadSorts();
    autoFocusFirstItemAfterLoad();
  }

  @override
  void dispose() {
    scrollController.removeListener(_scheduleNextHubPageCheck);
    disposePagination();
    _continuation.dispose();
    _continuationRetryFocusNode.dispose();
    disposeFocusResources();
    super.dispose();
  }

  Future<void> _loadSorts() async {
    List<MediaSort> sorts = const [];
    try {
      // Hub ids can have various formats:
      // - /hubs/sections/1/... (Plex)
      // - /library/sections/1/all?... (Plex)
      // - /hubs/home/recentlyAdded?type=2&sectionID=1 (Plex home hubs — id in query)
      // - home.recent / library.<id>.continue (Jellyfin synthesized)
      // - continue_watching / explore:… (aggregated and catalog rows; no server)
      // Only a Plex library-scoped key names a section whose sort options can
      // be fetched; every other shape falls back to the default sorts by design.
      final hubKey = widget.hub.id;
      final sectionId = plexLibrarySectionIdFromString(hubKey);
      final serverId = widget.hub.serverId;
      if (sectionId == null) {
        appLogger.d('Hub $hubKey has no library section; using default sort options');
      } else if (serverId == null) {
        appLogger.w('Hub $hubKey names section $sectionId but has no serverId; using default sort options');
      } else {
        final client = context.tryGetMediaClientForServer(ServerId(serverId));
        sorts = client == null ? const <MediaSort>[] : await client.fetchSortOptions('$sectionId');
        appLogger.d('Loaded ${sorts.length} sorts for section $sectionId');
      }
    } catch (e, stackTrace) {
      appLogger.e('Failed to load sorts', error: e, stackTrace: stackTrace);
    }
    if (!mounted) return;
    // Sorting runs client-side over the loaded items, so offer only the
    // section sorts it can honor instead of ones that would silently fall
    // back to title order.
    final supported = [
      for (final sort in sorts)
        if (_comparatorFor(sort.key) != null) sort,
    ];
    setState(() {
      _sortOptions = supported.isNotEmpty ? supported : _getDefaultSortOptions();
    });
  }

  /// Catalog hubs (Explore View All) hold synthesized items with no library
  /// timestamps, so a Date Added sort would silently no-op — offer only the
  /// fields those items carry.
  bool get _isCatalogHub => widget.hub.items.firstOrNull?.isCatalogItem ?? false;

  List<MediaSort> _getDefaultSortOptions() {
    return [
      MediaSort(key: 'titleSort', title: t.hubDetail.title, defaultDirection: 'asc'),
      MediaSort(key: 'year', descKey: 'year:desc', title: t.hubDetail.releaseYear, defaultDirection: 'desc'),
      if (!_isCatalogHub)
        MediaSort(key: 'addedAt', descKey: 'addedAt:desc', title: t.hubDetail.dateAdded, defaultDirection: 'desc'),
      MediaSort(key: 'rating', descKey: 'rating:desc', title: t.hubDetail.rating, defaultDirection: 'desc'),
    ];
  }

  /// Orders items by the field a sort [key] names — the default sorts' keys
  /// and the Plex section sort keys alike — or null for a key naming nothing
  /// the items carry (Plex's resolution, bitrate, random or latest-episode
  /// sorts), which [_loadSorts] leaves out of the options.
  static Comparator<MediaItem>? _comparatorFor(String key) {
    Comparator<MediaItem> by(Comparable<Object> Function(MediaItem item) value) =>
        (a, b) => value(a).compareTo(value(b));
    return switch (key) {
      'titleSort' || 'title' => by((item) => foldedSortKey(item.titleSort ?? item.title ?? '')),
      'addedAt' => by((item) => item.addedAt ?? 0),
      'year' => by((item) => item.year ?? 0),
      // ISO dates order lexically; an undated item sorts by its year.
      'originallyAvailableAt' => by((item) => item.originallyAvailableAt ?? '${item.year ?? ''}'),
      'rating' => by((item) => item.rating ?? 0),
      'userRating' => by((item) => item.userRating ?? 0),
      'contentRating' => by((item) => item.contentRating ?? ''),
      'duration' => by((item) => item.durationMs ?? 0),
      'viewOffset' => by((item) => item.viewOffsetMs ?? 0),
      'viewCount' => by((item) => item.viewCount ?? 0),
      'lastViewedAt' => by((item) => item.lastViewedAt ?? 0),
      'unviewedLeafCount' => by((item) => item.unwatchedCount ?? 0),
      _ => null,
    };
  }

  void _applySort() {
    setState(() {
      _filteredItems = List.from(_items);

      final selectedSort = _selectedSort;
      if (selectedSort != null) {
        final compare = _comparatorFor(selectedSort.key) ?? _comparatorFor('titleSort')!;
        _filteredItems.sort((a, b) => _isSortDescending ? compare(b, a) : compare(a, b));
      }
    });
    _remapFocusToFocusedItem();
  }

  void _showSortBottomSheet() {
    final overlayContext = _overlayChildKey.currentContext ?? context;
    MediaSort? pendingSort = _selectedSort;
    bool pendingDescending = _isSortDescending;
    bool pendingCleared = false;
    OverlaySheetController.of(overlayContext)
        .show(
          builder: (context) => SortBottomSheet(
            sortOptions: _sortOptions,
            selectedSort: _selectedSort,
            isSortDescending: _isSortDescending,
            onSortChanged: (sort, descending) {
              pendingSort = sort;
              pendingDescending = descending;
              pendingCleared = false;
            },
            onClear: () {
              pendingSort = null;
              pendingDescending = false;
              pendingCleared = true;
            },
          ),
        )
        .then((_) {
          if (!mounted) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (pendingCleared) {
              _selectedSort = null;
              _isSortDescending = false;
              _applySort();
            } else if (pendingSort != null &&
                (pendingSort!.key != _selectedSort?.key || pendingDescending != _isSortDescending)) {
              _selectedSort = pendingSort;
              _isSortDescending = pendingDescending;
              _applySort();
            }
          });
        });
  }

  bool _shouldUsePaginatedLoader(MediaServerClient client) =>
      client.backend.usesMediaBrowserApi && widget.hub.id.endsWith('.recent');

  @override
  Future<LibraryPage<MediaItem>> fetchPage(int start, int size, AbortController? abort) async {
    final loadPage = widget.loadPage;
    if (loadPage != null) return loadPage(start, size);
    final serverId = widget.hub.serverId;
    final client = serverId == null ? null : context.tryGetMediaClientForServer(ServerId(serverId));
    if (client == null) throw StateError('No media client available for paginated hub');
    return client.fetchMoreHubItemsPage(widget.hub.id, start: start, size: size, abort: abort);
  }

  @override
  void onPageLoaded(int start, List<MediaItem> items) {
    if (!_usesPaginatedLoader || start == 0 || !mounted) return;
    _replaceItems(List.of(_items)..addAll(items));
    _scheduleNextHubPageCheck();
  }

  @override
  void onPaginationStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMoreItems() async {
    if (_isLoading) return;

    final serverId = widget.hub.serverId;
    final loader = widget.loadItems;
    if (loader == null && widget.loadPage == null && serverId == null) {
      appLogger.w('Hub has no serverId; cannot load more items for ${widget.hub.id}');
      return;
    }

    final client = serverId == null ? null : context.tryGetMediaClientForServer(ServerId(serverId));
    final usesCustomLoader = loader != null && widget.loadPage == null;
    _usesPaginatedLoader =
        widget.loadPage != null || (!usesCustomLoader && client != null && _shouldUsePaginatedLoader(client));

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      if (_usesPaginatedLoader) resetPaginationState();
    });

    try {
      List<MediaItem> items = const [];
      var totalCount = 0;
      var loadedCount = 0;
      var initialPageApplied = true;
      final applied = await _continuation.runNewGeneration(() async {
        if (_usesPaginatedLoader) {
          final result = await loadInitialPageWithStatus(_pageSize);
          initialPageApplied = result.applied;
          if (!result.applied) return;
          items = result.page.items;
          totalCount = result.page.totalCount;
          loadedCount = result.page.items.length;
        } else if (loader == null) {
          final page = client == null
              ? const LibraryPage<MediaItem>(items: [], totalCount: 0)
              : await client.fetchMoreHubItemsPage(widget.hub.id, start: 0, size: _pageSize);
          items = _applySectionFilter(page.items);
          totalCount = page.totalCount;
          loadedCount = page.items.length;
        } else {
          items = _applySectionFilter(await loader());
          totalCount = items.length;
          loadedCount = items.length;
        }
      });

      if (!mounted || !applied || !initialPageApplied) return;
      setState(() {
        _items = List.of(items);
        _filteredItems = List.of(items);
        _isLoading = false;
      });

      _applySort();
      if (!usesCustomLoader && !_usesPaginatedLoader && client != null && loadedCount < totalCount) {
        _replaceContinuationItems = !client.backend.usesMediaBrowserApi;
        if (_replaceContinuationItems) {
          _continuation.setContinuation(startIndex: 0, totalCount: 1);
        } else {
          _continuation.setContinuation(startIndex: loadedCount, totalCount: totalCount);
        }
        unawaited(_continuation.loadRemaining());
      } else if (_usesPaginatedLoader && loadedCount < totalCount) {
        _scheduleNextHubPageCheck();
      }

      appLogger.d('Loaded ${items.length} items for hub: ${widget.hub.title}');
    } catch (e, stackTrace) {
      final message = localizedLoadErrorMessage(e, stackTrace, context: widget.hub.title);
      if (!mounted) return;
      setState(() {
        _errorMessage = message;
        _isLoading = false;
      });
    }
  }

  Future<ContinuationPage<MediaItem>> _fetchContinuationPage(int startIndex) async {
    final serverId = widget.hub.serverId;
    final client = serverId == null ? null : context.tryGetMediaClientForServer(ServerId(serverId));
    if (client == null) throw StateError('No media client available for hub continuation');

    if (_replaceContinuationItems) {
      final items = _applySectionFilter(await client.fetchMoreHubItems(widget.hub.id));
      if (items.isEmpty && _items.isNotEmpty) {
        throw StateError('Hub continuation returned no items');
      }
      return ContinuationPage(items: items, totalCount: 1, consumedCount: 1);
    }

    final page = await client.fetchMoreHubItemsPage(widget.hub.id, start: startIndex, size: _pageSize);
    return ContinuationPage(
      items: _applySectionFilter(page.items),
      totalCount: page.totalCount,
      consumedCount: page.items.length,
    );
  }

  void _applyContinuationPage(ContinuationPage<MediaItem> page) {
    if (!mounted) return;
    _replaceItems(_replaceContinuationItems ? List.of(page.items) : (List.of(_items)..addAll(page.items)));
  }

  /// Swap in the merged item list and re-derive the sorted view from it.
  void _replaceItems(List<MediaItem> items) {
    setState(() {
      _items = items;
      _filteredItems = List.of(_items);
    });
    _applySort();
  }

  /// Checks for the next page once this frame is laid out. The scroll position
  /// can move before layout catches up with freshly appended items (a fling
  /// tick at the start of a frame, a drag while a page lands); measuring the
  /// extent then reads the previous end and fetches a page the user has not
  /// reached.
  void _scheduleNextHubPageCheck() {
    if (_nextHubPageCheckScheduled) return;
    _nextHubPageCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nextHubPageCheckScheduled = false;
      if (mounted) _maybeLoadNextHubPage();
    });
  }

  /// Whether the offset-paged loader has another page to request.
  bool get _canRequestNextHubPage =>
      _usesPaginatedLoader && loadedItems.length < totalSize && !isPaginationLoading && paginationError == null;

  void _maybeLoadNextHubPage() {
    if (!_canRequestNextHubPage || !scrollController.hasClients) return;
    final position = scrollController.position;
    if (position.extentAfter <= position.viewportDimension) {
      _requestNextHubPage();
    }
  }

  /// Asks again for the page that failed (the TV grid's Reintentar).
  void _retryHubPage() {
    if (_usesPaginatedLoader) {
      ensureIndexLoaded(loadedItems.length, pageSize: _pageSize);
    } else {
      unawaited(_continuation.retry());
    }
  }

  void _requestNextHubPage() {
    if (!_canRequestNextHubPage) return;
    ensureIndexLoaded(loadedItems.length, pageSize: _pageSize);
  }

  void _handleGridItemFocusChange(int index, bool hasFocus, {required bool isLastRow}) {
    trackGridItemFocus(index, hasFocus);
    if (hasFocus && isLastRow) _requestNextHubPage();
  }

  /// Reconcile all realized items, including references captured under a cover.
  void _remapFocusToFocusedItem() {
    final indices = <String, int>{for (var i = 0; i < _filteredItems.length; i++) _filteredItems[i].globalKey: i};
    reconcileGridFocusNodes(indices);
  }

  void _handleContinuationStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _retryHubContinuation() {
    if (_usesPaginatedLoader) {
      ensureIndexLoaded(loadedItems.length, pageSize: _pageSize);
    } else {
      unawaited(_continuation.retry());
    }
  }

  List<MediaItem> _applySectionFilter(List<MediaItem> items) {
    final sectionFilter = int.tryParse(widget.hub.libraryId ?? '');
    if (sectionFilter == null) return items;
    return items.where((item) => int.tryParse(item.libraryId ?? '') == sectionFilter).toList();
  }

  Future<void> _handleItemRefresh(MediaItem source) async {
    final serverId = source.serverId;
    if (serverId == null) return;

    try {
      final updated = await context.tryGetMediaClientForServer(ServerId(serverId))?.fetchItem(source.id);
      if (updated == null || !mounted) return;
      setState(() {
        final currentItemIndex = _items.indexWhere((item) => item.globalKey == source.globalKey);
        if (currentItemIndex != -1) _items[currentItemIndex] = updated;
        final currentFilteredIndex = _filteredItems.indexWhere((item) => item.globalKey == source.globalKey);
        if (currentFilteredIndex != -1) _filteredItems[currentFilteredIndex] = updated;
      });
      if (_selectedSort != null) _applySort();
    } catch (e) {
      appLogger.d('Item refresh skipped for: ${source.globalKey}', error: e);
    }
  }

  void _handleRemoveFromContinueWatching() {
    widget.onRemoveFromContinueWatching?.call();
    unawaited(_loadMoreItems());
  }

  Object? get _pageLoadError => _usesPaginatedLoader ? paginationError : _continuation.error;
  bool get _isLoadingPage => _usesPaginatedLoader ? isPaginationLoading : _continuation.isLoading;

  @override
  void refresh() {
    _loadMoreItems();
  }

  Future<void> _showTvSortMenu() async {
    final value = await showKTvMenu<String>(
      context,
      title: t.libraries.sort,
      entries: [
        for (final sort in _sortOptions)
          KTvMenuEntry(
            value: sort.key,
            label: sort.title,
            icon: _selectedSort?.key == sort.key
                ? (_isSortDescending ? Symbols.arrow_downward_rounded : Symbols.arrow_upward_rounded)
                : Symbols.swap_vert_rounded,
          ),
        if (_selectedSort != null) KTvMenuEntry(value: '_clear', label: t.common.reset, icon: Symbols.clear_rounded),
      ],
    );
    if (!mounted || value == null) return;
    if (value == '_clear') {
      _selectedSort = null;
      _isSortDescending = false;
      _applySort();
      return;
    }
    final chosen = _sortOptions.where((s) => s.key == value).firstOrNull;
    if (chosen == null) return;
    if (_selectedSort?.key == chosen.key) {
      _isSortDescending = !_isSortDescending;
    } else {
      _selectedSort = chosen;
      _isSortDescending = chosen.defaultDirection == 'desc';
    }
    _applySort();
  }

  Widget _buildKinoraTv(BuildContext context) {
    final isSquare = _filteredItems.isNotEmpty && _filteredItems.every((item) => item.kind.isMusic);
    final subtitle = _filteredItems.isNotEmpty
        ? (_filteredItems.length == 1 ? t.playlists.oneItem : t.playlists.itemCount(count: _filteredItems.length))
        : null;
    final actions = [
      if (_sortOptions.isNotEmpty)
        KTvHeaderAction(
          icon: Symbols.swap_vert_rounded,
          label: _selectedSort?.title ?? t.libraries.sort,
          selected: _selectedSort != null,
          onSelect: () => unawaited(_showTvSortMenu()),
        ),
    ];
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KTvMediaGridPage(
            title: widget.hub.title,
            subtitle: subtitle,
            actions: actions,
            itemCount: _filteredItems.length,
            itemAt: (i) => i < _filteredItems.length ? _filteredItems[i] : null,
            clientFor: (item) => context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
            square: isSquare,
            loading: _filteredItems.isEmpty && _isLoading,
            loadingMore: _isLoadingPage,
            errorMessage: _errorMessage,
            emptyMessage: t.hubDetail.noItemsFound,
            onRetry: _loadMoreItems,
            onNearEnd: _canRequestNextHubPage ? _requestNextHubPage : null,
            loadMoreFailed: _pageLoadError != null && _filteredItems.isNotEmpty,
            onRetryMore: _retryHubPage,
            onOpenIndex: (_, item) => unawaited(navigateToMediaItem(context, item, onRefresh: _handleItemRefresh)),
            onBack: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildKinoraTv(context);

    return PrimaryScrollController(
      controller: scrollController,
      child: OverlaySheetHost(
        // Host owns sheet + system back: a back with a sheet open closes it;
        // otherwise focus the app bar first, then pop (handleBackNavigation).
        // canPop preserves the iOS interactive swipe-back.
        canPop: PlatformDetector.isHandheldIOS(context),
        onSystemBack: () {
          if (BackKeyCoordinator.consumeIfHandled()) return;
          if (handleBackNavigation() && mounted) Navigator.pop(context);
        },
        child: Scaffold(
          key: _overlayChildKey,
          // Horizontal-only SafeArea: the grid clears a landscape notch or
          // iPhone Duo's portrait sensor column.
          body: SafeArea(
            top: false,
            bottom: false,
            child: CustomScrollView(
              primary: true,
              clipBehavior: Clip.none,
              slivers: [
                CustomAppBar(
                  title: Text(widget.hub.title),
                  pinned: true,
                  actions: buildFocusableAppBarActions(),
                  onBackPressed: popFromAppBar,
                ),
                if (_errorMessage != null)
                  SliverErrorState(message: _errorMessage!, onRetry: _loadMoreItems)
                else if (_filteredItems.isEmpty && _isLoading)
                  LoadingIndicatorBox.sliver
                else if (_filteredItems.isEmpty)
                  SliverFillRemaining(child: Center(child: Text(t.hubDetail.noItemsFound)))
                else
                  SettingsBuilder(
                    prefs: const [
                      SettingsService.viewMode,
                      SettingsService.episodePosterMode,
                      SettingsService.libraryDensity,
                      SettingsService.tvFullCardLayout,
                    ],
                    builder: (context) {
                      final svc = SettingsService.instance;
                      final viewMode = svc.read(SettingsService.viewMode);
                      final episodePosterMode = svc.read(SettingsService.episodePosterMode);
                      final libraryDensity = svc.read(SettingsService.libraryDensity);
                      final fullCardLayout = PlatformDetector.isTV() && svc.read(SettingsService.tvFullCardLayout);

                      final hasEpisodes = _filteredItems.any((item) => item.usesWideAspectRatio(episodePosterMode));
                      final hasNonEpisodes = _filteredItems.any((item) => !item.usesWideAspectRatio(episodePosterMode));

                      final isMixedHub = hasEpisodes && hasNonEpisodes;

                      final isEpisodeOnlyHub = hasEpisodes && !hasNonEpisodes;

                      final useWideLayout =
                          episodePosterMode == EpisodePosterMode.episodeThumbnail && (isEpisodeOnlyHub || isMixedHub);

                      final isSquareHub =
                          _filteredItems.isNotEmpty &&
                          _filteredItems.every((item) => item.cardShape(episodePosterMode) == CardShape.square);

                      return MediaCardSliverLayout(
                        viewMode: viewMode,
                        itemCount: _filteredItems.length,
                        findChildIndexCallback: (key) {
                          final id = (key as ValueKey<String>).value;
                          final index = _filteredItems.indexWhere((item) => item.globalKey == id);
                          return index < 0 ? null : index;
                        },
                        density: libraryDensity,
                        padding: EdgeInsets.symmetric(horizontal: kinoraGridSideInset(context), vertical: 8),
                        useWideAspectRatio: useWideLayout,
                        fullBleedImage: fullCardLayout,
                        shape: isSquareHub ? CardShape.square : null,
                        itemBuilder: (context, position) {
                          final index = position.index;
                          final item = _filteredItems[index];
                          final focusNode = _focusNodeForIndex(index);

                          return FocusableMediaCard(
                            // Keyed by item, not by slot: a re-sort must move
                            // the element with its item instead of silently
                            // updating it with a different one. Aggregated
                            // hubs mix servers, so the id alone can collide.
                            key: Key(item.globalKey),
                            focusNode: focusNode,
                            item: item,
                            disableScale: position.disableScale,
                            onRefresh: _handleItemRefresh,
                            onRemoveFromContinueWatching: widget.isInContinueWatching
                                ? _handleRemoveFromContinueWatching
                                : null,
                            isInContinueWatching: widget.isInContinueWatching,
                            usesContinueWatchingAction: widget.usesContinueWatchingAction,
                            onNavigateUp: position.isFirstRow ? navigateToAppBar : null,
                            onNavigateDown:
                                _pageLoadError != null && position.index >= position.itemCount - position.columnCount
                                ? _continuationRetryFocusNode.requestFocus
                                : null,
                            onNavigateLeft: position.isGrid && position.isFirstColumn ? () {} : null,
                            onBack: handleBackFromContent,
                            onFocusChange: (hasFocus) => _handleGridItemFocusChange(
                              index,
                              hasFocus,
                              isLastRow: position.index >= position.itemCount - position.columnCount,
                            ),
                            mixedHubContext: isMixedHub,
                            fullBleedImage: fullCardLayout && position.isGrid,
                          );
                        },
                      );
                    },
                  ),
                if (_filteredItems.isNotEmpty && (_isLoadingPage || _pageLoadError != null))
                  ContinuationStatusSliver(
                    error: _pageLoadError,
                    onRetry: _retryHubContinuation,
                    retryFocusNode: _continuationRetryFocusNode,
                    errorContext: widget.hub.title,
                    onNavigateUp: () => _focusNodeForIndex(_filteredItems.length - 1).requestFocus(),
                    onBack: handleBackFromContent,
                  ),
                const SliverSystemBottomInset(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
