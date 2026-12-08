import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/library_query.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';

/// Data of the phone Home "Top 10 en tu servidor" row: the most played movies
/// and shows of the active servers, ranked by play count.
///
/// How the plays are read, per backend (both are the signed-in user's own
/// counts, which is what the clients expose):
///  * Plex: `/library/sections/{id}/all?type=1|2&sort=viewCount:desc`, so a
///    show's count is Plex's show-level `viewCount`.
///  * Jellyfin / Emby: `/Items?ParentId=…&Recursive=true&IncludeItemTypes=
///    Movie|Series&SortBy=PlayCount&SortOrder=Descending`.
/// Both go through [MediaServerClient.fetchLibraryPagedContent] with a neutral
/// [LibrarySort] on `viewCount`; the client translators spell the wire query.
class KTop10 {
  KTop10._();

  /// How many titles the row holds.
  static const int size = 10;

  /// Under this many played titles the row stays hidden: a "top" of one or
  /// two is not worth a row.
  static const int minimumItems = 3;

  /// Libraries of these kinds feed the ranking.
  static const Set<MediaKind> kinds = {MediaKind.movie, MediaKind.show};

  static const LibrarySort sort = LibrarySort(field: 'viewCount');

  /// The ranked row out of every candidate title: movies and shows only,
  /// never-played titles dropped, the same title on two servers counted once
  /// (its best copy), most played first, [limit] of them.
  static List<MediaItem> select(Iterable<MediaItem> candidates, {int limit = size}) {
    final played = [
      for (final item in candidates)
        if (kinds.contains(item.kind) && (item.viewCount ?? 0) > 0) item,
    ];
    // Most plays first; among equals the most recently watched, then a stable
    // title order, so the ranking does not shuffle between refreshes.
    played.sort((a, b) {
      final byPlays = (b.viewCount ?? 0).compareTo(a.viewCount ?? 0);
      if (byPlays != 0) return byPlays;
      final byRecent = (b.lastViewedAt ?? 0).compareTo(a.lastViewedAt ?? 0);
      if (byRecent != 0) return byRecent;
      return a.displayTitle.compareTo(b.displayTitle);
    });
    final seen = <String>{};
    final ranked = <MediaItem>[];
    for (final item in played) {
      final identity = item.guid != null && item.guid!.isNotEmpty ? '${item.kind.name}:${item.guid}' : item.globalKey;
      if (!seen.add(identity)) continue;
      ranked.add(item);
      if (ranked.length == limit) break;
    }
    return ranked;
  }

  /// Whether [items] are enough to show the row.
  static bool isWorthShowing(List<MediaItem> items) => items.length >= minimumItems;

  /// The libraries that feed the ranking: movie and show libraries the user
  /// has not hidden (the same visibility the Home hubs apply).
  static List<MediaLibrary> eligibleLibraries(Iterable<MediaLibrary> libraries, Set<String> hiddenLibraryKeys) => [
    for (final library in libraries)
      if (kinds.contains(library.kind) && !library.hidden && !hiddenLibraryKeys.contains(library.globalKey)) library,
  ];

  /// Fetches the row's titles: the top [size] of every eligible library by
  /// play count, merged and ranked by [select]. One library failing leaves
  /// its titles out; every library failing throws, so the caller can tell
  /// "nothing played" from "could not ask".
  static Future<List<MediaItem>> fetch({
    required Iterable<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(String serverId) clientFor,
  }) async {
    final eligible = eligibleLibraries(libraries, hiddenLibraryKeys);
    var failures = 0;
    var attempts = 0;
    final pages = await Future.wait([
      for (final library in eligible)
        () async {
          final serverId = library.serverId;
          final client = serverId == null ? null : clientFor(serverId);
          if (client == null) return const <MediaItem>[];
          attempts++;
          try {
            final page = await client.fetchLibraryPagedContent(
              library.id,
              query: LibraryQuery(kind: library.kind, limit: size, sort: sort),
              libraryKind: library.kind,
            );
            return page.items;
          } catch (e) {
            failures++;
            appLogger.d('Top 10: ${library.globalKey} unavailable', error: e);
            return const <MediaItem>[];
          }
        }(),
    ]);
    if (attempts > 0 && failures == attempts) throw StateError('Top 10: every library failed');
    return select([for (final page in pages) ...page]);
  }
}

/// The row's data, cached with the Home data: [DiscoverProvider] owns one and
/// asks it to [refresh] after each committed full pass, so a pull to refresh,
/// a stale resume or a server push refresh it together with the hubs. It never
/// blocks the Home: the hubs are already on screen when this starts.
class KTop10Controller extends ChangeNotifier {
  KTop10Controller({required this.fetch});

  /// Reads the candidate titles (see [KTop10.fetch]).
  final Future<List<MediaItem>> Function() fetch;

  List<MediaItem> _items = const [];
  int _generation = 0;
  bool _disposed = false;

  /// The ranked titles, empty until the first load lands.
  List<MediaItem> get items => _items;

  /// Whether the Home shows the row.
  bool get visible => KTop10.isWorthShowing(_items);

  /// Reloads the row. A failure leaves what was there (stale beats a flash);
  /// on a first load that is nothing, so the row stays hidden. Calls overlap
  /// safely: only the newest one lands.
  Future<void> refresh() async {
    final generation = ++_generation;
    try {
      final next = await fetch();
      if (_disposed || generation != _generation) return;
      if (_sameRanking(_items, next)) return;
      _items = List.unmodifiable(next);
      notifyListeners();
    } catch (e) {
      appLogger.d('Top 10: refresh failed', error: e);
    }
  }

  static bool _sameRanking(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].globalKey != b[i].globalKey || a[i].viewCount != b[i].viewCount) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
