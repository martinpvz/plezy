import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../media/library_query.dart';
import '../../media/media_filter.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../services/jellyfin_client.dart';
import '../../services/plex_client.dart';
import '../../utils/app_logger.dart';
import 'channel_catalog.dart';

/// Filter field of a title's production studio (Plex `studio`, MediaBrowser
/// `StudioIds`).
const String kChannelStudioField = 'studio';

/// Filter field of the network a show aired on. Plex only: Jellyfin and Emby
/// file networks under studios.
const String kChannelNetworkField = 'network';

/// Channels with fewer titles are not worth a tile.
const int kChannelMinTitles = 3;

/// One studio or network a library can be filtered by.
@immutable
class KStudioValue {
  const KStudioValue({required this.field, required this.value, required this.title});

  /// [kChannelStudioField] or [kChannelNetworkField].
  final String field;

  /// What the library's filter takes for it (Plex: the studio name or the
  /// network tag id; Jellyfin/Emby: the studio item id).
  final String value;

  /// Name as the server spells it.
  final String title;
}

typedef KStudioLister = Future<List<KStudioValue>> Function(MediaServerClient client, MediaLibrary library);
typedef KChannelClientFor = MediaServerClient? Function(String? serverId);

/// The distinct studios (and, on Plex show libraries, networks) of [library]:
/// one small request per field, never a scan of the library's items.
///
/// * Plex: `/library/sections/{id}/studio` and, for shows,
///   `/library/sections/{id}/network` (the filter-value listings Plex Web's
///   filter menu reads).
/// * Jellyfin and Emby: `/Studios?ParentId={id}&IncludeItemTypes=Movie|Series`.
Future<List<KStudioValue>> listLibraryStudioValues(MediaServerClient client, MediaLibrary library) async {
  if (client is PlexClient) {
    Future<List<KStudioValue>> values(String field) async {
      final rows = await client.getFilterValues('/library/sections/${library.id}/$field');
      return [
        for (final row in rows)
          if (row.title.isNotEmpty && row.key.isNotEmpty)
            KStudioValue(field: field, value: libraryFilterValueId(row.key, field), title: row.title),
      ];
    }

    final results = await Future.wait([
      values(kChannelStudioField),
      if (library.kind == MediaKind.show)
        // Optional: a server without the listing still has its studios.
        values(kChannelNetworkField).catchError((Object e) {
          appLogger.d('Channels: no network listing for ${library.globalKey}', error: e);
          return const <KStudioValue>[];
        }),
    ]);
    return [for (final list in results) ...list];
  }
  if (client is JellyfinClient) {
    final rows = await client.fetchLibraryStudios(library.id, libraryKind: library.kind);
    return [for (final row in rows) KStudioValue(field: kChannelStudioField, value: row.key, title: row.title)];
  }
  return const [];
}

/// One server-side selection of a channel's titles: a library plus the filter
/// clauses that pick them. A channel has one or two per library.
@immutable
class KChannelLeg {
  const KChannelLeg({required this.serverId, required this.libraryId, required this.kind, required this.filters});

  final String? serverId;
  final String libraryId;
  final MediaKind kind;
  final List<LibraryFilter> filters;

  Map<String, Object?> toJson() => {
    'server': serverId,
    'library': libraryId,
    'kind': kind.name,
    'filters': [for (final filter in filters) filter.toStorageJson()],
  };

  static KChannelLeg? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final libraryId = raw['library'];
    final kind = MediaKind.values.asNameMap()[raw['kind']];
    final filters = [
      for (final entry in (raw['filters'] as List?) ?? const <Object?>[]) ?LibraryFilter.fromStorageJson(entry),
    ];
    if (libraryId is! String || kind == null || filters.isEmpty) return null;
    return KChannelLeg(serverId: raw['server'] as String?, libraryId: libraryId, kind: kind, filters: filters);
  }
}

/// Groups a library's [values] into channels and builds the filter clauses
/// that select each channel's titles there.
///
/// Where a library tells networks from studios (Plex shows), the catalogue's
/// rule "a streaming service's own name beats a production company" is kept
/// server-side: a channel's studio selection leaves out the shows that aired
/// on another channel's service.
Map<String, List<KChannelLeg>> buildChannelLegs(MediaLibrary library, List<KStudioValue> values) {
  final byChannel = <String, Map<String, Set<String>>>{};
  final streamerNetworks = <String, Set<String>>{};
  for (final entry in values) {
    // Plex joins a clause's values with commas; a name with one cannot be sent.
    if (entry.value.isEmpty || entry.value.contains(',')) continue;
    final match = KChannelCatalog.match(entry.title);
    if (match == null) continue;
    final id = match.channel.id;
    byChannel.putIfAbsent(id, () => {}).putIfAbsent(entry.field, () => {}).add(entry.value);
    if (entry.field == kChannelNetworkField && match.streamer) {
      streamerNetworks.putIfAbsent(id, () => {}).add(entry.value);
    }
  }

  KChannelLeg leg(List<LibraryFilter> filters) =>
      KChannelLeg(serverId: library.serverId, libraryId: library.id, kind: library.kind, filters: filters);

  final legs = <String, List<KChannelLeg>>{};
  for (final MapEntry(key: id, value: fields) in byChannel.entries) {
    final networks = fields[kChannelNetworkField];
    final studios = fields[kChannelStudioField];
    final foreign = [
      for (final MapEntry(key: other, value: ids) in streamerNetworks.entries)
        if (other != id) ...ids,
    ];
    legs[id] = [
      if (networks != null) leg([LibraryFilter(field: kChannelNetworkField, values: networks.toList())]),
      if (studios != null)
        leg([
          LibraryFilter(field: kChannelStudioField, values: studios.toList()),
          if (foreign.isNotEmpty)
            LibraryFilter(field: kChannelNetworkField, op: LibraryFilterOperator.isNot, values: foreign),
        ]),
    ];
  }
  return legs;
}

/// Artwork of one of the channel's titles, for its Home tile and page header.
@immutable
class KChannelArt {
  const KChannelArt({required this.serverId, this.posterPath, this.backdropPath});
  final String? serverId;
  final String? posterPath;
  final String? backdropPath;

  Map<String, Object?> toJson() => {'server': serverId, 'poster': ?posterPath, 'backdrop': ?backdropPath};

  static KChannelArt? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final poster = raw['poster'] as String?;
    final backdrop = raw['backdrop'] as String?;
    if (poster == null && backdrop == null) return null;
    return KChannelArt(serverId: raw['server'] as String?, posterPath: poster, backdropPath: backdrop);
  }
}

/// A channel the user has titles of.
@immutable
class KChannelSummary {
  const KChannelSummary({required this.channel, required this.count, required this.legs, required this.art});

  final KChannel channel;

  /// Titles in the channel (an upper bound when a show matches by both its
  /// network and its studio).
  final int count;
  final List<KChannelLeg> legs;

  /// Most recently added first.
  final List<KChannelArt> art;

  Map<String, Object?> toJson() => {
    'id': channel.id,
    'count': count,
    'legs': [for (final leg in legs) leg.toJson()],
    'art': [for (final entry in art) entry.toJson()],
  };

  static KChannelSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final channel = raw['id'] is String ? KChannelCatalog.byId(raw['id'] as String) : null;
    final count = raw['count'];
    final legs = [for (final entry in (raw['legs'] as List?) ?? const <Object?>[]) ?KChannelLeg.fromJson(entry)];
    if (channel == null || count is! int || legs.isEmpty) return null;
    return KChannelSummary(
      channel: channel,
      count: count,
      legs: legs,
      art: [for (final entry in (raw['art'] as List?) ?? const <Object?>[]) ?KChannelArt.fromJson(entry)],
    );
  }
}

/// Persisted copy of the last channel list, so the Home row is there on the
/// first frame of the next launch.
abstract interface class KChannelsStore {
  Future<String?> read();
  Future<void> write(String value);
}

class _PrefsChannelsStore implements KChannelsStore {
  const _PrefsChannelsStore();
  static const String _key = 'kinora_channels_v1';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String value) async => (await SharedPreferences.getInstance()).setString(_key, value);
}

/// The rows of a channel's page.
enum KChannelShelfKind { recentlyAdded, continueWatching, movies, shows }

@immutable
class KChannelShelf {
  const KChannelShelf({required this.items, required this.more});
  static const KChannelShelf empty = KChannelShelf(items: [], more: false);
  final List<MediaItem> items;

  /// Whether the channel holds more titles of this row than [items].
  final bool more;
}

/// Finds the user's channels and serves their titles, with every result
/// cached: nothing here runs per frame or scans a library.
///
/// The channel list is cached per set of libraries (server and library ids):
/// in memory for the session and on disk across launches. A cached list is
/// shown at once and refreshed in the background when it is older than
/// [listTtl], when a library's server-side update stamp moved, or on demand
/// ([load] with `force`). Shelves are cached in memory for [shelfTtl].
class KChannelsRepository {
  KChannelsRepository({
    this._studioLister = listLibraryStudioValues,
    this._store = const _PrefsChannelsStore(),
    this._now = DateTime.now,
  });

  static KChannelsRepository instance = KChannelsRepository();

  static const Duration listTtl = Duration(hours: 6);
  static const Duration shelfTtl = Duration(minutes: 5);

  /// Requests in flight at once while counting channels.
  static const int _probeConcurrency = 3;

  /// Titles asked for per selection while counting: enough for the tile and
  /// the page header's wall.
  static const int _probeSize = 12;
  static const int shelfSize = 24;
  static const int _maxDrained = 3000;

  final KStudioLister _studioLister;
  final KChannelsStore _store;
  final DateTime Function() _now;

  /// The user's channels (at least [kChannelMinTitles] titles each, largest
  /// first), or null while unknown.
  ValueListenable<List<KChannelSummary>?> get channels => _channels;
  final ValueNotifier<List<KChannelSummary>?> _channels = ValueNotifier(null);

  String? _signature;
  String? _stamp;
  DateTime? _loadedAt;
  String? _encoded;
  bool _storeRead = false;
  Future<void>? _inFlight;
  String? _inFlightSignature;
  final Map<(String, KChannelShelfKind), (DateTime, KChannelShelf)> _shelves = {};

  static bool _eligible(MediaLibrary library) =>
      (library.kind == MediaKind.movie || library.kind == MediaKind.show) && !library.hidden && !library.isShared;

  /// Makes [channels] current for [libraries] (hidden ones already left
  /// out). Returns once the list is known; a stale cached list is published
  /// first and replaced when the refresh lands.
  Future<void> load({
    required List<MediaLibrary> libraries,
    required KChannelClientFor clientFor,
    bool force = false,
  }) async {
    final eligible = [
      for (final library in libraries)
        if (_eligible(library) && clientFor(library.serverId) != null) library,
    ]..sort((a, b) => a.globalKey.compareTo(b.globalKey));
    final signature = eligible.map((l) => l.globalKey).join('|');
    final stamp = eligible.map((l) => l.updatedAt ?? 0).join(',');

    if (signature != _signature) {
      _signature = signature;
      _stamp = null;
      _loadedAt = null;
      _encoded = null;
      _shelves.clear();
      _channels.value = eligible.isEmpty ? const [] : null;
      _storeRead = false;
    }
    if (eligible.isEmpty) return;

    if (!_storeRead) {
      _storeRead = true;
      await _restore(signature);
      if (signature != _signature) return;
    }

    final loadedAt = _loadedAt;
    final fresh = loadedAt != null && _stamp == stamp && _now().difference(loadedAt) < listTtl;
    if (fresh && !force) return;

    if (_inFlight != null && _inFlightSignature == signature) return _inFlight;
    final run = _refresh(eligible, clientFor, signature: signature, stamp: stamp);
    _inFlightSignature = signature;
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) {
        _inFlight = null;
        _inFlightSignature = null;
      }
    }
  }

  Future<void> _restore(String signature) async {
    try {
      final raw = await _store.read();
      if (raw == null || signature != _signature) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['signature'] != signature) return;
      final savedAt = decoded['savedAt'];
      final list = [
        for (final entry in (decoded['channels'] as List?) ?? const <Object?>[]) ?KChannelSummary.fromJson(entry),
      ];
      _stamp = decoded['stamp'] as String?;
      _loadedAt = savedAt is int ? DateTime.fromMillisecondsSinceEpoch(savedAt) : null;
      _publish(list);
    } catch (e) {
      appLogger.d('Channels: cached list unreadable', error: e);
    }
  }

  void _publish(List<KChannelSummary> list) {
    final encoded = jsonEncode([for (final summary in list) summary.toJson()]);
    // An unchanged list keeps its identity: the Home row does not rebuild.
    if (encoded == _encoded && _channels.value != null) return;
    _encoded = encoded;
    _shelves.clear();
    _channels.value = List.unmodifiable(list);
  }

  Future<void> _refresh(
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor, {
    required String signature,
    required String stamp,
  }) async {
    var complete = true;
    final perLibrary = await Future.wait([
      for (final library in libraries)
        () async {
          try {
            final values = await _studioLister(clientFor(library.serverId)!, library);
            return buildChannelLegs(library, values);
          } catch (e) {
            complete = false;
            appLogger.d('Channels: studios unavailable for ${library.globalKey}', error: e);
            return const <String, List<KChannelLeg>>{};
          }
        }(),
    ]);
    if (signature != _signature) return;

    final legsByChannel = <String, List<KChannelLeg>>{};
    for (final legs in perLibrary) {
      for (final MapEntry(key: id, value: list) in legs.entries) {
        legsByChannel.putIfAbsent(id, () => []).addAll(list);
      }
    }

    // Count each candidate with one small page per selection.
    final jobs = <(String, KChannelLeg)>[
      for (final MapEntry(key: id, value: legs) in legsByChannel.entries)
        for (final leg in legs) (id, leg),
    ];
    final probes = <String, List<(KChannelLeg, LibraryPage<MediaItem>)>>{};
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length) {
        final (id, leg) = jobs[next++];
        try {
          final page = await _fetch(leg, clientFor, sort: _sortFor(KChannelShelfKind.recentlyAdded), limit: _probeSize);
          probes.putIfAbsent(id, () => []).add((leg, page));
        } catch (e) {
          complete = false;
          appLogger.d('Channels: count failed for $id', error: e);
        }
      }
    }

    await Future.wait([for (var i = 0; i < _probeConcurrency; i++) worker()]);
    if (signature != _signature) return;

    final summaries = <KChannelSummary>[];
    for (final channel in KChannelCatalog.channels) {
      final results = probes[channel.id];
      if (results == null) continue;
      final seen = <String>{};
      final sample = <MediaItem>[];
      var total = 0;
      var exact = true;
      for (final (_, page) in results) {
        total += page.totalCount;
        if (page.totalCount > page.items.length) exact = false;
        for (final item in page.items) {
          if (seen.add(item.globalKey)) sample.add(item);
        }
      }
      // Every selection fit in its page: the de-duplicated sample is the count.
      final count = exact ? sample.length : total;
      if (count < kChannelMinTitles) continue;
      sample.sort((a, b) => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0));
      summaries.add(
        KChannelSummary(
          channel: channel,
          count: count,
          legs: [
            for (final (leg, page) in results)
              if (page.totalCount > 0 || page.items.isNotEmpty) leg,
          ],
          art: [
            for (final item in sample)
              if (item.thumbPath != null || item.artPath != null)
                KChannelArt(serverId: item.serverId, posterPath: item.thumbPath, backdropPath: item.artPath),
          ],
        ),
      );
    }
    // Largest first; the catalogue's order breaks ties (the sort is stable).
    summaries.sort((a, b) => b.count.compareTo(a.count));

    // A partial answer (a server did not respond) never replaces a list
    // that is already known, and is never written to disk.
    if (!complete && _channels.value != null && _channels.value!.isNotEmpty) return;
    _publish(summaries);
    if (!complete) return;
    _stamp = stamp;
    _loadedAt = _now();
    unawaited(
      _store
          .write(
            jsonEncode({
              'signature': signature,
              'stamp': stamp,
              'savedAt': _loadedAt!.millisecondsSinceEpoch,
              'channels': [for (final summary in summaries) summary.toJson()],
            }),
          )
          .catchError((Object e) => appLogger.d('Channels: list not saved', error: e)),
    );
  }

  static LibrarySort _sortFor(KChannelShelfKind kind) => switch (kind) {
    KChannelShelfKind.recentlyAdded => const LibrarySort(field: 'addedAt'),
    KChannelShelfKind.continueWatching => const LibrarySort(field: 'lastViewedAt'),
    KChannelShelfKind.movies || KChannelShelfKind.shows => const LibrarySort(field: 'originallyAvailableAt'),
  };

  static Comparator<MediaItem> _orderFor(KChannelShelfKind kind) => switch (kind) {
    KChannelShelfKind.recentlyAdded => (a, b) => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0),
    KChannelShelfKind.continueWatching => (a, b) => (b.lastViewedAt ?? 0).compareTo(a.lastViewedAt ?? 0),
    KChannelShelfKind.movies || KChannelShelfKind.shows => (a, b) => _released(b).compareTo(_released(a)),
  };

  static String _released(MediaItem item) => item.originallyAvailableAt ?? '${item.year ?? ''}';

  static Iterable<KChannelLeg> _legsFor(KChannelSummary summary, KChannelShelfKind kind) => switch (kind) {
    KChannelShelfKind.movies => summary.legs.where((leg) => leg.kind == MediaKind.movie),
    KChannelShelfKind.shows => summary.legs.where((leg) => leg.kind == MediaKind.show),
    _ => summary.legs,
  };

  static bool _inProgress(MediaItem item) => item.hasActiveProgress || item.isPartiallyWatched;

  Future<LibraryPage<MediaItem>> _fetch(
    KChannelLeg leg,
    KChannelClientFor clientFor, {
    required LibrarySort sort,
    required int limit,
    int offset = 0,
  }) {
    final client = clientFor(leg.serverId);
    if (client == null) return Future.value(const LibraryPage<MediaItem>(items: [], totalCount: 0));
    return client.fetchLibraryPagedContent(
      leg.libraryId,
      query: LibraryQuery(kind: leg.kind, offset: offset, limit: limit, sort: sort, filters: leg.filters),
      libraryKind: leg.kind,
    );
  }

  /// The first titles of one row of [summary]'s page. Cached; a selection
  /// that fails is left out (the row shows what the others returned).
  Future<KChannelShelf> shelf(KChannelSummary summary, KChannelShelfKind kind, KChannelClientFor clientFor) async {
    final key = (summary.channel.id, kind);
    final cached = _shelves[key];
    if (cached != null && _now().difference(cached.$1) < shelfTtl) return cached.$2;

    final legs = _legsFor(summary, kind).toList();
    if (legs.isEmpty) return KChannelShelf.empty;
    final pages = await Future.wait([
      for (final leg in legs)
        _fetch(leg, clientFor, sort: _sortFor(kind), limit: shelfSize).catchError((Object e) {
          appLogger.d('Channels: ${kind.name} unavailable for ${summary.channel.id}', error: e);
          return const LibraryPage<MediaItem>(items: [], totalCount: 0);
        }),
    ]);
    final seen = <String>{};
    var merged = <MediaItem>[
      for (final page in pages)
        for (final item in page.items)
          if (seen.add(item.globalKey)) item,
    ];
    var more = pages.any((page) => page.totalCount > page.items.length) || merged.length > shelfSize;
    if (kind == KChannelShelfKind.continueWatching) {
      merged = merged.where(_inProgress).toList();
      more = false;
    }
    if (legs.length > 1) merged.sort(_orderFor(kind));
    if (merged.length > shelfSize) merged = merged.sublist(0, shelfSize);
    final result = KChannelShelf(items: List.unmodifiable(merged), more: more);
    _shelves[key] = (_now(), result);
    return result;
  }

  /// Every title of one row, for its "see all" grid. Paged server-side.
  Future<List<MediaItem>> everything(
    KChannelSummary summary,
    KChannelShelfKind kind,
    KChannelClientFor clientFor,
  ) async {
    final legs = _legsFor(summary, kind).toList();
    final seen = <String>{};
    final all = <MediaItem>[];
    for (final leg in legs) {
      if (all.length >= _maxDrained) break;
      final items = await drainPages<MediaItem>(
        (start, size) => _fetch(leg, clientFor, sort: _sortFor(kind), limit: size, offset: start),
        pageSize: 100,
      );
      for (final item in items) {
        if (seen.add(item.globalKey)) all.add(item);
      }
    }
    if (legs.length > 1) all.sort(_orderFor(kind));
    return all;
  }
}
