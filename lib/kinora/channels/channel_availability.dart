/// Where the user's titles can be watched today ("Disponible en Netflix"),
/// the second way a title joins a channel besides its origin.
///
/// Plex only: Plex's Discover provider answers, per title and for the
/// account's region, the streaming services that carry it. Jellyfin and Emby
/// have no such source and keep origin-only channels.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../media/library_query.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../services/plex_client.dart';
import '../../services/plex_discover_client.dart';
import '../../utils/app_logger.dart';
import '../idle_gate.dart';
import 'channel_catalog.dart';

/// Maps the streaming services Discover names to [KChannelCatalog] channels.
abstract final class KChannelPlatforms {
  /// Service names (and slugs: both normalise alike, "apple-tv-plus" =
  /// "Apple TV+") per channel. Sony Pictures and A24 are origin-only.
  static const Map<String, List<String>> _names = {
    'netflix': ['Netflix'],
    'primevideo': ['Amazon Prime Video', 'Prime Video', 'Amazon Prime'],
    'disneyplus': ['Disney+', 'Star+'],
    'max': ['Max', 'HBO Max', 'HBO'],
    'appletv': ['Apple TV+', 'Apple TV'],
    'paramountplus': ['Paramount+'],
    'universal': ['Peacock', 'Universal+'],
    'lionsgate': ['Lionsgate+', 'Lionsgate Play', 'Starz', 'Starzplay'],
    'vix': ['ViX'],
    'crunchyroll': ['Crunchyroll'],
    'mubi': ['MUBI'],
  };

  /// Tiers and resale channels of a service ("Netflix Standard with Ads",
  /// "MUBI Amazon Channel", "Peacock Premium Plus"): still that service.
  static const String _variants =
      'amazonchannels?|appletvchannels?|primevideochannels?|rokupremiumchannels?|'
      'basicwithads|standardwithads|withads|freewithads|premiumplus|premium|essential|basic|standard|'
      'withshowtime|kids|gratis|free';

  static final Map<String, String> _exact = {
    for (final MapEntry(key: id, value: names) in _names.entries)
      for (final name in names) KChannelCatalog.normalize(name): id,
  };

  /// Longest service name first, so "Paramount+ Apple TV Channel" is
  /// Paramount+ and not Apple TV.
  static final List<(RegExp, String)> _withVariant = [
    for (final name in _exact.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
      (RegExp('^$name(?:$_variants)+\$'), _exact[name]!),
  ];

  /// The channel id of a service's name or slug, if it is one of ours.
  static String? channelFor(String? name) {
    if (name == null || name.isEmpty) return null;
    final key = KChannelCatalog.normalize(name);
    if (key.isEmpty) return null;
    final exact = _exact[key];
    if (exact != null) return exact;
    for (final (pattern, id) in _withVariant) {
      if (pattern.hasMatch(key)) return id;
    }
    return null;
  }

  /// Offers that cost per title: not "available on" the service.
  static const Set<String> _paidOffers = {'rent', 'rental', 'buy', 'purchase', 'tvod', 'est'};

  /// Offers that come with the service (or free, with or without ads).
  static const Set<String> _includedOffers = {'subscription', 'flatrate', 'free', 'ads', 'avod', 'svod', 'fast'};

  static final Set<String> _loggedOffers = {};

  /// The channels a title is available on, from Discover's `Availability`
  /// rows. Rent and buy offers do not count.
  static Set<String> channelsOf(Iterable<Map<String, dynamic>> rows) {
    final channels = <String>{};
    for (final row in rows) {
      final offer = row['offerType']?.toString().toLowerCase().trim() ?? '';
      if (_paidOffers.contains(offer)) continue;
      if (!_includedOffers.contains(offer)) {
        // No offer type: a price means it is sold, not included.
        if (offer.isEmpty && (row['price'] != null || row['priceDescription'] != null)) continue;
        if (_loggedOffers.add(offer)) appLogger.d('Channels: unknown availability offer type "$offer"');
      }
      final id = channelFor(row['title']?.toString()) ?? channelFor(row['platform']?.toString());
      if (id != null) channels.add(id);
    }
    return channels;
  }
}

/// Answers the channels a title is available on.
abstract interface class KAvailabilitySource {
  /// Channel ids for Discover title [discoverId]; empty when it is on none
  /// of them (or Discover does not know it). Throws when it cannot tell.
  Future<Set<String>> channelsFor(String discoverId);
  void close();
}

/// Null when the user has no plex.tv session: channels stay origin-only.
typedef KAvailabilitySourceFactory = Future<KAvailabilitySource?> Function();

/// [KAvailabilitySource] over `discover.provider.plex.tv`.
class PlexAvailabilitySource implements KAvailabilitySource {
  PlexAvailabilitySource(this._client);
  final PlexDiscoverClient _client;

  @override
  Future<Set<String>> channelsFor(String discoverId) async =>
      KChannelPlatforms.channelsOf(await _client.getAvailabilities(discoverId) ?? const []);

  @override
  void close() => _client.dispose();
}

final RegExp _plexGuid = RegExp(r'^plex://(?:movie|show)/([0-9a-fA-F]{8,})$');

/// The Discover id of a library title, from its `plex://movie/{id}` guid.
/// Titles matched by a legacy agent have none.
String? discoverIdOfGuid(String? guid) => guid == null ? null : _plexGuid.firstMatch(guid)?.group(1);

/// A library title as the availability index knows it.
@immutable
class KIndexedTitle {
  const KIndexedTitle({
    required this.id,
    required this.discoverId,
    required this.addedAt,
    required this.released,
    required this.origin,
  });

  /// Server rating key.
  final String id;
  final String? discoverId;
  final int addedAt;

  /// Release date or year, comparable as text.
  final String released;

  /// Channel its studio belongs to, if any.
  final String? origin;

  List<Object?> toJson() => [id, discoverId, addedAt, released, origin];

  static KIndexedTitle? fromJson(Object? raw) {
    if (raw is! List || raw.length < 5 || raw[0] is! String) return null;
    return KIndexedTitle(
      id: raw[0] as String,
      discoverId: raw[1] as String?,
      addedAt: raw[2] is int ? raw[2] as int : 0,
      released: raw[3] is String ? raw[3] as String : '',
      origin: raw[4] as String?,
    );
  }
}

/// The titles of one library, as last listed.
@immutable
class KLibraryIndex {
  const KLibraryIndex({required this.stamp, required this.listedAt, required this.titles});

  /// The library's server-side update stamp when it was listed.
  final int stamp;
  final int listedAt;
  final List<KIndexedTitle> titles;
}

/// What Discover last said about one title.
@immutable
class KTitleAvailability {
  const KTitleAvailability({required this.channels, required this.checkedAt});
  final Set<String> channels;
  final int checkedAt;
}

/// Everything the availability pass knows, in memory and (JSON) on disk:
/// each library's titles and, per Discover id, the channels a title is
/// available on with the time it was asked. Entries are updated one by one.
class KAvailabilityCache {
  final Map<String, KLibraryIndex> libraries = {};
  final Map<String, KTitleAvailability> titles = {};

  Map<String, Object?> toJson() => {
    'v': 1,
    'libraries': {
      for (final MapEntry(key: key, value: index) in libraries.entries)
        key: {
          'stamp': index.stamp,
          'listedAt': index.listedAt,
          'titles': [for (final title in index.titles) title.toJson()],
        },
    },
    'titles': {
      for (final MapEntry(key: id, value: entry) in titles.entries) id: [entry.checkedAt, ...entry.channels],
    },
  };

  static KAvailabilityCache fromJson(Object? raw) {
    final cache = KAvailabilityCache();
    if (raw is! Map || raw['v'] != 1) return cache;
    final libraries = raw['libraries'];
    if (libraries is Map) {
      for (final MapEntry(key: key, value: value) in libraries.entries) {
        if (key is! String || value is! Map) continue;
        cache.libraries[key] = KLibraryIndex(
          stamp: value['stamp'] is int ? value['stamp'] as int : 0,
          listedAt: value['listedAt'] is int ? value['listedAt'] as int : 0,
          titles: [for (final entry in (value['titles'] as List?) ?? const <Object?>[]) ?KIndexedTitle.fromJson(entry)],
        );
      }
    }
    final titles = raw['titles'];
    if (titles is Map) {
      for (final MapEntry(key: id, value: value) in titles.entries) {
        if (id is! String || value is! List || value.isEmpty || value.first is! int) continue;
        cache.titles[id] = KTitleAvailability(
          checkedAt: value.first as int,
          channels: {
            for (final channel in value.skip(1))
              if (channel is String && KChannelCatalog.byId(channel) != null) channel,
          },
        );
      }
    }
    return cache;
  }

  /// Forgets what is no longer in any library, so the file does not grow.
  void prune() {
    final live = {
      for (final index in libraries.values)
        for (final title in index.titles) ?title.discoverId,
    };
    titles.removeWhere((id, _) => !live.contains(id));
  }
}

Object? _decodeJson(String raw) => jsonDecode(raw);
String _encodeJson(Object? value) => jsonEncode(value);

/// Reads the cache; the JSON is decoded off the UI isolate.
Future<KAvailabilityCache> readAvailabilityCache(KAvailabilityStore store) async {
  try {
    final raw = await store.read();
    if (raw == null || raw.isEmpty) return KAvailabilityCache();
    return KAvailabilityCache.fromJson(await compute(_decodeJson, raw));
  } catch (e) {
    appLogger.d('Channels: availability cache unreadable', error: e);
    return KAvailabilityCache();
  }
}

/// Writes the cache; the JSON is encoded off the UI isolate.
Future<void> writeAvailabilityCache(KAvailabilityStore store, KAvailabilityCache cache) async {
  try {
    cache.prune();
    await store.write(await compute(_encodeJson, cache.toJson()));
  } catch (e) {
    appLogger.d('Channels: availability cache not saved', error: e);
  }
}

/// Where the availability cache lives between launches.
abstract interface class KAvailabilityStore {
  Future<String?> read();
  Future<void> write(String value);
}

/// A file under the app's support directory: a few hundred kilobytes for a
/// large library, too much for the preferences.
class KAvailabilityFileStore implements KAvailabilityStore {
  const KAvailabilityFileStore();

  Future<File> _file() async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'kinora_channel_availability_v1.json'));

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String value) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(value, flush: true);
    await temp.rename(file.path);
  }
}

/// Lists a library's titles for the index, or (with [filters]) the ones a
/// selection picks. Null when the server has no such listing.
typedef KLibraryIndexer =
    Future<List<PlexLibraryIndexRow>?> Function(
      MediaServerClient client,
      MediaLibrary library, {
      List<LibraryFilter> filters,
    });

/// Fetches titles by id, in one request.
typedef KItemsByIds = Future<List<MediaItem>> Function(MediaServerClient client, List<String> ids);

const int _indexPageSize = 500;

/// Safety bound on a listing: 100 pages (50,000 titles, a few MB as index
/// entries). Pages come newest first, so a library past it loses only its
/// oldest titles' availability, and says so in the log.
const int _indexMaxPages = 100;

/// Plex: `/library/sections/{id}/all` in pages of 500 light rows.
Future<List<PlexLibraryIndexRow>?> listLibraryIndex(
  MediaServerClient client,
  MediaLibrary library, {
  List<LibraryFilter> filters = const [],
}) async {
  if (client is! PlexClient) return null;
  if (library.kind != MediaKind.movie && library.kind != MediaKind.show) return null;
  final rows = <PlexLibraryIndexRow>[];
  for (var page = 0; page < _indexMaxPages; page++) {
    // A page is up to 500 rows to take in: not during a scroll.
    if (KIdleGate.instance.busy) await KIdleGate.instance.whenIdle();
    final result = await client.fetchLibraryIndexPage(
      library.id,
      kind: library.kind,
      filters: filters,
      start: rows.length,
      size: _indexPageSize,
    );
    rows.addAll(result.rows);
    if (result.rows.isEmpty || rows.length >= result.totalSize) return rows;
  }
  appLogger.w('Channels: ${library.globalKey} has more than ${rows.length} titles; the oldest are not indexed');
  return rows;
}

/// Plex: `/library/metadata/{id1},{id2},…`.
Future<List<MediaItem>> fetchItemsByIds(MediaServerClient client, List<String> ids) async =>
    client is PlexClient ? client.fetchItemsByIds(ids) : const [];
