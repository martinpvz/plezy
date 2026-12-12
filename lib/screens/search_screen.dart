import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../exceptions/media_server_exceptions.dart';
import '../focus/focusable_text_field.dart';
import '../i18n/strings.g.dart';
import '../kinora/kinora.dart';
import '../kinora/phone_layout.dart';
import '../kinora/search/explore_genres.dart';
import '../kinora/search/genre_browse_screen.dart';
import '../kinora/search/kinora_phone.dart';
import '../kinora/search/search_dock_field.dart';
import '../kinora/search/search_result_sections.dart';
import '../kinora/tv/search/tv_search.dart';
import '../kinora/tv/tv_layout.dart';
import '../kinora/tv/tv_tokens.dart';
import '../utils/media_navigation_helper.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_item_merge.dart';
import '../media/media_person.dart';
import '../media/search_hit.dart';
import '../mixins/debounced_media_search.dart';
import '../mixins/mounted_set_state_mixin.dart';
import '../mixins/refreshable.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../services/data_aggregation_service.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import '../utils/provider_extensions.dart';
import '../utils/snackbar_helper.dart';
import '../utils/media_server_http_client.dart';
import '../utils/search_relevance.dart';
import '../widgets/desktop_app_bar.dart';
import '../widgets/loading_indicator_box.dart';
import '../widgets/search_input_field.dart';
import '../widgets/focusable_media_card.dart';
import '../widgets/focusable_tab_chip.dart';
import '../widgets/person_search_row.dart';
import '../utils/focus_utils.dart';
import 'libraries/state_messages.dart';
import 'main_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with
        Refreshable,
        ManualRefreshable,
        FullRefreshable,
        SearchInputFocusable,
        FocusableTab,
        MountedSetStateMixin,
        DebouncedMediaSearch<SearchScreen, SearchHit> {
  String? _focusResultsForQuery;
  final _tvTextInputController = TvTextInputController();
  final _tvSearchKey = GlobalKey<KinoraTvSearchState>();
  AbortController? _activeSearchAbort;
  ({String query, SearchAggregationResult result})? _pendingSearchOutcome;

  /// Filter over the current results: everything, one media kind, or only
  /// people. Chips and the filtered views derive from [_searchCandidates] and
  /// [_searchPeople] — the pre-rank pools behind the ranked [searchResults] —
  /// so a kind ranked out of the "All" top-N still gets a chip, and selecting
  /// a chip shows everything the servers returned for it.
  _SearchFilter _selectedFilter = const _AllResults();
  List<MediaItem> _searchCandidates = const [];
  List<MediaPerson> _searchPeople = const [];
  List<MediaKind> _candidateKinds = const [];
  List<SearchHit>? _filteredResults;
  late final FocusNode _allChipFocusNode = FocusNode(debugLabel: 'SearchKindChipAll');
  late final FocusNode _peopleChipFocusNode = FocusNode(debugLabel: 'SearchPeopleChip');
  final Map<MediaKind, FocusNode> _kindChipFocusNodes = {};

  HiddenLibrariesProvider? _hiddenLibraries;
  Set<String> _lastSeenHiddenKeys = const {};

  // Phone (Kinora) empty state: genre tiles from the user's libraries, and
  // this session's recent queries. Recents live in memory only so they never
  // leak across profiles; a profile switch clears them.
  List<KExploreGenre>? _exploreGenres;
  String? _exploreSignature;
  int _exploreGeneration = 0;
  final List<String> _recentSearches = [];
  static const int _maxRecentSearches = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !kinoraTvLayout(context) && !searchFocusNode.hasFocus) searchFocusNode.requestFocus();
    });
    unawaited(_bindHiddenLibraries());
  }

  @override
  void dispose() {
    _hiddenLibraries?.removeListener(_onHiddenLibrariesChanged);
    _allChipFocusNode.dispose();
    _peopleChipFocusNode.dispose();
    for (final node in _kindChipFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Re-run the visible query when a library is hidden or unhidden while
  /// results are on screen. The listener is attached only after the provider
  /// has hydrated, so its initial load notification cannot race the first
  /// query — which awaits that same hydration — into running twice.
  Future<void> _bindHiddenLibraries() async {
    final hiddenLibraries = context.read<HiddenLibrariesProvider>();
    await hiddenLibraries.ensureInitialized();
    if (!mounted) return;
    _lastSeenHiddenKeys = Set.of(hiddenLibraries.hiddenLibraryKeys);
    _hiddenLibraries = hiddenLibraries..addListener(_onHiddenLibrariesChanged);
  }

  void _onHiddenLibrariesChanged() {
    final hiddenLibraries = _hiddenLibraries;
    if (hiddenLibraries == null || !mounted) return;
    final currentKeys = hiddenLibraries.hiddenLibraryKeys;
    if (currentKeys.length == _lastSeenHiddenKeys.length && currentKeys.containsAll(_lastSeenHiddenKeys)) {
      return;
    }
    _lastSeenHiddenKeys = Set.of(currentKeys);
    final query = searchController.text.trim();
    if (query.isEmpty || !hasSearched) return;
    unawaited(runSearch(query));
  }

  @override
  String get searchDebugLabel => 'Search';

  @override
  Future<List<SearchHit>> performSearchQuery(String query) async {
    final multiServerProvider = Provider.of<MultiServerProvider>(context, listen: false);
    if (!multiServerProvider.hasConnectedServers) {
      throw const _SearchUnavailableException();
    }

    // Hidden-library keys must be hydrated before the first query, or a cold
    // start would filter nothing. Read before any await: the profile subtree
    // can be torn down mid-search.
    final hiddenLibraries = context.read<HiddenLibrariesProvider>();
    await hiddenLibraries.ensureInitialized();
    if (!mounted) return const [];

    final abort = AbortController();
    _activeSearchAbort = abort;
    try {
      final result = await multiServerProvider.aggregationService.searchAcrossServers(
        query,
        hiddenLibraryKeys: hiddenLibraries.hiddenLibraryKeys,
        abort: abort,
      );
      abort.throwIfAborted();
      if (result.succeededServerIds.isEmpty && result.failedServerIds.isNotEmpty) {
        throw const _SearchUnavailableException();
      }
      if (result.succeededServerIds.isEmpty && result.cancelledServerIds.isNotEmpty) {
        throw MediaServerHttpException(
          type: MediaServerHttpErrorType.cancelled,
          message: 'Search was cancelled before any server completed',
        );
      }
      _pendingSearchOutcome = (query: query, result: result);
      return result.hits;
    } finally {
      if (identical(_activeSearchAbort, abort)) _activeSearchAbort = null;
    }
  }

  @override
  void onSearchInvalidated() {
    _activeSearchAbort?.abort();
    _activeSearchAbort = null;
    _pendingSearchOutcome = null;
  }

  @override
  void onSearchError(Object error) {
    _focusResultsForQuery = null;
    _pendingSearchOutcome = null;
    _resetFilter();
    final message = error is _SearchUnavailableException
        ? t.errors.searchUnavailable
        : t.errors.searchFailed(error: error);
    showErrorSnackBar(context, message);
  }

  @override
  void onSearchCleared() {
    _focusResultsForQuery = null;
    _pendingSearchOutcome = null;
    _resetFilter();
  }

  @override
  void onSearchCompleted(String query, List<SearchHit> results) {
    final outcome = _pendingSearchOutcome;
    _pendingSearchOutcome = null;
    final matched = outcome != null && outcome.query == query ? outcome.result : null;

    // Committed alongside the results the pending setState renders (build has
    // not run yet): the pre-rank pools the filter chips derive from. A selected
    // filter survives a refined query as long as it still has candidates;
    // otherwise it falls back to "All".
    _searchCandidates =
        matched?.candidates ??
        [
          for (final hit in results)
            if (hit case MediaSearchHit(:final item)) item,
        ];
    _searchPeople =
        matched?.people ??
        [
          for (final hit in results)
            if (hit case PersonSearchHit(:final person)) person,
        ];
    _candidateKinds = _kindsIn(_searchCandidates);
    if (!_hasCandidatesFor(_selectedFilter)) _selectedFilter = const _AllResults();
    _filteredResults = _rankFilteredResults(_selectedFilter, query);

    if (matched != null && matched.failedServerIds.isNotEmpty) {
      showAppSnackBar(context, t.messages.searchPartialResults);
    }

    if (results.isNotEmpty) _rememberRecentSearch(query);

    if (_focusResultsForQuery == null || _focusResultsForQuery != query) return;
    _focusResultsForQuery = null;
    if (results.isEmpty) return;
    if (searchController.text.trim() != query) return; // user kept editing
    FocusUtils.requestFocusAfterBuild(this, firstResultFocusNode);
  }

  /// OSK "Search" / hardware Enter on TV additionally focuses the results
  /// when the forced search lands.
  @override
  void handleSearchSubmit() {
    final query = searchController.text.trim();
    if (query.isEmpty) return;
    if (searchResults.isEmpty || isSearching || query != lastSearchedQuery) {
      _focusResultsForQuery = query;
    }
    super.handleSearchSubmit();
  }

  @override
  void refresh() {
    if (!mounted) return;
    runSearch(searchController.text.trim());
  }

  /// Cmd+R / Ctrl+R re-runs the query currently on screen; `runSearch` no-ops
  /// on an empty field.
  @override
  void manualRefresh() => refresh();

  /// Focus the search input field
  @override
  void focusSearchInput() {
    if (!mounted) return;
    if (_tvSearchKey.currentState != null) {
      _tvSearchKey.currentState!.focusInitial();
      return;
    }
    searchFocusNode.requestFocus();
  }

  @override
  void focusActiveTabIfReady() => focusSearchInput();

  /// Apply a complete query submitted from the Plezy companion remote: set the
  /// text, dismiss any open on-screen keyboard, land focus on the input without
  /// (re)opening the OSK, and run the search now — the first result takes focus
  /// when it lands (via onSearchCompleted). The user already typed the query on
  /// their phone, so the TV keyboard must never be up afterwards.
  @override
  void submitSearchQuery(String query) {
    if (!mounted) return;
    final trimmed = query.trim();
    searchController.text = trimmed; // listener arms the debounce / resets state

    // Focusing the field normally auto-opens the OSK; a remote search must not
    // show it, and must dismiss one the TV user already had open (the phone's
    // Search chip sends tabSearch before the query arrives).
    _tvTextInputController.closeTextInput();
    if (trimmed.isEmpty) return;

    // Land focus on the (visible) input immediately so the D-pad remote is
    // never stranded on the hidden previous tab — while the search is in
    // flight, when it fails, and when it returns nothing.
    _tvTextInputController.focusInputWithoutOpening();

    // Same path as the OSK Search key: jumps straight to already-matching
    // results, or cancels the debounce and runs now; the screen override arms
    // _focusResultsForQuery so results take focus when they land.
    handleSearchSubmit();
  }

  // Public method to fully reload all content (for profile switches)
  @override
  void fullRefresh() {
    if (!mounted) return;
    appLogger.d('SearchScreen.fullRefresh() called - clearing search and reloading');
    // Clearing the field resets the search state through the text listener.
    _focusResultsForQuery = null;
    _recentSearches.clear();
    _exploreSignature = null;
    _exploreGenres = null;
    searchController.clear();
  }

  Future<void> updateItem(MediaItem source) async {
    if (!mounted) return;
    final serverId = source.serverId;
    if (serverId == null) return;

    try {
      final multiServer = context.read<MultiServerProvider>();
      final updated = await multiServer.getClientForServer(ServerId(serverId))?.fetchItem(source.id);
      if (!mounted || updated == null) return;
      // A fresh Jellyfin `fetchItem` carries no library field, and a
      // library-less row would lose its label (#1970); keep the identity
      // and library context the search stamped on the original row.
      final merged = mergeFetchedMediaItem(fetched: updated, fallbackServerId: ServerId(serverId), existing: source);
      // The same row can sit in the ranked "All" list, the filtered view,
      // and the candidate pool; refresh every copy so a later chip switch
      // cannot resurrect the stale row.
      var replaced = _replaceHitByGlobalKey(searchResults, source.globalKey, merged);
      replaced = _replaceByGlobalKey(_searchCandidates, source.globalKey, merged) || replaced;
      final filtered = _filteredResults;
      if (filtered != null) {
        replaced = _replaceHitByGlobalKey(filtered, source.globalKey, merged) || replaced;
      }
      if (replaced) setState(() {});
    } catch (e) {
      appLogger.d('Search item refresh skipped for ${source.globalKey}', error: e);
    }
  }

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  /// Chip display order. `folder`/`unknown` are never search kinds, and
  /// `clip`/`photo` rows (Plex extras, Jellyfin/Emby home and music videos)
  /// stay reachable under "All" without a chip of their own.
  static const List<MediaKind> _kindFilterOrder = [
    MediaKind.movie,
    MediaKind.show,
    MediaKind.season,
    MediaKind.episode,
    MediaKind.artist,
    MediaKind.album,
    MediaKind.track,
    MediaKind.collection,
    MediaKind.playlist,
  ];

  static List<MediaKind> _kindsIn(List<MediaItem> candidates) {
    if (candidates.isEmpty) return const [];
    final present = {for (final item in candidates) item.kind};
    return [
      for (final kind in _kindFilterOrder)
        if (present.contains(kind)) kind,
    ];
  }

  static bool _replaceByGlobalKey(List<MediaItem> items, String globalKey, MediaItem replacement) {
    final index = items.indexWhere((item) => item.globalKey == globalKey);
    if (index == -1) return false;
    items[index] = replacement;
    return true;
  }

  static bool _replaceHitByGlobalKey(List<SearchHit> hits, String globalKey, MediaItem replacement) {
    final index = hits.indexWhere((hit) => hit is MediaSearchHit && hit.globalKey == globalKey);
    if (index == -1) return false;
    hits[index] = MediaSearchHit(replacement);
    return true;
  }

  /// The list the results sliver renders: the aggregation's ranked list, or
  /// the selected filter's pool re-ranked with the full display budget.
  List<SearchHit> get _visibleResults => _filteredResults ?? searchResults;

  /// Chip order: All, the media kinds present, then People.
  List<_SearchFilter> get _filterOptions => [
    const _AllResults(),
    for (final kind in _candidateKinds) _KindResults(kind),
    if (_searchPeople.isNotEmpty) const _PeopleResults(),
  ];

  /// "All" plus a single other option (one kind, or only people) has nothing
  /// to filter.
  bool get _showFilterChips => _candidateKinds.length + (_searchPeople.isEmpty ? 0 : 1) > 1;

  bool _hasCandidatesFor(_SearchFilter filter) => switch (filter) {
    _AllResults() => true,
    _KindResults(:final kind) => _candidateKinds.contains(kind),
    _PeopleResults() => _searchPeople.isNotEmpty,
  };

  /// The selected filter's pool re-ranked with the full display budget, or
  /// null for "All" (the aggregation's ranked list).
  List<SearchHit>? _rankFilteredResults(_SearchFilter filter, String query) {
    switch (filter) {
      case _AllResults():
        return null;
      case _KindResults(:final kind):
        final ofKind = [
          for (final candidate in _searchCandidates)
            if (candidate.kind == kind) candidate,
        ];
        return [
          for (final item in rankMediaSearchResults(ofKind, query, limit: defaultMediaSearchLimit))
            MediaSearchHit(item),
        ];
      case _PeopleResults():
        return [
          for (final person in rankPeopleSearchResults(_searchPeople, query, limit: defaultMediaSearchLimit))
            PersonSearchHit(person),
        ];
    }
  }

  void _selectFilter(_SearchFilter filter) {
    if (filter == _selectedFilter) return;
    setState(() {
      _selectedFilter = filter;
      _filteredResults = _rankFilteredResults(filter, lastSearchedQuery);
    });
  }

  void _resetFilter() {
    _selectedFilter = const _AllResults();
    _searchCandidates = const [];
    _searchPeople = const [];
    _candidateKinds = const [];
    _filteredResults = null;
  }

  FocusNode _chipFocusNode(_SearchFilter filter) => switch (filter) {
    _AllResults() => _allChipFocusNode,
    _KindResults(:final kind) => _kindChipFocusNodes.putIfAbsent(
      kind,
      () => FocusNode(debugLabel: 'SearchKindChip_${kind.id}'),
    ),
    _PeopleResults() => _peopleChipFocusNode,
  };

  /// D-pad landing point for the chip row: the chip that is currently active.
  void _focusFilterChips() => _chipFocusNode(_selectedFilter).requestFocus();

  void _focusFirstResult() {
    if (_visibleResults.isNotEmpty) firstResultFocusNode.requestFocus();
  }

  String _filterLabel(_SearchFilter filter) => switch (filter) {
    _AllResults() => t.libraries.groupings.all,
    _KindResults(:final kind) => _kindFilterLabel(kind),
    _PeopleResults() => t.search.people,
  };

  String _kindFilterLabel(MediaKind kind) => switch (kind) {
    MediaKind.movie => t.libraries.groupings.movies,
    MediaKind.show => t.libraries.groupings.shows,
    MediaKind.season => t.libraries.groupings.seasons,
    MediaKind.episode => t.libraries.groupings.episodes,
    MediaKind.artist => t.libraries.groupings.artists,
    MediaKind.album => t.libraries.groupings.albums,
    MediaKind.track => t.libraries.groupings.tracks,
    MediaKind.collection => t.libraries.tabs.collections,
    MediaKind.playlist => t.libraries.tabs.playlists,
    // Unreachable: excluded from _kindFilterOrder.
    MediaKind.clip || MediaKind.photo || MediaKind.folder || MediaKind.unknown => kind.id,
  };

  Widget _buildFilterChips() {
    // Chips trap RIGHT to keep focus inside the strip (see
    // FocusableChipStateMixin), so left/right neighbors are wired explicitly,
    // like every other tab-chip strip.
    final filters = _filterOptions;
    return SliverToBoxAdapter(
      child: Padding(
        // The search field's own bottom padding provides the gap above; the
        // results sliver below shrinks its top padding to match (16/16 visual
        // rhythm around the strip instead of the default 24/24).
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TabChipStrip(
          children: [
            for (final (index, filter) in filters.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              FocusableTabChip(
                label: _filterLabel(filter),
                isSelected: _selectedFilter == filter,
                focusNode: _chipFocusNode(filter),
                onSelect: () => _selectFilter(filter),
                onNavigateLeft: index == 0
                    ? _navigateToSidebar
                    : () => _chipFocusNode(filters[index - 1]).requestFocus(),
                onNavigateRight: index < filters.length - 1
                    ? () => _chipFocusNode(filters[index + 1]).requestFocus()
                    : null,
                onNavigateUp: focusSearchInput,
                onNavigateDown: _focusFirstResult,
                onBack: _navigateToSidebar,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildResultsList(BuildContext context) {
    final multiServer = context.watch<MultiServerProvider>();
    final libraries = context.watch<LibrariesProvider>();
    final showServerName = multiServer.totalServerCount > 1;
    final showChips = _showFilterChips;
    final visible = _visibleResults;
    return buildResultsSliver(
      childCount: visible.length,
      // Half the default top padding when the chip strip sits directly above:
      // the strip already separates results from the search field.
      padding: showChips ? const EdgeInsets.fromLTRB(16, 8, 16, 16) : const EdgeInsets.all(16),
      (context, index) {
        final isFirst = index == 0;
        final onNavigateUp = isFirst ? (showChips ? _focusFilterChips : focusSearchInput) : null;
        return switch (visible[index]) {
          MediaSearchHit(:final item) => FocusableMediaCard(
            key: Key(item.globalKey),
            item: item,
            viewModeOverride: ViewMode.list,
            disableScale: true,
            focusNode: isFirst ? firstResultFocusNode : null,
            onRefresh: updateItem,
            onListRefresh: refresh,
            onNavigateLeft: _navigateToSidebar,
            onNavigateUp: onNavigateUp,
            showServerName: showServerName,
            libraryName: libraries.libraryLabelFor(item),
          ),
          PersonSearchHit(:final person) => PersonSearchRow(
            key: Key(person.globalKey),
            person: person,
            focusNode: isFirst ? firstResultFocusNode : null,
            showServerName: showServerName,
            onNavigateLeft: _navigateToSidebar,
            onNavigateUp: onNavigateUp,
          ),
        };
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildKinoraTv(context);
    if (kinoraPhoneLayout(context)) return _buildPhone(context);
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          primary: false,
          slivers: [
            DesktopSliverAppBar(title: Text(t.common.search), floating: true),
            SliverToBoxAdapter(
              child: SearchInputField(
                controller: searchController,
                focusNode: searchFocusNode,
                debugLabel: searchDebugLabel,
                hintText: t.search.hint,
                tvTextInputController: _tvTextInputController,
                onNavigateLeft: _navigateToSidebar,
                onNavigateDown: searchResults.isNotEmpty && !isSearching
                    ? (_showFilterChips ? _focusFilterChips : firstResultFocusNode.requestFocus)
                    : null,
                onEditingComplete: PlatformDetector.isTV() ? handleSearchSubmit : null,
                onBack: () {
                  if (searchController.text.isNotEmpty) {
                    searchController.clear();
                  } else {
                    _navigateToSidebar();
                  }
                },
              ),
            ),
            if (isSearching)
              LoadingIndicatorBox.sliver
            else if (!hasSearched)
              SliverFillRemaining(
                child: StateMessageWidget(
                  message: t.search.searchYourMedia,
                  subtitle: t.search.enterTitleActorOrKeyword,
                  icon: Symbols.search_rounded,
                  iconSize: 80,
                ),
              )
            else if (lastSearchFailed)
              SliverFillRemaining(
                child: StateMessageWidget(message: t.explore.searchFailed, icon: Symbols.error_rounded, iconSize: 80),
              )
            else if (searchResults.isEmpty)
              SliverFillRemaining(
                child: StateMessageWidget(
                  message: t.messages.noResultsFound,
                  subtitle: t.search.tryDifferentTerm,
                  icon: Symbols.search_off_rounded,
                  iconSize: 80,
                ),
              )
            else ...[
              if (_showFilterChips) _buildFilterChips(),
              _buildResultsList(context),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Kinora TV layout
  // ---------------------------------------------------------------------------

  /// The Buscar board at 1920 x 1080: the on-screen keyboard types into
  /// [searchController], so the debounced search, the ranking and the recents
  /// are the ones every layout uses.
  Widget _buildKinoraTv(BuildContext context) {
    final libraries = context.watch<LibrariesProvider>();
    final hidden = context.watch<HiddenLibrariesProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ensureExploreGenres(libraries, hidden);
    });
    final state = isSearching
        ? KTvSearchState.searching
        : !hasSearched
        ? KTvSearchState.empty
        : lastSearchFailed
        ? KTvSearchState.failed
        : searchResults.isEmpty
        ? KTvSearchState.none
        : KTvSearchState.results;
    final genres = _exploreGenres ?? const <KExploreGenre>[];
    return Material(
      color: KColors.bg,
      child: FlatGlassScope(
        child: KTvCanvas(
          child: KinoraTvSearch(
            key: _tvSearchKey,
            controller: searchController,
            state: state,
            hits: searchResults,
            recents: List.unmodifiable(_recentSearches),
            genres: [
              for (final (index, entry) in genres.indexed)
                KTvSearchGenre(
                  title: entry.genre.title,
                  colors: kGenreTilePalette[index % kGenreTilePalette.length],
                  onSelect: () => unawaited(openGenreBrowse(context, entry)),
                ),
            ],
            clientForServer: (serverId) => context.tryGetMediaClientForServer(serverIdOrNull(serverId)),
            onOpenItem: (item) => unawaited(navigateToMediaItem(context, item, onRefresh: updateItem)),
            onOpenPerson: (person) => unawaited(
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
            onRunRecent: _runRecentSearch,
            onFocusTopBar: _navigateToSidebar,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Kinora phone layout
  // ---------------------------------------------------------------------------

  void _rememberRecentSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _recentSearches.removeWhere((q) => q.toLowerCase() == trimmed.toLowerCase());
    _recentSearches.insert(0, trimmed);
    if (_recentSearches.length > _maxRecentSearches) _recentSearches.removeLast();
  }

  void _runRecentSearch(String query) {
    searchController.text = query;
    searchController.selection = TextSelection.collapsed(offset: query.length);
    handleSearchSubmit();
  }

  /// Loads the genre tiles once per library set (and again after a profile
  /// switch or a hidden-library change).
  void _ensureExploreGenres(LibrariesProvider libraries, HiddenLibrariesProvider hidden) {
    if (libraries.isLoading) return;
    final all = libraries.libraries;
    final hiddenKeys = hidden.hiddenLibraryKeys;
    final signature = '${all.map((l) => l.globalKey).join('|')}#${(hiddenKeys.toList()..sort()).join('|')}';
    if (signature == _exploreSignature) return;
    _exploreSignature = signature;
    final generation = ++_exploreGeneration;
    final clients = {
      for (final library in all)
        library.globalKey: context.tryGetMediaClientForServer(serverIdOrNull(library.serverId)),
    };
    unawaited(
      loadExploreGenres(
        libraries: all,
        hiddenLibraryKeys: hiddenKeys,
        clientFor: (library) => clients[library.globalKey],
      ).then((genres) {
        if (!mounted || generation != _exploreGeneration) return;
        setState(() => _exploreGenres = genres);
      }),
    );
  }

  String _phoneSectionTitle(KSearchSection section) => switch (section) {
    KMediaSection(:final kind) => _kindFilterLabel(kind),
    KPeopleSection() => t.search.people,
  };

  Widget _buildPhone(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final libraries = context.watch<LibrariesProvider>();
    final hidden = context.watch<HiddenLibrariesProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ensureExploreGenres(libraries, hidden);
    });

    return Scaffold(
      backgroundColor: KColors.bg,
      // The dock field rides the keyboard itself; resizing the body would
      // relayout the whole results list on every keyboard frame.
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: ScrollEdgeFade(
              top: topInset + 56,
              bottom: 150,
              child: CustomScrollView(
                primary: false,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      // Title baseline ≈ the canvas' 108px content top.
                      padding: EdgeInsets.fromLTRB(KSpace.screenH, topInset + 14, KSpace.screenH, 14),
                      child: Semantics(header: true, child: Text(t.common.search, style: KText.largeTitle)),
                    ),
                  ),
                  ..._buildPhoneContent(context, libraries),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      // Clears the bar, or the field riding the keyboard.
                      height: math.max(
                        kinoraTabBarClearance(context),
                        KSearchDockMetrics.height + KSearchDockMetrics.bottom + 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          KSearchDockField(
            controller: searchController,
            focusNode: searchFocusNode,
            hintText: t.search.hint,
            onSubmitted: (_) => handleSearchSubmit(),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildPhoneContent(BuildContext context, LibrariesProvider libraries) {
    if (isSearching) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: 80),
            child: CupertinoActivityIndicator(color: KColors.text, radius: 12),
          ),
        ),
      ];
    }
    if (!hasSearched) return _buildPhoneExplore(context);
    if (lastSearchFailed) {
      return [_phoneMessage(t.explore.searchFailed, null, Symbols.error_rounded)];
    }
    if (searchResults.isEmpty) {
      return [_phoneMessage(t.messages.noResultsFound, t.search.tryDifferentTerm, Symbols.search_off_rounded)];
    }

    final multiServer = context.watch<MultiServerProvider>();
    final showServerName = multiServer.totalServerCount > 1;
    final sections = groupSearchHits(searchResults);
    return [
      SliverList.builder(
        itemCount: sections.length,
        itemBuilder: (context, index) {
          final section = sections[index];
          return KSearchSectionShelf(
            key: ValueKey(switch (section) {
              KMediaSection(:final kind) => 'kind:${kind.id}',
              KPeopleSection() => 'people',
            }),
            section: section,
            title: _phoneSectionTitle(section),
            showServerName: showServerName,
            libraryNameFor: libraries.libraryLabelFor,
            onRefresh: updateItem,
            onListRefresh: refresh,
          );
        },
      ),
    ];
  }

  List<Widget> _buildPhoneExplore(BuildContext context) {
    final genres = _exploreGenres;
    final slivers = <Widget>[];

    if (_recentSearches.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH - 6, 4),
            child: Row(
              children: [
                Expanded(child: Text(t.search.recentSearches, style: KText.title)),
                Pressable(
                  onTap: () => setState(_recentSearches.clear),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    child: Text(t.common.clear, style: KText.callout),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      slivers.add(
        SliverList.builder(
          itemCount: _recentSearches.length,
          itemBuilder: (context, index) {
            final query = _recentSearches[index];
            return Pressable(
              pressedScale: 0.98,
              onTap: () => _runRecentSearch(query),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH, vertical: 11),
                child: Row(
                  children: [
                    const Icon(Symbols.search_rounded, size: 20, color: KColors.textTertiary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(query, style: KText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: KSpace.sectionGap - 8)));
    }

    if (genres != null && genres.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 12),
            child: Text(t.search.exploreServer, style: KText.title),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverGrid.builder(
            gridDelegate: kinoraExploreGridDelegate(context),
            itemCount: genres.length,
            itemBuilder: (context, index) {
              final entry = genres[index];
              return KGenreTile(
                key: ValueKey('${entry.library.globalKey}/${entry.genre.filterValue}'),
                title: entry.genre.title,
                colors: kGenreTilePalette[index % kGenreTilePalette.length],
                client: entry.client,
                artPath: entry.genre.artPath,
                onTap: () {
                  FocusScope.of(context).unfocus();
                  unawaited(openGenreBrowse(context, entry));
                },
              );
            },
          ),
        ),
      );
    } else if (_recentSearches.isEmpty && genres != null) {
      slivers.add(_phoneMessage(t.search.searchYourMedia, t.search.enterTitleActorOrKeyword, Symbols.search_rounded));
    }
    return slivers;
  }

  Widget _phoneMessage(String title, String? subtitle, IconData icon) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 72, 32, 0),
        child: Column(
          children: [
            Icon(icon, size: 56, color: KColors.textTertiary),
            const SizedBox(height: 16),
            Text(title, style: KText.title, textAlign: TextAlign.center),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle, style: KText.callout, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

final class _SearchUnavailableException implements Exception {
  const _SearchUnavailableException();
}

/// One chip of the search results filter strip.
sealed class _SearchFilter {
  const _SearchFilter();
}

final class _AllResults extends _SearchFilter {
  const _AllResults();
}

final class _KindResults extends _SearchFilter {
  final MediaKind kind;

  const _KindResults(this.kind);

  @override
  bool operator ==(Object other) => other is _KindResults && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

final class _PeopleResults extends _SearchFilter {
  const _PeopleResults();
}

/// Grid of the Search "explore" genre tiles. Phones: exactly three columns.
/// Tablets keep the phone tile (about 118 px wide) scaled by
/// [KTablet.cardScale] and fit as many as the width allows.
@visibleForTesting
SliverGridDelegate kinoraExploreGridDelegate(BuildContext context) => kinoraTablet(context)
    ? const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 118 * KTablet.cardScale,
        mainAxisSpacing: 11,
        crossAxisSpacing: 11,
        childAspectRatio: 0.665,
      )
    : const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 11,
        crossAxisSpacing: 11,
        childAspectRatio: 0.665,
      );
