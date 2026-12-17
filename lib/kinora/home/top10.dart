import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/library_query.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';

/// The row's titles in rank order, and whether they rank the last month
/// ([recent]) or all time.
typedef KTop10Ranking = ({List<MediaItem> items, bool recent});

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

  /// How far back the row looks.
  static const Duration window = Duration(days: 30);

  /// Most history rows read per server (five pages of 200).
  static const int maxHistoryRows = 1000;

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

  /// The row's data: the last [window]'s ranking, or the all-time one when
  /// the window holds fewer than [minimumItems] titles (or cannot be read).
  static Future<KTop10Ranking> fetch({
    required Iterable<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(String serverId) clientFor,
    DateTime Function()? now,
  }) async {
    List<MediaItem>? recent;
    try {
      recent = await fetchRecent(
        libraries: libraries,
        hiddenLibraryKeys: hiddenLibraryKeys,
        clientFor: clientFor,
        since: (now ?? DateTime.now)().subtract(window),
      );
    } catch (e) {
      appLogger.d('Top 10: the last $window are unavailable', error: e);
    }
    if (recent != null && isWorthShowing(recent)) return (items: recent, recent: true);
    final allTime = await fetchAllTime(
      libraries: libraries,
      hiddenLibraryKeys: hiddenLibraryKeys,
      clientFor: clientFor,
    );
    return (items: allTime, recent: false);
  }

  /// The ranking of the plays since [since]: every distinct viewing counts one
  /// for its movie, or for its episode's show. A viewing is one
  /// (account, title, local calendar day), so binging a season in a day is one
  /// viewing of the show, not twelve. The titles of the most viewings come
  /// back as real items (fetched by id) in rank order. A server that cannot
  /// answer is left out; all of them failing throws.
  static Future<List<MediaItem>> fetchRecent({
    required Iterable<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(String serverId) clientFor,
    required DateTime since,
  }) async {
    final all = libraries.toList();
    final serverIds = {
      for (final library in eligibleLibraries(all, hiddenLibraryKeys))
        if (library.serverId != null) library.serverId!,
    };
    final sinceSeconds = since.millisecondsSinceEpoch ~/ 1000;
    var failures = 0;
    var attempts = 0;
    // (serverId, title id) -> plays in the window and the latest of them.
    // [extra] counts plays beyond the distinct viewings: an entry that stands
    // for several plays (a Jellyfin title's PlayCount, see
    // [MediaPlayEvent.plays]) cannot say when each happened.
    final plays = <(String, String), ({Set<(String, String)> viewings, int extra, int last, MediaKind kind})>{};

    await Future.wait([
      for (final serverId in serverIds)
        () async {
          final client = clientFor(serverId);
          if (client == null) return;
          attempts++;
          try {
            final excluded = {
              for (final library in all)
                if (library.serverId == serverId && (library.hidden || hiddenLibraryKeys.contains(library.globalKey)))
                  library.id,
            };
            final events = await client.fetchPlaysSince(since, maxRows: maxHistoryRows, excludedLibraryIds: excluded);
            for (final event in events) {
              if (event.playedAt < sinceSeconds) continue;
              final isEpisode = event.kind == MediaKind.episode;
              final id = isEpisode ? event.seriesId : event.itemId;
              if (id == null || (!isEpisode && event.kind != MediaKind.movie)) continue;
              final key = (serverId, id);
              final seen = plays[key];
              final d = DateTime.fromMillisecondsSinceEpoch(event.playedAt * 1000);
              final viewing = (event.accountId ?? '', '${d.year}-${d.month}-${d.day}');
              plays[key] = (
                viewings: (seen?.viewings ?? <(String, String)>{})..add(viewing),
                extra: (seen?.extra ?? 0) + (event.plays > 1 ? event.plays - 1 : 0),
                last: seen == null || event.playedAt > seen.last ? event.playedAt : seen.last,
                kind: isEpisode ? MediaKind.show : MediaKind.movie,
              );
            }
          } catch (e) {
            failures++;
            appLogger.d('Top 10: plays of $serverId unavailable', error: e);
          }
        }(),
    ]);
    if (attempts > 0 && failures == attempts) throw StateError('Top 10: every server failed');

    // A few more than the row holds: some will be gone, hidden or duplicated.
    final ranked = plays.entries.toList()
      ..sort((a, b) {
        final byPlays = (b.value.viewings.length + b.value.extra).compareTo(a.value.viewings.length + a.value.extra);
        return byPlays != 0 ? byPlays : b.value.last.compareTo(a.value.last);
      });
    final candidates = ranked.take(size + 6).toList();
    final idsByServer = <String, List<String>>{};
    for (final entry in candidates) {
      (idsByServer[entry.key.$1] ??= []).add(entry.key.$2);
    }
    final fetched = <(String, String), MediaItem>{};
    await Future.wait([
      for (final entry in idsByServer.entries)
        () async {
          final client = clientFor(entry.key);
          if (client == null) return;
          try {
            for (final item in await client.fetchItemsByIds(entry.value)) {
              fetched[(entry.key, item.id)] = item;
            }
          } catch (e) {
            appLogger.d('Top 10: titles of ${entry.key} unavailable', error: e);
          }
        }(),
    ]);

    final result = <MediaItem>[];
    final seen = <String>{};
    for (final entry in candidates) {
      final item = fetched[entry.key];
      if (item == null || !kinds.contains(item.kind)) continue;
      final libraryKey = item.libraryGlobalKey;
      if (libraryKey != null && hiddenLibraryKeys.contains(libraryKey)) continue;
      final identity = item.guid != null && item.guid!.isNotEmpty ? '${item.kind.name}:${item.guid}' : item.globalKey;
      if (!seen.add(identity)) continue;
      result.add(item);
      if (result.length == size) break;
    }
    return result;
  }

  /// Fetches the all-time ranking: the top [size] of every eligible library by
  /// play count, merged and ranked by [select]. One library failing leaves
  /// its titles out; every library failing throws, so the caller can tell
  /// "nothing played" from "could not ask".
  static Future<List<MediaItem>> fetchAllTime({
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
    final ranked = select([for (final page in pages) ...page]);
    final missingByServer = <String, List<String>>{};
    for (final item in ranked) {
      final serverId = item.serverId;
      if (serverId == null || (item.clearLogoPath != null && item.clearLogoPath!.isNotEmpty)) continue;
      missingByServer.putIfAbsent(serverId, () => []).add(item.id);
    }
    if (missingByServer.isEmpty) return ranked;

    final fetchedByKey = <(String, String), MediaItem>{};
    await Future.wait([
      for (final entry in missingByServer.entries)
        () async {
          final client = clientFor(entry.key);
          if (client == null) return;
          try {
            for (final item in await client.fetchItemsByIds(entry.value)) {
              fetchedByKey[(entry.key, item.id)] = item;
            }
          } catch (e) {
            appLogger.d('Top 10: clearLogos for ${entry.key} unavailable', error: e);
          }
        }(),
    ]);
    if (fetchedByKey.isEmpty) return ranked;
    return [
      for (final item in ranked)
        if ((item.clearLogoPath == null || item.clearLogoPath!.isEmpty) && item.serverId != null)
          if (fetchedByKey[(item.serverId!, item.id)]?.clearLogoPath case final logo? when logo.isNotEmpty)
            item.copyWith(clearLogoPath: logo)
          else
            item
        else
          item,
    ];
  }
}

/// The row's data, cached with the Home data: [DiscoverProvider] owns one and
/// asks it to [refresh] after each committed full pass, so a pull to refresh,
/// a stale resume or a server push refresh it together with the hubs. It never
/// blocks the Home: the hubs are already on screen when this starts.
class KTop10Controller extends ChangeNotifier {
  // A private field cannot be a named initializing formal.
  // ignore: prefer_initializing_formals
  KTop10Controller({required this.fetch, bool enabled = true}) : _enabled = enabled;

  /// Reads the candidate titles (see [KTop10.fetch]).
  final Future<KTop10Ranking> Function() fetch;

  List<MediaItem> _items = const [];
  bool _recent = false;
  int _generation = 0;
  bool _disposed = false;
  bool _enabled;

  /// A refresh was asked for while the row was not wanted.
  bool _owed = false;

  /// How long the first refresh waits (zero: it starts at once). A slow TV
  /// holds it back past the first Home frames: the ranking reads several
  /// pages of play history per server and parses them on the UI isolate.
  Duration firstRefreshDelay = Duration.zero;
  bool _delayed = false;

  /// Whether this platform shows the row. Where it does not (desktop, car head
  /// units) nothing is fetched at all; a refresh asked for meanwhile is done
  /// when the row is first wanted.
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (value && _owed) unawaited(refresh());
  }

  /// The ranked titles, empty until the first load lands.
  List<MediaItem> get items => _items;

  /// Whether [items] rank the last [KTop10.window] (true) or all time.
  bool get recent => _recent;

  /// Whether the Home shows the row.
  bool get visible => KTop10.isWorthShowing(_items);

  /// Reloads the row. A failure leaves what was there (stale beats a flash);
  /// on a first load that is nothing, so the row stays hidden. Calls overlap
  /// safely: only the newest one lands.
  Future<void> refresh() async {
    if (!_enabled) {
      _owed = true;
      return;
    }
    _owed = false;
    final generation = ++_generation;
    try {
      if (!_delayed) {
        _delayed = true;
        if (firstRefreshDelay > Duration.zero) await Future<void>.delayed(firstRefreshDelay);
        if (_disposed || generation != _generation) return;
      }
      final next = await fetch();
      if (_disposed || generation != _generation) return;
      if (_recent == next.recent && _sameRanking(_items, next.items)) return;
      _items = List.unmodifiable(next.items);
      _recent = next.recent;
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
