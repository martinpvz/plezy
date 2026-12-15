import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../media/library_query.dart';
import '../../media/media_filter.dart';
import '../../media/media_item.dart';
import '../resume_progress.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../services/jellyfin_client.dart';
import '../../services/plex_client.dart';
import '../../services/plex_discover_client.dart';
import '../../utils/app_logger.dart';
import 'channel_availability.dart';
import '../idle_gate.dart';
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

  /// Whether [other] selects the same titles.
  bool sameAs(KChannelLeg other) =>
      serverId == other.serverId &&
      libraryId == other.libraryId &&
      kind == other.kind &&
      listEquals(filters, other.filters);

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

  bool sameAs(KChannelArt other) =>
      serverId == other.serverId && posterPath == other.posterPath && backdropPath == other.backdropPath;

  static KChannelArt? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final poster = raw['poster'] as String?;
    final backdrop = raw['backdrop'] as String?;
    if (poster == null && backdrop == null) return null;
    return KChannelArt(serverId: raw['server'] as String?, posterPath: poster, backdropPath: backdrop);
  }
}

/// A title that is in a channel because it can be watched on the service
/// today, not because of who made it.
@immutable
class KChannelExtra {
  const KChannelExtra({
    required this.serverId,
    required this.id,
    required this.kind,
    required this.addedAt,
    required this.released,
  });

  final String? serverId;

  /// Server item id.
  final String id;
  final MediaKind kind;
  final int addedAt;

  /// Release date or year, comparable as text.
  final String released;

  List<Object?> toJson() => [serverId, id, kind == MediaKind.show ? 's' : 'm', addedAt, released];

  bool sameAs(KChannelExtra other) =>
      serverId == other.serverId &&
      id == other.id &&
      kind == other.kind &&
      addedAt == other.addedAt &&
      released == other.released;

  static KChannelExtra? fromJson(Object? raw) {
    if (raw is! List || raw.length < 5 || raw[1] is! String) return null;
    return KChannelExtra(
      serverId: raw[0] as String?,
      id: raw[1] as String,
      kind: raw[2] == 's' ? MediaKind.show : MediaKind.movie,
      addedAt: raw[3] is int ? raw[3] as int : 0,
      released: raw[4] is String ? raw[4] as String : '',
    );
  }
}

/// A channel the user has titles of.
@immutable
class KChannelSummary {
  const KChannelSummary({
    required this.channel,
    required this.count,
    required this.legs,
    required this.art,
    this.extras = const [],
  });

  final KChannel channel;

  /// Titles in the channel, by origin or by availability (an upper bound
  /// when a show matches by both its network and its studio).
  final int count;

  /// The selections of the titles that come from the channel.
  final List<KChannelLeg> legs;

  /// The titles available on the channel's service that [legs] do not
  /// select, most recently added first.
  final List<KChannelExtra> extras;

  /// Most recently added first.
  final List<KChannelArt> art;

  Map<String, Object?> toJson() => {
    'id': channel.id,
    'count': count,
    'legs': [for (final leg in legs) leg.toJson()],
    if (extras.isNotEmpty) 'extras': [for (final extra in extras) extra.toJson()],
    'art': [for (final entry in art) entry.toJson()],
  };

  /// Whether [other] says the same about the same channel: what the saved
  /// copy of a list holds, compared without writing either out.
  bool sameAs(KChannelSummary other) =>
      channel.id == other.channel.id &&
      count == other.count &&
      _sameList(legs, other.legs, (a, b) => a.sameAs(b)) &&
      _sameList(extras, other.extras, (a, b) => a.sameAs(b)) &&
      _sameList(art, other.art, (a, b) => a.sameAs(b));

  static KChannelSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final channel = raw['id'] is String ? KChannelCatalog.byId(raw['id'] as String) : null;
    final count = raw['count'];
    final legs = [for (final entry in (raw['legs'] as List?) ?? const <Object?>[]) ?KChannelLeg.fromJson(entry)];
    final extras = [for (final entry in (raw['extras'] as List?) ?? const <Object?>[]) ?KChannelExtra.fromJson(entry)];
    if (channel == null || count is! int || (legs.isEmpty && extras.isEmpty)) return null;
    return KChannelSummary(
      channel: channel,
      count: count,
      legs: legs,
      extras: extras,
      art: [for (final entry in (raw['art'] as List?) ?? const <Object?>[]) ?KChannelArt.fromJson(entry)],
    );
  }
}

bool _sameList<T>(List<T> a, List<T> b, bool Function(T, T) same) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!same(a[i], b[i])) return false;
  }
  return true;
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
  const KChannelShelf({required this.items, required this.more, this.failed = false});
  static const KChannelShelf empty = KChannelShelf(items: [], more: false);
  final List<MediaItem> items;

  /// A selection (or a batch of availability titles) did not answer: the row
  /// holds what the others returned. Such a shelf is not cached, so asking
  /// again reaches the server.
  final bool failed;

  /// Whether the channel holds more titles of this row than [items].
  final bool more;
}

/// What the servers said about the titles that come from each channel.
class _Origin {
  _Origin(this.probes, {required this.complete, required this.at});
  final Map<String, List<(KChannelLeg, LibraryPage<MediaItem>)>> probes;

  /// False when a server did not answer.
  final bool complete;
  final DateTime at;

  /// Ids of the shows a network selection picks, asked once per origin.
  final Map<String, Future<Set<String>?>> networkMembers = {};
}

/// Finds the user's channels and serves their titles, with every result
/// cached: nothing here runs per frame.
///
/// A title is in a channel by origin (its studio or network, asked of the
/// server as a filter) or, for Plex users signed in to plex.tv, because the
/// service carries it today (see `channel_availability.dart`).
///
/// The channel list is cached per set of libraries (server and library ids):
/// in memory for the session and on disk across launches. A cached list is
/// shown at once and refreshed in the background when it is older than
/// [listTtl], when a library's server-side update stamp moved, or on demand
/// ([load] with `force`). Shelves are cached in memory for [shelfTtl].
///
/// Availability is asked per title and kept for [availabilityTtl] in its own
/// cache file; each launch asks only for the titles it does not know or
/// whose answer expired, at most [maxNewLookups] + [maxRenewLookups] of them.
class KChannelsRepository {
  KChannelsRepository({
    this._studioLister = listLibraryStudioValues,
    this._store = const _PrefsChannelsStore(),
    this._now = DateTime.now,
    this._availabilityStore = const KAvailabilityFileStore(),
    this._indexer = listLibraryIndex,
    this._itemsByIds = fetchItemsByIds,
    KIdleGate? idle,
  }) : _idle = idle ?? KIdleGate.instance;

  static KChannelsRepository instance = KChannelsRepository();

  static const Duration listTtl = Duration(hours: 6);
  static const Duration shelfTtl = Duration(minutes: 5);

  /// How long Discover's answer for a title is trusted. Where a title is
  /// streaming changes over weeks, and every answer costs one request.
  static const Duration availabilityTtl = Duration(days: 7);

  /// A library is listed again when its update stamp moved, or this old.
  static const Duration indexTtl = Duration(days: 1);

  /// Discover lookups per [load] for titles never asked about, newest
  /// first; the rest wait for the next launch.
  static const int maxNewLookups = 400;

  /// Discover lookups per [load] to renew expired answers, oldest first.
  /// An expired answer stays in use until replaced, so renewals trickle in
  /// over several launches instead of re-asking a whole library at once.
  static const int maxRenewLookups = 150;

  /// Most Discover requests one [load] issues.
  static const int maxLookupsPerRefresh = maxNewLookups + maxRenewLookups;

  /// Lookups between two saves of the cache (and updates of the row).
  static const int _lookupChunk = 250;
  static const int _lookupConcurrency = 3;

  /// Failures in a row after which a pass gives up until the next launch.
  static const int _lookupMaxFailures = 5;

  /// Requests in flight at once while counting channels.
  static const int _probeConcurrency = 3;

  /// Titles asked for per selection while counting: enough for the tile and
  /// the page header's wall.
  static const int _probeSize = 12;
  static const int shelfSize = 24;

  /// Ids per `/library/metadata/{ids}` request.
  static const int _idBatch = 50;

  /// Most titles of one selection read, newest watched first, to find the
  /// ones still in progress: pages of [shelfSize]*4, up to [_progressMaxPages].
  static const int _progressMaxPages = 10;

  /// Most availability titles looked at for the "in progress" row.
  static const int _progressExtrasScan = 600;

  final KStudioLister _studioLister;
  final KChannelsStore _store;
  final DateTime Function() _now;
  final KAvailabilityStore _availabilityStore;
  final KLibraryIndexer _indexer;
  final KItemsByIds _itemsByIds;

  /// Everything here that costs the UI thread something (a list published
  /// to the Home row, a cache written out, the next lookup's answer) waits
  /// while the user is scrolling or a page is flying in or out.
  final KIdleGate _idle;

  /// Titles of a library's listing turned into index entries between two
  /// yields to the event loop.
  static const int _indexSlice = 500;

  /// The user's channels (at least [kChannelMinTitles] titles each, largest
  /// first), or null while unknown.
  ValueListenable<List<KChannelSummary>?> get channels => _channels;
  final ValueNotifier<List<KChannelSummary>?> _channels = ValueNotifier(null);

  /// Counts the profile switches (and the clearing of what a profile saw):
  /// an answer that was asked before a change is the previous profile's and
  /// is never kept or shown.
  ValueListenable<int> get profileEpoch => _profileEpoch;
  final ValueNotifier<int> _profileEpoch = ValueNotifier(0);

  String? _profileId;
  bool _profileAdopted = false;
  String? _signature;
  String? _stamp;
  DateTime? _loadedAt;
  bool _storeRead = false;
  Future<void>? _inFlight;
  String? _inFlightSignature;
  _Origin? _origin;
  Future<KAvailabilityCache>? _availability;
  final Map<String, (String, List<MediaItem>)> _extraSamples = {};
  final Map<(String, KChannelShelfKind), (DateTime, KChannelShelf)> _shelves = {};

  /// Binds the repository to the active profile. Everything it holds (the
  /// list, its saved copy, the shelves with their watch progress, the
  /// libraries' title indexes) is what *that* profile's token was shown: a
  /// kids or managed profile on the same server sees other titles and other
  /// progress. Another profile than the one adopted last empties the
  /// in-memory state, and the saved list and indexes are keyed by profile, so
  /// the next profile never reads them. Call before [load]; [fromBuild] when
  /// that is inside a widget's build.
  void adoptProfile(String? profileId, {bool fromBuild = false}) {
    if (_profileAdopted && profileId == _profileId) return;
    final switched = _profileAdopted;
    _profileAdopted = true;
    _profileId = profileId;
    if (switched || _signature != null) _profileEpoch.value++;
    if (_signature == null) return;
    _signature = null;
    _stamp = null;
    _loadedAt = null;
    _origin = null;
    _extraSamples.clear();
    _shelves.clear();
    _storeRead = false;
    if (_channels.value == null) return;
    // From a build, listeners are told right after it.
    if (fromBuild) {
      scheduleMicrotask(() {
        if (_signature == null && _channels.value != null) _channels.value = null;
      });
    } else {
      _channels.value = null;
    }
  }

  /// Key of [library]'s title index in the availability cache.
  String _indexKey(MediaLibrary library) => '${_profileId ?? ''}#${library.globalKey}';

  static bool _eligible(MediaLibrary library) =>
      (library.kind == MediaKind.movie || library.kind == MediaKind.show) && !library.hidden && !library.isShared;

  /// Makes [channels] current for [libraries] (hidden ones already left
  /// out). A stale cached list is published first and replaced when the
  /// refresh lands.
  ///
  /// With [availability], titles also join the channels they can be watched
  /// on; its lookups run after the list is published and update it when
  /// they change it. Without it (or when it yields no source) channels are
  /// origin-only.
  Future<void> load({
    required List<MediaLibrary> libraries,
    required KChannelClientFor clientFor,
    KAvailabilitySourceFactory? availability,
    bool force = false,
  }) async {
    final eligible = [
      for (final library in libraries)
        if (_eligible(library) && clientFor(library.serverId) != null) library,
    ]..sort((a, b) => a.globalKey.compareTo(b.globalKey));
    final signature = '${_profileId ?? ''}#${eligible.map((l) => l.globalKey).join('|')}';
    final stamp = eligible.map((l) => l.updatedAt ?? 0).join(',');

    if (signature != _signature) {
      _signature = signature;
      _stamp = null;
      _loadedAt = null;
      _origin = null;
      _extraSamples.clear();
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

    if (_inFlight != null && _inFlightSignature == signature) return _inFlight;
    final run = _run(eligible, clientFor, availability, signature: signature, stamp: stamp, force: force);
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

  Future<void> _run(
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor,
    KAvailabilitySourceFactory? availability, {
    required String signature,
    required String stamp,
    required bool force,
  }) async {
    final cache = availability == null ? null : (_availability ??= readAvailabilityCache(_availabilityStore));
    final loadedAt = _loadedAt;
    final fresh = loadedAt != null && _stamp == stamp && _now().difference(loadedAt) < listTtl;
    if (!fresh || force) {
      final origin = await _gatherOrigin(libraries, clientFor);
      if (signature != _signature) return;
      _origin = origin;
      await _publishComposed(
        origin,
        libraries,
        clientFor,
        cache: cache == null ? null : await cache,
        signature: signature,
        stamp: stamp,
      );
      if (signature != _signature) return;
    }
    if (availability == null || cache == null) return;
    try {
      await _syncAvailability(libraries, clientFor, availability, await cache, signature: signature, stamp: stamp);
    } catch (e) {
      // Origin-only channels are what the user keeps.
      appLogger.d('Channels: availability pass failed', error: e);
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
      if (!await _rested(signature)) return;
      _publish(list);
    } catch (e) {
      appLogger.d('Channels: cached list unreadable', error: e);
    }
  }

  /// Waits for the user to stop scrolling (and for a page on its way in or
  /// out to land). False when the libraries changed meanwhile: what the
  /// caller was about to do is no longer wanted.
  Future<bool> _rested(String signature) async {
    if (_idle.busy) await _idle.whenIdle();
    return signature == _signature;
  }

  /// Call only after [_rested]: a new list rebuilds the Home row.
  void _publish(List<KChannelSummary> list) {
    // An unchanged list keeps its identity: the Home row does not rebuild.
    // Compared as it stands, not through its JSON: writing every channel's
    // titles out just to compare two strings was UI-thread time on each pass.
    final current = _channels.value;
    if (current != null && _sameList(current, list, (a, b) => a.sameAs(b))) return;
    _shelves.clear();
    _channels.value = List.unmodifiable(list);
  }

  /// Asks the servers which channels the libraries' studios and networks
  /// belong to, and counts each with one small page per selection.
  Future<_Origin> _gatherOrigin(List<MediaLibrary> libraries, KChannelClientFor clientFor) async {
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

    final legsByChannel = <String, List<KChannelLeg>>{};
    for (final legs in perLibrary) {
      for (final MapEntry(key: id, value: list) in legs.entries) {
        legsByChannel.putIfAbsent(id, () => []).addAll(list);
      }
    }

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
    return _Origin(probes, complete: complete, at: _now());
  }

  static bool _sameTitles(List<KIndexedTitle> a, List<KIndexedTitle> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.discoverId != y.discoverId ||
          x.addedAt != y.addedAt ||
          x.released != y.released ||
          x.origin != y.origin) {
        return false;
      }
    }
    return true;
  }

  static bool _isNetworkLeg(KChannelLeg leg) =>
      leg.filters.length == 1 &&
      leg.filters.first.field == kChannelNetworkField &&
      leg.filters.first.op == LibraryFilterOperator.is_;

  /// The titles each channel gains by availability: those a service carries
  /// that the channel's origin selections do not already pick.
  Future<Map<String, List<KChannelExtra>>> _extrasFor(
    _Origin origin,
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor,
    KAvailabilityCache cache,
  ) async {
    final byChannel = <String, List<KChannelExtra>>{};
    // Shows whose origin cannot be told from the index alone: the server
    // files their network apart from their studio.
    final byNetwork = <(MediaLibrary, KChannelLeg, String), List<KChannelExtra>>{};
    for (final library in libraries) {
      final index = cache.libraries[_indexKey(library)];
      if (index == null) continue;
      for (final title in index.titles) {
        final channels = cache.titles[title.discoverId]?.channels;
        if (channels == null || channels.isEmpty) continue;
        for (final id in channels) {
          if (title.origin == id) continue;
          final extra = KChannelExtra(
            serverId: library.serverId,
            id: title.id,
            kind: library.kind,
            addedAt: title.addedAt,
            released: title.released,
          );
          KChannelLeg? network;
          if (library.kind == MediaKind.show) {
            for (final (leg, _) in origin.probes[id] ?? const <(KChannelLeg, LibraryPage<MediaItem>)>[]) {
              if (leg.serverId == library.serverId && leg.libraryId == library.id && _isNetworkLeg(leg)) network = leg;
            }
          }
          if (network == null) {
            byChannel.putIfAbsent(id, () => []).add(extra);
          } else {
            byNetwork.putIfAbsent((library, network, id), () => []).add(extra);
          }
        }
      }
    }

    for (final MapEntry(key: (library, leg, id), value: candidates) in byNetwork.entries) {
      final members = await origin.networkMembers.putIfAbsent('${library.globalKey}#$id', () async {
        final client = clientFor(library.serverId);
        if (client == null) return null;
        try {
          final rows = await _indexer(client, library, filters: leg.filters);
          return rows == null ? null : {for (final row in rows) row.ratingKey};
        } catch (e) {
          appLogger.d('Channels: network members unavailable for $id', error: e);
          return null;
        }
      });
      byChannel.putIfAbsent(id, () => []).addAll([
        for (final extra in candidates)
          if (members == null || !members.contains(extra.id)) extra,
      ]);
    }
    for (final list in byChannel.values) {
      list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    }
    return byChannel;
  }

  /// The items behind [extras], asked by id in batches. Titles a server no
  /// longer has, and batches that fail, are left out.
  Future<List<MediaItem>> _fetchExtras(
    List<KChannelExtra> extras,
    KChannelClientFor clientFor, {
    void Function()? onFailure,
  }) async {
    if (extras.isEmpty) return const [];
    final byServer = <String?, List<String>>{};
    for (final extra in extras) {
      byServer.putIfAbsent(extra.serverId, () => []).add(extra.id);
    }
    final lists = await Future.wait([
      for (final MapEntry(key: serverId, value: ids) in byServer.entries)
        () async {
          final client = clientFor(serverId);
          final items = <MediaItem>[];
          if (client == null) {
            // An offline server is a failure, not an empty answer.
            onFailure?.call();
            return items;
          }
          for (var start = 0; start < ids.length; start += _idBatch) {
            try {
              items.addAll(await _itemsByIds(client, ids.sublist(start, math.min(start + _idBatch, ids.length))));
            } catch (e) {
              appLogger.d('Channels: availability titles unavailable', error: e);
              onFailure?.call();
            }
          }
          return items;
        }(),
    ]);
    return [for (final list in lists) ...list];
  }

  /// Builds the channel list from [origin] and what [cache] knows.
  Future<List<KChannelSummary>> _compose(
    _Origin origin,
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor,
    KAvailabilityCache? cache,
  ) async {
    final extras = cache == null
        ? const <String, List<KChannelExtra>>{}
        : await _extrasFor(origin, libraries, clientFor, cache);

    // The newest availability titles of each channel, for its artwork. Asked
    // again only when they changed.
    final wanted = [
      for (final MapEntry(key: id, value: list) in extras.entries)
        if (list.isNotEmpty) (id, list.take(_probeSize).toList()),
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < wanted.length) {
        final (id, newest) = wanted[next++];
        final key = [for (final extra in newest) '${extra.serverId}/${extra.id}'].join(',');
        if (_extraSamples[id]?.$1 == key) continue;
        var sampleFailed = false;
        final sample = await _fetchExtras(newest, clientFor, onFailure: () => sampleFailed = true);
        // A failed sample is not remembered, so it is asked again.
        if (!sampleFailed) _extraSamples[id] = (key, sample);
      }
    }

    await Future.wait([for (var i = 0; i < _probeConcurrency; i++) worker()]);

    final summaries = <KChannelSummary>[];
    for (final channel in KChannelCatalog.channels) {
      final results = origin.probes[channel.id] ?? const <(KChannelLeg, LibraryPage<MediaItem>)>[];
      final added = extras[channel.id] ?? const <KChannelExtra>[];
      if (results.isEmpty && added.isEmpty) continue;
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
      final count = (exact ? sample.length : total) + added.length;
      if (count < kChannelMinTitles) continue;
      if (added.isNotEmpty) {
        for (final item in _extraSamples[channel.id]?.$2 ?? const <MediaItem>[]) {
          if (seen.add(item.globalKey)) sample.add(item);
        }
      }
      sample.sort((a, b) => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0));
      summaries.add(
        KChannelSummary(
          channel: channel,
          count: count,
          legs: [
            for (final (leg, page) in results)
              if (page.totalCount > 0 || page.items.isNotEmpty) leg,
          ],
          extras: List.unmodifiable(added),
          art: [
            for (final item in sample.take(_probeSize * 2))
              if (item.thumbPath != null || item.artPath != null)
                KChannelArt(serverId: item.serverId, posterPath: item.thumbPath, backdropPath: item.artPath),
          ],
        ),
      );
    }
    // Largest first; the catalogue's order breaks ties (the sort is stable).
    summaries.sort((a, b) => b.count.compareTo(a.count));
    return summaries;
  }

  Future<void> _publishComposed(
    _Origin origin,
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor, {
    required KAvailabilityCache? cache,
    required String signature,
    required String stamp,
  }) async {
    final summaries = await _compose(origin, libraries, clientFor, cache);
    // Not in the middle of a scroll: the row is rebuilt for a new list.
    if (!await _rested(signature)) return;
    // A partial answer (a server did not respond) never replaces a list
    // that is already known, and is never written to disk.
    if (!origin.complete && _channels.value != null && _channels.value!.isNotEmpty) return;
    _publish(summaries);
    if (!origin.complete) return;
    _stamp = stamp;
    _loadedAt = origin.at;
    unawaited(
      _store
          .write(
            jsonEncode({
              'signature': signature,
              'stamp': stamp,
              'savedAt': origin.at.millisecondsSinceEpoch,
              'channels': [for (final summary in summaries) summary.toJson()],
            }),
          )
          .catchError((Object e) => appLogger.d('Channels: list not saved', error: e)),
    );
  }

  /// Brings [cache] up to date (the libraries' titles, then Discover's
  /// answer for the titles that lack a current one) and republishes the
  /// list whenever that changed who is in a channel.
  Future<void> _syncAvailability(
    List<MediaLibrary> libraries,
    KChannelClientFor clientFor,
    KAvailabilitySourceFactory factory,
    KAvailabilityCache cache, {
    required String signature,
    required String stamp,
  }) async {
    final now = _now().millisecondsSinceEpoch;
    var dirty = false;
    var changed = false;
    // Indexes saved before they were keyed by profile: nobody may read them.
    if (cache.libraries.keys.any((key) => !key.contains('#'))) {
      cache.libraries.removeWhere((key, _) => !key.contains('#'));
      dirty = true;
    }

    for (final library in libraries) {
      final known = cache.libraries[_indexKey(library)];
      final libraryStamp = library.updatedAt ?? 0;
      if (known != null && known.stamp == libraryStamp && now - known.listedAt < indexTtl.inMilliseconds) continue;
      final client = clientFor(library.serverId);
      if (client == null) continue;
      try {
        if (!await _rested(signature)) return;
        final rows = await _indexer(client, library);
        if (signature != _signature) return;
        if (rows == null) continue;
        final titles = <KIndexedTitle>[];
        for (final row in rows) {
          // A library of thousands is not matched in one go.
          if (titles.isNotEmpty && titles.length % _indexSlice == 0) {
            await Future<void>.delayed(Duration.zero);
            if (!await _rested(signature)) return;
          }
          titles.add(
            KIndexedTitle(
              id: row.ratingKey,
              discoverId: discoverIdOfGuid(row.guid),
              addedAt: row.addedAt ?? 0,
              released: row.released ?? '',
              origin: KChannelCatalog.match(row.studio)?.channel.id,
            ),
          );
        }
        final unmatched = titles.where((title) => title.discoverId == null).length;
        if (unmatched > 0) {
          appLogger.d('Channels: $unmatched of ${titles.length} titles of ${library.globalKey} have no plex:// guid');
        }
        if (known == null || !_sameTitles(known.titles, titles)) changed = true;
        cache.libraries[_indexKey(library)] = KLibraryIndex(stamp: libraryStamp, listedAt: now, titles: titles);
        dirty = true;
      } catch (e) {
        appLogger.d('Channels: index unavailable for ${library.globalKey}', error: e);
      }
    }

    // Never asked first (newest titles first), then expired answers, oldest
    // first. An expired answer stays in use until it is replaced.
    final unknown = <String, int>{};
    final expired = <String, int>{};
    for (final library in libraries) {
      for (final title in cache.libraries[_indexKey(library)]?.titles ?? const <KIndexedTitle>[]) {
        final id = title.discoverId;
        if (id == null) continue;
        final entry = cache.titles[id];
        if (entry == null) {
          if ((unknown[id] ?? -1) < title.addedAt) unknown[id] = title.addedAt;
        } else if (now - entry.checkedAt >= availabilityTtl.inMilliseconds) {
          expired[id] = entry.checkedAt;
        }
      }
    }
    final pending = [
      ...(unknown.keys.toList()..sort((a, b) => unknown[b]!.compareTo(unknown[a]!))).take(maxNewLookups),
      ...(expired.keys.toList()..sort((a, b) => expired[a]!.compareTo(expired[b]!))).take(maxRenewLookups),
    ];

    Future<bool> checkpoint() async {
      // Writing the cache out and composing the list are the heavy part.
      if (!await _rested(signature)) return false;
      if (dirty) {
        dirty = false;
        await writeAvailabilityCache(_availabilityStore, cache);
      }
      if (signature != _signature) return false;
      if (!changed) return true;
      changed = false;
      // The list came from disk: its origin half has to be asked again
      // before the two can be merged.
      final origin = _origin ??= await _gatherOrigin(libraries, clientFor);
      if (signature != _signature) return false;
      await _publishComposed(origin, libraries, clientFor, cache: cache, signature: signature, stamp: stamp);
      return signature == _signature;
    }

    final source = pending.isEmpty ? null : await factory();
    if (source == null) {
      await checkpoint();
      return;
    }
    try {
      var failures = 0;
      var stop = false;
      for (var start = 0; start < pending.length && !stop; start += _lookupChunk) {
        final end = math.min(start + _lookupChunk, pending.length);
        var next = start;
        Future<void> worker() async {
          while (next < end && !stop) {
            // The lookups step aside for a scroll and go on when it is over.
            if (_idle.busy) {
              await _idle.whenIdle();
              if (signature != _signature) stop = true;
              continue;
            }
            final id = pending[next++];
            try {
              final channels = await source.channelsFor(id);
              failures = 0;
              final before = cache.titles[id]?.channels;
              if (before == null ? channels.isNotEmpty : !setEquals(before, channels)) changed = true;
              cache.titles[id] = KTitleAvailability(channels: channels, checkedAt: _now().millisecondsSinceEpoch);
              dirty = true;
            } catch (e) {
              // Refused or throttled: asking for more will not help.
              final refused = e is PlexDiscoverException && const {401, 403, 429}.contains(e.statusCode);
              if (refused || ++failures >= _lookupMaxFailures) {
                if (!stop) appLogger.d('Channels: availability lookups stopped', error: e);
                stop = true;
              }
            }
          }
        }

        await Future.wait([for (var i = 0; i < _lookupConcurrency; i++) worker()]);
        if (!await checkpoint()) return;
      }
    } finally {
      source.close();
    }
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

  /// The availability titles of one row, in the row's order.
  static List<KChannelExtra> _extrasOf(KChannelSummary summary, KChannelShelfKind kind) {
    switch (kind) {
      case KChannelShelfKind.recentlyAdded || KChannelShelfKind.continueWatching:
        return summary.extras;
      case KChannelShelfKind.movies || KChannelShelfKind.shows:
        final wanted = kind == KChannelShelfKind.movies ? MediaKind.movie : MediaKind.show;
        return [
          for (final extra in summary.extras)
            if (extra.kind == wanted) extra,
        ]..sort((a, b) => b.released.compareTo(a.released));
    }
  }

  // Same "started" rule as the cards (a few seconds in shows no bar, so such an item
  // would sit in Continue Watching looking unstarted).
  static bool _inProgress(MediaItem item) => item.hasResumeProgress || item.isPartiallyWatched;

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

  /// The first titles of one row of [summary]'s page: its origin selections
  /// and its availability titles, merged. Cached; a selection that fails is
  /// left out (the row shows what the others returned).
  Future<KChannelShelf> shelf(
    KChannelSummary summary,
    KChannelShelfKind kind,
    KChannelClientFor clientFor, {
    bool force = false,
  }) async {
    final key = (summary.channel.id, kind);
    final cached = _shelves[key];
    if (!force && cached != null && _now().difference(cached.$1) < shelfTtl) return cached.$2;
    final epoch = _profileEpoch.value;
    // Kept only when it is whole and still the active profile's.
    void keep(KChannelShelf result) {
      if (!result.failed && epoch == _profileEpoch.value) _shelves[key] = (_now(), result);
    }

    final legs = _legsFor(summary, kind).toList();
    final extras = _extrasOf(summary, kind);
    if (legs.isEmpty && extras.isEmpty) return KChannelShelf.empty;
    if (kind == KChannelShelfKind.continueWatching) {
      final result = await _continueWatching(summary, legs, extras, clientFor);
      keep(result);
      return result;
    }
    // The row's first titles are among the first of each source.
    const reach = shelfSize;
    var failed = false;
    final pagesFuture = Future.wait([
      for (final leg in legs)
        _fetch(leg, clientFor, sort: _sortFor(kind), limit: shelfSize).catchError((Object e) {
          appLogger.d('Channels: ${kind.name} unavailable for ${summary.channel.id}', error: e);
          failed = true;
          return const LibraryPage<MediaItem>(items: [], totalCount: 0);
        }),
    ]);
    final extraItems = await _fetchExtras(extras.take(reach).toList(), clientFor, onFailure: () => failed = true);
    final pages = await pagesFuture;
    final seen = <String>{};
    var merged = <MediaItem>[
      for (final page in pages)
        for (final item in page.items)
          if (seen.add(item.globalKey)) item,
      for (final item in extraItems)
        if (seen.add(item.globalKey)) item,
    ];
    final more =
        pages.any((page) => page.totalCount > page.items.length) ||
        extras.length > extraItems.length ||
        merged.length > shelfSize;
    // Titles asked by id come back in the server's order, not the row's.
    if (legs.length > 1 || extraItems.isNotEmpty) merged.sort(_orderFor(kind));
    if (merged.length > shelfSize) merged = merged.sublist(0, shelfSize);
    final result = KChannelShelf(items: List.unmodifiable(merged), more: more, failed: failed);
    keep(result);
    return result;
  }

  /// The "in progress" row: the titles of [legs] and [extras] that were
  /// started and not finished.
  ///
  /// A fixed first page per selection is not enough: sorted by last viewed,
  /// finished titles crowd the started ones out of it. Each selection is read
  /// newest-watched first, a page at a time, until [shelfSize] started titles
  /// are found, the selection has no more watched titles (the sort puts the
  /// never-watched last) or [_progressMaxPages] pages were read. The
  /// availability titles are checked by id in batches, up to
  /// [_progressExtrasScan] of them.
  Future<KChannelShelf> _continueWatching(
    KChannelSummary summary,
    List<KChannelLeg> legs,
    List<KChannelExtra> extras,
    KChannelClientFor clientFor,
  ) async {
    const pageSize = shelfSize * 4;
    var failed = false;
    Future<List<MediaItem>> fromLeg(KChannelLeg leg) async {
      final found = <MediaItem>[];
      try {
        for (var page = 0; page < _progressMaxPages; page++) {
          final result = await _fetch(
            leg,
            clientFor,
            sort: _sortFor(KChannelShelfKind.continueWatching),
            limit: pageSize,
            offset: page * pageSize,
          );
          found.addAll(result.items.where(_inProgress));
          if (found.length >= shelfSize ||
              result.items.length < pageSize ||
              (page + 1) * pageSize >= result.totalCount ||
              result.items.any((item) => item.lastViewedAt == null)) {
            break;
          }
        }
      } catch (e) {
        appLogger.d('Channels: continue watching unavailable for ${summary.channel.id}', error: e);
        failed = true;
      }
      return found;
    }

    Future<List<MediaItem>> fromExtras() async {
      final found = <MediaItem>[];
      final scan = extras.take(_progressExtrasScan).toList();
      for (var start = 0; start < scan.length && found.length < shelfSize; start += _idBatch) {
        final batch = await _fetchExtras(
          scan.sublist(start, math.min(start + _idBatch, scan.length)),
          clientFor,
          onFailure: () => failed = true,
        );
        found.addAll(batch.where(_inProgress));
      }
      return found;
    }

    final lists = await Future.wait([for (final leg in legs) fromLeg(leg), if (extras.isNotEmpty) fromExtras()]);
    final seen = <String>{};
    final merged = [
      for (final list in lists)
        for (final item in list)
          if (seen.add(item.globalKey)) item,
    ]..sort(_orderFor(KChannelShelfKind.continueWatching));
    return KChannelShelf(items: List.unmodifiable(merged.take(shelfSize)), more: false, failed: failed);
  }

  /// The titles of one row, for its "see all" grid: the selections and the
  /// availability titles merged in the row's order, fetched a page at a time
  /// as [KChannelPager.page] is asked for them (the grid asks as the user
  /// scrolls), so nothing is downloaded that was not scrolled to.
  KChannelPager pager(KChannelSummary summary, KChannelShelfKind kind, KChannelClientFor clientFor) {
    final sources = <_PagerSource>[
      for (final leg in _legsFor(summary, kind))
        _LegSource((offset, size) => _fetch(leg, clientFor, sort: _sortFor(kind), limit: size, offset: offset)),
      if (_extrasOf(summary, kind).isNotEmpty)
        _ExtrasSource(_extrasOf(summary, kind), clientFor, _fetchExtras, _orderFor(kind)),
    ];
    return KChannelPager._(sources, _orderFor(kind));
  }
}

/// One ordered source of a [KChannelPager]: a selection on a server, or the
/// availability titles.
abstract class _PagerSource {
  final List<MediaItem> buffer = [];
  bool exhausted = false;

  /// Titles taken out of [buffer] so far.
  int taken = 0;

  /// Titles the source holds that were not taken yet, as far as it knows.
  int get remaining;

  /// Appends the next chunk to [buffer] (and sets [exhausted] at the end).
  Future<void> fill();
}

class _LegSource extends _PagerSource {
  _LegSource(this._fetch);
  static const int chunk = 100;
  final Future<LibraryPage<MediaItem>> Function(int offset, int size) _fetch;
  int _offset = 0;
  int _total = 0;

  @override
  int get remaining => math.max(0, _total - taken);

  @override
  Future<void> fill() async {
    final page = await _fetch(_offset, chunk);
    _total = page.totalCount;
    _offset += page.items.length;
    buffer.addAll(page.items);
    if (page.items.isEmpty || _offset >= _total) exhausted = true;
  }
}

class _ExtrasSource extends _PagerSource {
  _ExtrasSource(this._extras, this._clientFor, this._fetchItems, this._order);
  static const int chunk = KChannelsRepository._idBatch;
  final List<KChannelExtra> _extras;
  final KChannelClientFor _clientFor;
  final Future<List<MediaItem>> Function(List<KChannelExtra>, KChannelClientFor, {void Function()? onFailure})
  _fetchItems;
  final Comparator<MediaItem> _order;
  int _next = 0;

  @override
  int get remaining => math.max(0, _extras.length - taken);

  @override
  Future<void> fill() async {
    final ids = _extras.sublist(_next, math.min(_next + chunk, _extras.length));
    var failed = false;
    final items = await _fetchItems(ids, _clientFor, onFailure: () => failed = true);
    // A failed chunk fails the page (the grid retries it) and is not skipped.
    if (failed) throw StateError('Channel availability titles unavailable');
    _next += ids.length;
    if (_next >= _extras.length) exhausted = true;
    // Asked by id, they come back in the server's order, not the row's.
    buffer.addAll(List.of(items)..sort(_order));
  }
}

/// A row's titles in order, merged from several sources and fetched only as
/// far as the caller reads. Reads are serialised; each source is asked for a
/// chunk when its buffer runs dry.
class KChannelPager {
  KChannelPager._(this._sources, this._order);

  final List<_PagerSource> _sources;
  final Comparator<MediaItem> _order;
  final List<MediaItem> _out = [];
  final Set<String> _seen = {};
  Future<void> _tail = Future.value();

  /// Titles [start] .. [start] + [size] of the row. [LibraryPage.totalCount]
  /// is the exact count once every source has been read to its end, and an
  /// upper bound (a title in two selections is counted twice) before that.
  Future<LibraryPage<MediaItem>> page(int start, int size) {
    final result = _tail.then((_) => _read(start, size));
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<LibraryPage<MediaItem>> _read(int start, int size) async {
    final want = start + size;
    while (_out.length < want) {
      final empty = [
        for (final source in _sources)
          if (source.buffer.isEmpty && !source.exhausted) source,
      ];
      // A failing source fails the page: the grid retries it.
      await Future.wait([for (final source in empty) source.fill()]);
      final live = [
        for (final source in _sources)
          if (source.buffer.isNotEmpty) source,
      ];
      if (live.isEmpty) break;
      // Take heads while every source that has more still has a title here.
      while (_out.length < want && _sources.every((source) => source.buffer.isNotEmpty || source.exhausted)) {
        _PagerSource? best;
        for (final source in _sources) {
          if (source.buffer.isEmpty) continue;
          if (best == null || _order(source.buffer.first, best.buffer.first) < 0) best = source;
        }
        if (best == null) break;
        final item = best.buffer.removeAt(0);
        best.taken++;
        if (_seen.add(item.globalKey)) _out.add(item);
      }
    }
    final done = _sources.every((source) => source.buffer.isEmpty && source.exhausted);
    final pending = _sources.fold<int>(
      0,
      (sum, source) => sum + (source.exhausted && source.buffer.isEmpty ? 0 : source.remaining),
    );
    final total = done ? _out.length : math.max(_out.length + (pending > 0 ? 1 : 0), _out.length + pending);
    return LibraryPage<MediaItem>(
      items: start >= _out.length ? const [] : _out.sublist(start, math.min(want, _out.length)),
      totalCount: total,
      offset: start,
    );
  }
}
