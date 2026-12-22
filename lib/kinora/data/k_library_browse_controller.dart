import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/library_query.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_server_http_client.dart';
import 'k_paged_items.dart';

/// Sort of a library's Explore grid.
enum KLibrarySort { added, title }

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
        sort: sort == KLibrarySort.added
            ? const LibrarySort(field: 'addedAt')
            : const LibrarySort(field: 'title', direction: LibrarySortDirection.ascending),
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
    if (_hubs == null && !_hubsLoading) unawaited(_loadHubs());
  }

  /// Opening Explorar: loads the first page when it never loaded (a failed
  /// first page is asked again).
  void ensureExplore() => _ensureFirstPage(explore);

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

  /// Flips Explorar between recently added and title; the grid reloads from
  /// its first page (the caller asks for it when the view is on screen).
  void toggleSort() {
    _sort = _sort == KLibrarySort.added ? KLibrarySort.title : KLibrarySort.added;
    explore.reset();
    notifyListeners();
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
