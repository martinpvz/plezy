import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../i18n/strings.g.dart';
import '../../media/library_query.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../media/media_sort.dart';
import '../../services/library_query_translator.dart';
import '../../services/storage_service.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_server_http_client.dart';
import 'k_paged_items.dart';

/// Sort of a library's Explore grid: one of the server's orders ([key], as
/// [MediaSort.key]) and a direction. The same key and direction the phone's
/// sort sheet saves per library, so both read each other's choice.
@immutable
class KLibrarySort {
  const KLibrarySort(this.key, {this.descending = false, this.descKey});

  /// Recently added, newest first: what a library opens on.
  static const added = KLibrarySort('addedAt', descending: true);

  /// By title, A to Z.
  static const title = KLibrarySort('title');

  /// The server's key for the order ([MediaSort.key]).
  final String key;
  final bool descending;

  /// The server's own spelling of the descending key, when it is not `key:desc`.
  final String? descKey;

  /// Short name for logs and tests: `added` / `title` for the two presets.
  String get name => this == added
      ? 'added'
      : this == title
      ? 'title'
      : param;

  /// The `sort` param the server takes.
  String get param => descending ? (descKey ?? '$key:desc') : key;

  /// The query sort the request carries.
  LibrarySort get query => LibraryQueryTranslator.parseSortParam(param)!;

  KLibrarySort withDirection({required bool descending}) => KLibrarySort(key, descending: descending, descKey: descKey);

  /// [sort] with its default direction (or [descending] when given).
  static KLibrarySort of(MediaSort sort, {bool? descending}) =>
      KLibrarySort(sort.key, descending: descending ?? sort.isDefaultDescending, descKey: sort.descKey);

  /// What a library offers when the server's list is unavailable: today's two
  /// orders.
  static List<MediaSort> get fallbackOptions => [
    MediaSort(
      key: 'addedAt',
      descKey: 'addedAt:desc',
      title: t.libraries.sortLabels.dateAdded,
      defaultDirection: 'desc',
    ),
    MediaSort(key: 'title', descKey: 'title:desc', title: t.libraries.sortLabels.title, defaultDirection: 'asc'),
  ];

  @override
  bool operator ==(Object other) => other is KLibrarySort && other.key == key && other.descending == descending;

  @override
  int get hashCode => Object.hash(key, descending);

  @override
  String toString() => 'KLibrarySort($param)';
}

/// The requests a library page makes, the same for the phone and the TV view.
/// A page request ([browsePage], [collectionsPage]) with no [client] (the
/// server is offline or not yet bound) fails, it does not answer an empty
/// library, so the view offers Retry. The hubs fail the same way.
abstract final class KLibraryRequests {
  static MediaServerClient _need(MediaServerClient? client) => client ?? (throw StateError('No client available'));

  /// The raw Recomendado hubs of [library]. Without a server this fails, like
  /// the grids: an "empty" answer would be kept as good and a server that
  /// connects a moment later would never be asked.
  static Future<List<MediaHub>> hubs(MediaServerClient? client, MediaLibrary library) async => _need(
    client,
  ).fetchLibraryHubs(library.id, libraryName: library.title, limit: defaultHubPreviewLimit, libraryKind: library.kind);

  /// What a Recomendado page shows of [hubs]: the ones with items, Continue
  /// Watching first.
  static List<MediaHub> presentHubs(Iterable<MediaHub> hubs) {
    final shown = [
      for (final hub in hubs)
        if (hub.items.isNotEmpty) hub,
    ];
    final cw = shown.indexWhere((hub) => hub.isContinueWatchingHub);
    if (cw > 0) shown.insert(0, shown.removeAt(cw));
    return shown;
  }

  static Future<LibraryPage<MediaItem>> browsePage(
    MediaServerClient? client,
    MediaLibrary library,
    int start,
    int size,
    KLibrarySort sort, {
    AbortController? abort,
  }) async {
    final kind = library.kind == MediaKind.unknown ? null : library.kind;
    return _need(client).fetchLibraryPagedContent(
      library.id,
      libraryKind: library.kind,
      abort: abort,
      query: LibraryQuery(
        kind: kind,
        includeKinds: kind == null ? library.defaultBrowseKinds : const [],
        offset: start,
        limit: size,
        sort: sort.query,
      ),
    );
  }

  static Future<LibraryPage<MediaItem>> collectionsPage(
    MediaServerClient? client,
    MediaLibrary library,
    int start,
    int size, {
    AbortController? abort,
  }) async => _need(client).fetchCollectionsPage(library.id, start: start, size: size, abort: abort);
}

/// The libraries a Películas / Series / Biblioteca page offers: [all] minus
/// the ones the profile hid, optionally only of [kind], in the given order.
/// The single hidden-library rule for the phone and the TV.
List<MediaLibrary> withoutHiddenLibraries(Iterable<MediaLibrary> all, Set<String> hiddenKeys, {MediaKind? kind}) => [
  for (final library in all)
    if ((kind == null || library.kind == kind) && !hiddenKeys.contains(library.globalKey)) library,
];

/// Where a library page gets its data; built per library from the server
/// client ([KLibrarySource.forLibrary]), tests pass fakes.
class KLibrarySource {
  const KLibrarySource({
    required this.loadHubs,
    required this.loadPage,
    required this.loadCollections,
    required this.clientFor,
    this.loadSortOptions,
    this.loadSavedSort,
    this.saveSort,
  });

  /// The client is looked up ([clientOf]) at each request, not once: the
  /// server may connect, or reconnect for another profile, after the source
  /// was built, and Retry must then reach it.
  KLibrarySource.forLibrary({
    required MediaLibrary library,
    required MediaServerClient? Function(String? serverId) clientOf,
  }) : this(
         clientFor: (item) => clientOf(item.serverId ?? library.serverId),
         loadHubs: () => KLibraryRequests.hubs(clientOf(library.serverId), library),
         loadPage: (start, size, sort) =>
             KLibraryRequests.browsePage(clientOf(library.serverId), library, start, size, sort),
         loadCollections: (start, size) =>
             KLibraryRequests.collectionsPage(clientOf(library.serverId), library, start, size),
         loadSortOptions: () async {
           final client = clientOf(library.serverId);
           if (client == null) throw StateError('No client available');
           return client.fetchSortOptions(library.id);
         },
         loadSavedSort: () async {
           final saved = (await StorageService.getInstance()).getLibrarySort(library.globalKey);
           final key = saved?['key'];
           return key is String && key.isNotEmpty
               ? KLibrarySort(key, descending: (saved?['descending'] as bool?) ?? false)
               : null;
         },
         saveSort: (sort) async => (await StorageService.getInstance()).saveLibrarySort(
           library.globalKey,
           sort.key,
           descending: sort.descending,
         ),
       );

  /// A source of nothing, for a page that has no library on screen yet.
  /// Asking it fails, which no view does: it has nothing to ask for.
  static final KLibrarySource unbound = KLibrarySource(
    clientFor: (_) => null,
    loadHubs: () => Future.error(StateError('no library')),
    loadPage: (_, _, _) => Future.error(StateError('no library')),
    loadCollections: (_, _) => Future.error(StateError('no library')),
  );

  /// The Recomendado hubs (Continue Watching first).
  final Future<List<MediaHub>> Function() loadHubs;

  /// A page of the Explore grid.
  final Future<LibraryPage<MediaItem>> Function(int start, int size, KLibrarySort sort) loadPage;

  /// A page of the Colecciones grid.
  final Future<LibraryPage<MediaItem>> Function(int start, int size) loadCollections;

  final MediaServerClient? Function(MediaItem item) clientFor;

  /// The orders the server offers (the phone's sort sheet list); null: none
  /// known, the view offers today's two.
  final Future<List<MediaSort>> Function()? loadSortOptions;

  /// The order saved for this library and profile, if any.
  final Future<KLibrarySort?> Function()? loadSavedSort;

  /// Saves the picked order for this library and profile.
  final Future<void> Function(KLibrarySort sort)? saveSort;
}

/// Everything a library page loads, once: the Recomendado hubs and the
/// Explorar and Colecciones grids, over one [KLibrarySource].
///
/// Owns fetching, paging (one request in flight per list), the failure state
/// (a failed list asks nothing more until [retry]; a view that calls
/// [loadMore] every frame cannot loop), sort, and scoping: [rebind] swaps the
/// source (another library, another profile's client) and drops every result
/// still in flight, so a late answer for the old scope never shows.
///
/// It draws nothing; the TV page listens and renders from it.
class KLibraryBrowseController extends ChangeNotifier {
  KLibraryBrowseController({required this.source, this.pageSize = 60}) {
    explore = KPagedItems<MediaItem>(fetch: (start, size, _) => source.loadPage(start, size, _sort));
    collections = KPagedItems<MediaItem>(fetch: (start, size, _) => source.loadCollections(start, size));
    explore.addListener(notifyListeners);
    collections.addListener(notifyListeners);
  }

  /// Items asked for per page.
  final int pageSize;

  /// What every list loads from; swapped by [rebind].
  KLibrarySource source;

  late final KPagedItems<MediaItem> explore;
  late final KPagedItems<MediaItem> collections;

  KLibrarySort _sort = KLibrarySort.added;
  KLibrarySort get sort => _sort;

  /// The server's orders; null until they load. [sortChoices] is what a menu
  /// lists.
  List<MediaSort>? _sortOptions;
  bool _sortRestored = false;
  bool _sortRestoring = false;
  bool _exploreWanted = false;
  bool _sortOptionsLoading = false;
  int _sortGeneration = 0;

  /// The orders to offer: the server's, or today's two while they are not
  /// known (loading, failed, or the server lists none).
  List<MediaSort> get sortChoices {
    final options = _sortOptions;
    return options == null || options.isEmpty ? KLibrarySort.fallbackOptions : options;
  }

  /// The current order's name, as the sort menu lists it.
  String get sortName {
    for (final option in sortChoices) {
      if (option.key == _sort.key) return option.title;
    }
    // A saved order whose name the server's list has not given yet.
    return t.libraries.sort;
  }

  List<MediaHub>? _hubs;
  bool _hubsLoading = false;
  bool _hubsFailed = false;
  int _hubsGeneration = 0;
  bool _disposed = false;

  /// The Recomendado hubs with items (Continue Watching first); null until
  /// loaded.
  List<MediaHub>? get hubs => _hubs;
  bool get hubsLoading => _hubsLoading;
  bool get hubsFailed => _hubsFailed;

  // ----------------------------------------------------------------- load ---

  /// Opening a view: loads the hubs when nothing has and nothing is loading
  /// them (a failed load is asked again: re-opening the view is a retry).
  void ensureHubs() {
    ensureSort();
    if (_hubs == null && !_hubsLoading) unawaited(_loadHubs());
  }

  /// Opening Explorar: loads the first page when it never loaded (a failed
  /// first page is asked again).
  void ensureExplore() {
    if (explore.hasLoaded || explore.isLoading) return;
    if (!_sortRestored) {
      if (source.loadSavedSort == null) {
        _sortRestored = true;
        unawaited(_loadSortOptions());
      } else {
        // The saved order first: page one loads in it, not in the default.
        _exploreWanted = true;
        ensureSort();
        return;
      }
    }
    _ensureFirstPage(explore);
  }

  /// Reads the saved order and loads the server's list, once per library: the
  /// sort chip names the right order from the start.
  void ensureSort() {
    if (_sortRestored || _sortRestoring) return;
    if (source.loadSavedSort == null) {
      _sortRestored = true;
      unawaited(_loadSortOptions());
    } else {
      unawaited(_restoreSort());
    }
  }

  /// Loads the server's orders for the sort menu (once).
  void ensureSortOptions() => unawaited(_loadSortOptions());

  Future<void> _restoreSort() async {
    _sortRestoring = true;
    final generation = _sortGeneration;
    KLibrarySort? saved;
    try {
      saved = await source.loadSavedSort?.call();
    } catch (e) {
      appLogger.w('Library sort restore failed', error: e);
    }
    if (_disposed || generation != _sortGeneration) return;
    _sortRestoring = false;
    if (_sortRestored) return; // an order was picked meanwhile
    _sortRestored = true;
    if (saved != null) _sort = saved;
    unawaited(_loadSortOptions());
    if (saved != null) notifyListeners();
    if (_exploreWanted) {
      _exploreWanted = false;
      ensureExplore();
    }
  }

  /// Loads the server's orders once per library; a failure keeps today's two.
  Future<void> _loadSortOptions() async {
    final load = source.loadSortOptions;
    if (load == null || _sortOptions != null || _sortOptionsLoading) return;
    _sortOptionsLoading = true;
    final generation = _sortGeneration;
    List<MediaSort> options;
    try {
      options = await load();
    } catch (e) {
      appLogger.w('Library sort options failed', error: e);
      options = const [];
    }
    if (_disposed || generation != _sortGeneration) return;
    _sortOptionsLoading = false;
    _sortOptions = options;
    final match = options.where((o) => o.key == _sort.key).firstOrNull;
    if (match != null) {
      // The server's own spelling of the descending key.
      _sort = KLibrarySort(_sort.key, descending: _sort.descending, descKey: match.descKey);
    } else if (_sort != KLibrarySort.added &&
        (options.isNotEmpty || !KLibrarySort.fallbackOptions.any((o) => o.key == _sort.key))) {
      // The saved order is not one this server offers: the default.
      _sort = KLibrarySort.added;
      explore.reset();
      notifyListeners();
      ensureExplore();
      return;
    }
    notifyListeners();
  }

  /// Opening Colecciones: same, for the collections.
  void ensureCollections() => _ensureFirstPage(collections);

  void _ensureFirstPage(KPagedItems<MediaItem> list) {
    if (list.hasLoaded || list.isLoading) return;
    unawaited(list.failed ? list.retry(pageSize) : list.loadNext(pageSize));
  }

  /// The grid scrolled near its end: asks for the next page (no-op while a
  /// request is in flight, after a failure, or when everything is loaded).
  void loadMore(KPagedItems<MediaItem> list) {
    if (!_refreshing.contains(list)) unawaited(list.loadNext(pageSize));
  }

  /// Asks again for what failed in [list]: exactly one request.
  void retry(KPagedItems<MediaItem> list) => unawaited(list.retry(pageSize));

  /// Asks again for the hubs.
  void retryHubs() => unawaited(_loadHubs());

  // -------------------------------------------------------------- refresh ---

  /// Reloads the hubs in place: what is on screen stays until the new hubs
  /// land (no loading state, nothing shown empty) and a failed refresh keeps
  /// it. Hubs that never loaded just load.
  Future<void> refreshHubs() async {
    if (_hubsLoading) return;
    if (_hubs == null) return _loadHubs();
    final generation = _hubsGeneration;
    _hubsLoading = true;
    try {
      final hubs = await source.loadHubs();
      if (_disposed || generation != _hubsGeneration) return;
      _hubs = KLibraryRequests.presentHubs(hubs);
      notifyListeners();
    } catch (e) {
      appLogger.w('Library hubs refresh failed', error: e);
    } finally {
      if (generation == _hubsGeneration) _hubsLoading = false;
    }
  }

  final Set<KPagedItems<MediaItem>> _refreshing = {};

  /// Reloads what [list] has loaded, in place: the items stay until the new
  /// ones are in, a failure keeps them, and the list never shows a loader.
  /// Nothing loaded yet: nothing to refresh. A list that failed is asked
  /// again instead.
  Future<void> refreshList(KPagedItems<MediaItem> list) async {
    if (list.isLoading || _refreshing.contains(list)) return;
    if (list.failed) return list.retry(pageSize);
    if (!list.hasLoaded) return;
    _refreshing.add(list);
    try {
      await list.repopulateLoadedRange(idOf: (item) => item.globalKey);
    } finally {
      _refreshing.remove(list);
    }
  }

  Future<void> _loadHubs() async {
    if (_hubsLoading) return;
    final generation = _hubsGeneration;
    _hubsLoading = true;
    _hubsFailed = false;
    notifyListeners();
    try {
      final hubs = await source.loadHubs();
      if (_disposed || generation != _hubsGeneration) return;
      _hubs = KLibraryRequests.presentHubs(hubs);
      _hubsLoading = false;
      notifyListeners();
    } catch (e) {
      appLogger.w('Library hubs failed', error: e);
      if (_disposed || generation != _hubsGeneration) return;
      _hubsLoading = false;
      _hubsFailed = true;
      notifyListeners();
    }
  }

  // ----------------------------------------------------------- sort, scope ---

  /// Sorts Explorar by [next]: saved for this library and profile, and the
  /// grid reloads from its first page (the caller asks for it when the view is
  /// on screen).
  void selectSort(KLibrarySort next) {
    if (next == _sort) return;
    _sort = next;
    _sortRestored = true;
    explore.reset();
    notifyListeners();
    final save = source.saveSort;
    if (save != null) {
      unawaited(
        save(next).catchError((Object e) {
          appLogger.w('Library sort save failed', error: e);
        }),
      );
    }
  }

  /// Points the controller at [next] (another library, or the same one
  /// after a profile switch) and forgets everything loaded from the old one;
  /// answers still in flight are dropped. Nothing is requested: views ask
  /// with the [ensureHubs] family. [notify] false for callers that are
  /// mid-build.
  void rebind(KLibrarySource next, {bool notify = true}) {
    source = next;
    reset(notify: notify);
  }

  /// Forgets everything loaded and drops answers still in flight, keeping
  /// the source: the library on screen went away (the profile is switching).
  void reset({bool notify = true}) {
    _hubs = null;
    _hubsLoading = false;
    _hubsFailed = false;
    _hubsGeneration++;
    _sortGeneration++;
    _sort = KLibrarySort.added;
    _sortOptions = null;
    _sortRestored = false;
    _sortRestoring = false;
    _exploreWanted = false;
    _sortOptionsLoading = false;
    _refreshing.clear();
    explore.reset();
    collections.reset();
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _hubsGeneration++;
    explore.removeListener(notifyListeners);
    collections.removeListener(notifyListeners);
    explore.dispose();
    collections.dispose();
    super.dispose();
  }
}
