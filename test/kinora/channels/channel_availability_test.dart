import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/kinora/channels/channel_availability.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/idle_gate.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/plex_client.dart';
import 'package:plezy/services/plex_discover_client.dart';

import '../../test_helpers/backend_client_fixtures.dart';
import 'channel_fakes.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// What Discover answers for a film that streams on MUBI and Apple TV+ in
/// Mexico and is sold on two stores.
const Map<String, Object?> _availabilities = {
  'MediaContainer': {
    'offset': 0,
    'totalSize': 5,
    'identifier': 'tv.plex.provider.discover',
    'size': 5,
    'Availability': [
      {
        'title': 'MUBI',
        'platform': 'mubi',
        'offerType': 'subscription',
        'country': 'MX',
        'quality': 'HD',
        'platformColorThumb': 'https://provider-static.plex.tv/platforms/mubi.png',
        'platformUrl': 'https://mubi.com/films/tenzing',
        'url': 'https://mubi.com/films/tenzing',
      },
      {
        'title': 'MUBI Amazon Channel',
        'platform': 'mubi-amazon-channel',
        'offerType': 'subscription',
        'country': 'MX',
        'quality': 'HD',
      },
      {
        'title': 'Apple TV+',
        'platform': 'apple-tv-plus',
        'offerType': 'subscription',
        'country': 'MX',
        'quality': '4K',
      },
      {
        'title': 'Apple TV',
        'platform': 'apple-tv',
        'offerType': 'rent',
        'country': 'MX',
        'price': 59.0,
        'priceDescription': r'MX$59.00',
      },
      {
        'title': 'Amazon Video',
        'platform': 'amazon-video',
        'offerType': 'buy',
        'country': 'MX',
        'price': 149.0,
        'priceDescription': r'MX$149.00',
      },
    ],
  },
};

String _discoverId(String itemId) => (0xabc00000 + int.parse(itemId.split('-').last)).toRadixString(16);
String _itemId(String discoverId) => 'item-${int.parse(discoverId, radix: 16) - 0xabc00000}';

/// Discover, as a table of item id to channels. Counts what it is asked.
/// Reads a pager to its end, [pageSize] titles at a time.
Future<List<MediaItem>> _readAll(KChannelPager pager, {int pageSize = 100}) async {
  final all = <MediaItem>[];
  while (true) {
    final page = await pager.page(all.length, pageSize);
    if (page.items.isEmpty) return all;
    all.addAll(page.items);
  }
}

class _FakeSource implements KAvailabilitySource {
  final Map<String, Set<String>> available = {};
  final List<String> asked = [];
  Object? error;
  int inFlight = 0;
  int maxInFlight = 0;
  int closed = 0;

  /// Called as each lookup starts, after it is in [asked].
  void Function()? onAsk;

  @override
  Future<Set<String>> channelsFor(String discoverId) async {
    asked.add(_itemId(discoverId));
    onAsk?.call();
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(Duration.zero);
    inFlight--;
    if (error != null) throw error!;
    return available[_itemId(discoverId)] ?? const {};
  }

  @override
  void close() => closed++;
}

class _MemoryAvailabilityStore implements KAvailabilityStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String next) async {
    writes++;
    value = next;
  }
}

void main() {
  group('streaming services to channels', () {
    test('names and slugs of the services map to their channel', () {
      const expected = {
        'Netflix': 'netflix',
        'netflix': 'netflix',
        'Netflix Standard with Ads': 'netflix',
        'Netflix basic with Ads': 'netflix',
        'Netflix Kids': 'netflix',
        'Amazon Prime Video': 'primevideo',
        'amazon-prime-video': 'primevideo',
        'Prime Video': 'primevideo',
        'Amazon Prime Video with Ads': 'primevideo',
        'Disney+': 'disneyplus',
        'Disney Plus': 'disneyplus',
        'disney-plus': 'disneyplus',
        'Max': 'max',
        'HBO Max': 'max',
        'hbo-max': 'max',
        'Max Amazon Channel': 'max',
        'HBO Max Amazon Channel': 'max',
        'Apple TV+': 'appletv',
        'Apple TV': 'appletv',
        'apple-tv-plus': 'appletv',
        'Apple TV Plus Amazon Channel': 'appletv',
        'Paramount+': 'paramountplus',
        'Paramount Plus': 'paramountplus',
        'Paramount+ Amazon Channel': 'paramountplus',
        'Paramount Plus Apple TV Channel': 'paramountplus',
        'Paramount+ with Showtime': 'paramountplus',
        'Peacock': 'universal',
        'Peacock Premium': 'universal',
        'Peacock Premium Plus': 'universal',
        'Universal+': 'universal',
        'Universal+ Amazon Channel': 'universal',
        'Lionsgate+': 'lionsgate',
        'Lionsgate+ Amazon Channels': 'lionsgate',
        'Starz': 'lionsgate',
        'Starz Apple TV Channel': 'lionsgate',
        'ViX': 'vix',
        'ViX Premium': 'vix',
        'vix-premium': 'vix',
        'ViX Premium Amazon Channel': 'vix',
        'Crunchyroll': 'crunchyroll',
        'Crunchyroll Amazon Channel': 'crunchyroll',
        'MUBI': 'mubi',
        'mubi': 'mubi',
        'MUBI Amazon Channel': 'mubi',
      };
      for (final MapEntry(key: name, value: channel) in expected.entries) {
        expect(KChannelPlatforms.channelFor(name), channel, reason: name);
      }
    });

    test('other services, and names that merely start alike, are nobody\'s', () {
      for (final name in [
        'Amazon Video',
        'Google Play Movies',
        'Claro video',
        'Maxdome',
        'Netflixable',
        'Sony Pictures',
        'A24',
        'Plex',
        '',
        null,
      ]) {
        expect(KChannelPlatforms.channelFor(name), isNull, reason: '$name');
      }
    });

    test('rent and buy offers do not make a title available on a service', () {
      final rows = ((_availabilities['MediaContainer']! as Map)['Availability']! as List).cast<Map<String, dynamic>>();
      // Apple TV appears twice: the subscription counts, the rental does not.
      expect(KChannelPlatforms.channelsOf(rows), {'mubi', 'appletv'});
      expect(
        KChannelPlatforms.channelsOf([
          {'title': 'Apple TV', 'platform': 'apple-tv', 'offerType': 'rent'},
          {'title': 'Netflix', 'offerType': 'BUY'},
          {'title': 'Max', 'price': 99.0},
        ]),
        isEmpty,
      );
    });

    test('free, ad-supported and untyped offers count; the slug is used when the title is unknown', () {
      expect(
        KChannelPlatforms.channelsOf([
          {'title': 'ViX', 'offerType': 'free'},
          {'title': 'Algo nuevo', 'platform': 'crunchyroll', 'offerType': 'ads'},
          {'title': 'Netflix'},
          {'title': 'Disney+', 'offerType': 'something-new'},
          {'title': 12, 'platform': null},
        ]),
        {'vix', 'crunchyroll', 'netflix', 'disneyplus'},
      );
    });
  });

  group('Discover availabilities', () {
    const session = PlexDiscoverSession(accessToken: 'profile-token', clientIdentifier: 'client-id');

    test('asks /library/metadata/{id}/availabilities with the profile token', () async {
      late http.Request seen;
      final client = PlexDiscoverClient(
        session,
        httpClient: MockClient((request) async {
          seen = request;
          return _json(_availabilities);
        }),
      );
      final source = PlexAvailabilitySource(client);
      expect(await source.channelsFor('5d776b9ad23e3f0020c0e3f0'), {'mubi', 'appletv'});
      expect(seen.url.host, 'discover.provider.plex.tv');
      expect(seen.url.path, '/library/metadata/5d776b9ad23e3f0020c0e3f0/availabilities');
      expect(seen.headers['X-Plex-Token'], 'profile-token');
      expect(seen.headers['X-Plex-Client-Identifier'], 'client-id');
    });

    test('a title on no service, one Discover does not know, and odd shapes are all "nowhere"', () async {
      Future<Set<String>> answer(http.Response response) => PlexAvailabilitySource(
        PlexDiscoverClient(session, httpClient: MockClient((_) async => response)),
      ).channelsFor('5d776b9ad23e3f0020c0e3f0');

      expect(
        await answer(
          _json({
            'MediaContainer': {'size': 0, 'Availability': <Object>[]},
          }),
        ),
        isEmpty,
      );
      expect(await answer(_json({'MediaContainer': <String, Object>{}})), isEmpty);
      expect(await answer(_json({'Error': 'not found'}, 404)), isEmpty);
      expect(await answer(_json(<String, Object>{})), isEmpty);
      expect(
        await answer(
          _json({
            'MediaContainer': {'size': 1, 'Availability': 'soon'},
          }),
        ),
        isEmpty,
      );
      // A single row not wrapped in a list, and rows nested under the title.
      expect(
        await answer(
          _json({
            'MediaContainer': {
              'Availability': {'title': 'Netflix', 'offerType': 'subscription'},
            },
          }),
        ),
        {'netflix'},
      );
      expect(
        await answer(
          _json({
            'MediaContainer': {
              'Metadata': [
                {
                  'Availability': [
                    {'platform': 'mubi', 'offerType': 'subscription'},
                  ],
                },
              ],
            },
          }),
        ),
        {'mubi'},
      );
    });

    test('a refusal is an error, not "nowhere"', () async {
      final source = PlexAvailabilitySource(
        PlexDiscoverClient(session, httpClient: MockClient((_) async => _json({'Error': 'unauthorized'}, 401))),
      );
      await expectLater(
        source.channelsFor('5d776b9ad23e3f0020c0e3f0'),
        throwsA(isA<PlexDiscoverException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
    });
  });

  test('only plex:// movie and show guids carry a Discover id', () {
    expect(discoverIdOfGuid('plex://movie/5d776b9ad23e3f0020c0e3f0'), '5d776b9ad23e3f0020c0e3f0');
    expect(discoverIdOfGuid('plex://show/5d9c086c46115600200aa2fe'), '5d9c086c46115600200aa2fe');
    expect(discoverIdOfGuid('plex://episode/5d9c086c46115600200aa2fe'), isNull);
    expect(discoverIdOfGuid('com.plexapp.agents.imdb://tt1375666?lang=en'), isNull);
    expect(discoverIdOfGuid('local://1234'), isNull);
    expect(discoverIdOfGuid(null), isNull);
  });

  group('the Plex server side', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('a library is indexed in light pages, newest first', () async {
      final requests = <Uri>[];
      final client = testPlexClient(
        handler: (request) async {
          requests.add(request.url);
          final start = int.parse(request.url.queryParameters['X-Plex-Container-Start']!);
          return _json({
            'MediaContainer': {
              'totalSize': 3,
              'Metadata': start == 0
                  ? [
                      {
                        'ratingKey': '101',
                        'guid': 'plex://movie/5d776b9ad23e3f0020c0e3f0',
                        'type': 'movie',
                        'title': 'Tenzing',
                        'studio': 'Imagine Documentaries',
                        'addedAt': 1765000000,
                        'year': 2025,
                        'originallyAvailableAt': '2025-11-21',
                      },
                      {
                        'ratingKey': 102,
                        'guid': 'com.plexapp.agents.imdb://tt0111161?lang=en',
                        'addedAt': '1764000000',
                      },
                    ]
                  : [
                      {'ratingKey': '103', 'guid': 'plex://movie/5d7768244de0ee001fcc7fed', 'year': 1994},
                      {'title': 'no key'},
                    ],
            },
          });
        },
      );
      addTearDown(client.close);
      final rows = await listLibraryIndex(client, fakeLibrary('1', MediaKind.movie));
      expect(rows!.map((row) => row.ratingKey), ['101', '102', '103']);
      expect(rows.first.studio, 'Imagine Documentaries');
      expect(rows.first.released, '2025-11-21');
      expect(rows.first.addedAt, 1765000000);
      expect(rows[1].addedAt, 1764000000);
      expect(rows.last.released, '1994');
      expect(requests, hasLength(2));
      final query = requests.first.queryParameters;
      expect(requests.first.path, '/library/sections/1/all');
      expect(query, containsPair('type', '1'));
      expect(query, containsPair('sort', 'addedAt:desc'));
      expect(query, containsPair('X-Plex-Container-Size', '500'));
      expect(query['excludeElements'], contains('Media'));
      expect(query['excludeFields'], contains('summary'));
      expect(requests.last.queryParameters, containsPair('X-Plex-Container-Start', '2'));
    });

    test('a library past 10,000 titles is indexed whole, one page of 500 at a time', () async {
      const total = 12345;
      final starts = <int>[];
      final client = testPlexClient(
        handler: (request) async {
          final start = int.parse(request.url.queryParameters['X-Plex-Container-Start']!);
          final size = int.parse(request.url.queryParameters['X-Plex-Container-Size']!);
          starts.add(start);
          return _json({
            'MediaContainer': {
              'totalSize': total,
              'Metadata': [
                for (var i = start; i < start + size && i < total; i++) {'ratingKey': '$i'},
              ],
            },
          });
        },
      );
      addTearDown(client.close);
      final rows = await listLibraryIndex(client, fakeLibrary('1', MediaKind.movie));
      expect(rows, hasLength(total));
      expect(starts, hasLength(25));
    });

    test('titles are fetched by id in one request; ids that are gone are not an error', () async {
      final requests = <Uri>[];
      var status = 200;
      final client = testPlexClient(
        handler: (request) async {
          requests.add(request.url);
          return _json({
            'MediaContainer': {
              'size': 2,
              'Metadata': [
                {'ratingKey': '101', 'type': 'movie', 'title': 'Tenzing', 'addedAt': 5, 'librarySectionID': 1},
                {'ratingKey': '103', 'type': 'movie', 'title': 'Aftersun', 'addedAt': 4, 'librarySectionID': 1},
              ],
            },
          }, status);
        },
      );
      addTearDown(client.close);
      final items = await fetchItemsByIds(client, ['101', '102', '103']);
      expect(items.map((item) => item.title), ['Tenzing', 'Aftersun']);
      expect(requests.single.path, '/library/metadata/101,102,103');
      status = 404;
      expect(await fetchItemsByIds(client, ['999']), isEmpty);
      expect(await fetchItemsByIds(client, const []), isEmpty);
      expect(requests, hasLength(2));
    });

    test('other backends have no index', () async {
      final jellyfin = testJellyfinClient(handler: (_) async => fail('nothing is asked'));
      addTearDown(jellyfin.close);
      expect(await listLibraryIndex(jellyfin, fakeLibrary('1', MediaKind.movie)), isNull);
      expect(await fetchItemsByIds(jellyfin, ['1']), isEmpty);
    });
  });

  test('the cache survives a round trip, drops what it cannot read and prunes what left the library', () {
    final cache = KAvailabilityCache()
      ..libraries['srv:1'] = const KLibraryIndex(
        stamp: 7,
        listedAt: 1000,
        titles: [
          KIndexedTitle(id: '101', discoverId: 'aaaaaaaa', addedAt: 5, released: '2025-11-21', origin: null),
          KIndexedTitle(id: '102', discoverId: null, addedAt: 4, released: '', origin: 'a24'),
        ],
      )
      ..titles['aaaaaaaa'] = const KTitleAvailability(channels: {'mubi', 'appletv'}, checkedAt: 2000)
      ..titles['bbbbbbbb'] = const KTitleAvailability(channels: {'netflix'}, checkedAt: 2000);
    cache.prune();
    expect(cache.titles.keys, ['aaaaaaaa']);

    final raw = jsonDecode(jsonEncode(cache.toJson())) as Map<String, dynamic>;
    (raw['titles'] as Map)['cccccccc'] = [3000, 'netflix', 'a-channel-that-was-removed'];
    (raw['titles'] as Map)['dddddddd'] = 'garbage';
    final restored = KAvailabilityCache.fromJson(raw);
    final index = restored.libraries['srv:1']!;
    expect(index.stamp, 7);
    expect(index.listedAt, 1000);
    expect(index.titles.map((t) => (t.id, t.discoverId, t.addedAt, t.released, t.origin)), [
      ('101', 'aaaaaaaa', 5, '2025-11-21', null),
      ('102', null, 4, '', 'a24'),
    ]);
    expect(restored.titles['aaaaaaaa']!.channels, {'mubi', 'appletv'});
    expect(restored.titles['aaaaaaaa']!.checkedAt, 2000);
    expect(restored.titles['cccccccc']!.channels, {'netflix'});
    expect(restored.titles.containsKey('dddddddd'), isFalse);

    expect(KAvailabilityCache.fromJson('nonsense').titles, isEmpty);
    expect(KAvailabilityCache.fromJson({'v': 99, 'titles': <String, Object>{}}).libraries, isEmpty);
  });

  group('channels by origin or availability', () {
    late FakeChannelServer server;
    late FakeStudioLister lister;
    late MemoryChannelsStore store;
    late _MemoryAvailabilityStore availabilityStore;
    late _FakeSource source;
    late DateTime now;
    late int indexCalls;
    late List<List<String>> idRequests;
    late KIdleGate gate;
    var movies = fakeLibrary('1', MediaKind.movie);
    var shows = fakeLibrary('2', MediaKind.show);

    MediaServerClient? clientFor(String? serverId) => serverId == 'srv' ? server : null;
    Future<KAvailabilitySource?> factory() async => source;

    Future<List<PlexLibraryIndexRow>?> indexer(
      MediaServerClient client,
      MediaLibrary library, {
      List<LibraryFilter> filters = const [],
    }) async {
      indexCalls++;
      bool matches(FakeTitle title) {
        for (final filter in filters) {
          final own = filter.field == kChannelNetworkField ? title.networks : title.studios;
          final hit = own.any(filter.values.contains);
          if (filter.op.isNegated ? hit : !hit) return false;
        }
        return true;
      }

      return [
        for (final title in server.libraries[library.id] ?? const <FakeTitle>[])
          if (matches(title))
            (
              ratingKey: title.item.id,
              guid: 'plex://${library.kind == MediaKind.show ? 'show' : 'movie'}/${_discoverId(title.item.id)}',
              addedAt: title.item.addedAt,
              released: '${title.item.year}',
              studio: title.item.studio,
            ),
      ];
    }

    Future<List<MediaItem>> itemsByIds(MediaServerClient client, List<String> ids) async {
      idRequests.add(ids);
      return [
        for (final titles in server.libraries.values)
          for (final title in titles)
            if (ids.contains(title.item.id)) title.item,
      ];
    }

    KChannelsRepository repository() => KChannelsRepository(
      studioLister: lister.call,
      store: store,
      now: () => now,
      availabilityStore: availabilityStore,
      indexer: indexer,
      itemsByIds: itemsByIds,
      idle: gate,
    );

    /// Ids of the titles of [library] whose name starts with [title].
    List<String> ids(String library, String title) => [
      for (final entry in server.libraries[library]!)
        if (entry.item.title!.startsWith(title)) entry.item.id,
    ];

    void available(String library, String title, Set<String> channels) {
      for (final id in ids(library, title)) {
        source.available[id] = channels;
      }
    }

    KChannelSummary? channel(KChannelsRepository repo, String id) =>
        repo.channels.value!.where((summary) => summary.channel.id == id).firstOrNull;

    setUp(() {
      server = FakeChannelServer();
      lister = FakeStudioLister(server);
      store = MemoryChannelsStore();
      availabilityStore = _MemoryAvailabilityStore();
      source = _FakeSource();
      now = DateTime(2026, 12, 8, 12);
      indexCalls = 0;
      idRequests = [];
      gate = KIdleGate(settle: const Duration(milliseconds: 20), poll: const Duration(milliseconds: 10));
      movies = fakeLibrary('1', MediaKind.movie, updatedAt: 1);
      shows = fakeLibrary('2', MediaKind.show, updatedAt: 1);
    });

    group('while the user scrolls', () {
      const scroll = Object();
      Future<void> aWhile() => Future<void>.delayed(const Duration(milliseconds: 80));

      test('nothing is listed, asked or published until the scroll is over', () async {
        server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
        final repo = repository();
        gate.setBusy(scroll, true);
        final loading = repo.load(libraries: [movies], clientFor: clientFor, availability: factory);

        await aWhile();
        expect(repo.channels.value, isNull, reason: 'the row is not built in the middle of a scroll');
        expect(indexCalls, 0);
        expect(source.asked, isEmpty);
        expect(availabilityStore.writes, 0);

        gate.setBusy(scroll, false);
        await loading;
        expect(channel(repo, 'appletv')!.count, 3);
        expect(indexCalls, 1);
        expect(source.asked, hasLength(3));
      });

      test('a pass under way stops asking, and goes on where it was', () async {
        server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 12);
        final repo = repository();
        source.onAsk = () {
          if (source.asked.length == 4) gate.setBusy(scroll, true);
        };
        final loading = repo.load(libraries: [movies], clientFor: clientFor, availability: factory);

        await aWhile();
        // The lookups already on their way land; no new one starts.
        expect(source.asked, hasLength(4));
        expect(source.inFlight, 0);

        gate.setBusy(scroll, false);
        await loading;
        expect(source.asked, hasLength(12));
        expect(source.asked.toSet(), hasLength(12), reason: 'each title once');
        expect(source.closed, 1);
      });

      test('a list that availability changed is published when the scroll is over, not during it', () async {
        server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
        server.add('1', MediaKind.movie, studio: 'Imagine Documentaries', title: 'Tenzing');
        available('1', 'Tenzing', {'appletv'});
        final repo = repository();
        var notifications = 0;
        repo.channels.addListener(() => notifications++);
        // The scroll starts as the last answer is on its way.
        source.onAsk = () {
          if (source.asked.length == 4) gate.setBusy(scroll, true);
        };
        final loading = repo.load(libraries: [movies], clientFor: clientFor, availability: factory);

        await aWhile();
        expect(source.asked, hasLength(4));
        expect(source.inFlight, 0);
        // The origin-only list went out before the scroll. The one with
        // Tenzing in it, and the cache with the answers, wait.
        expect(notifications, 1);
        expect(channel(repo, 'appletv')!.count, 3);
        final writes = availabilityStore.writes;

        gate.setBusy(scroll, false);
        await loading;
        expect(notifications, 2);
        expect(channel(repo, 'appletv')!.count, 4);
        expect(availabilityStore.writes, greaterThan(writes));
      });

      test('libraries that changed meanwhile: what waited is dropped', () async {
        server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
        server.add('2', MediaKind.show, network: 'Netflix', count: 3);
        final repo = repository();
        gate.setBusy(scroll, true);
        final first = repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
        await aWhile();
        final second = repo.load(libraries: [shows], clientFor: clientFor, availability: factory);
        gate.setBusy(scroll, false);
        await Future.wait([first, second]);
        expect(channel(repo, 'appletv'), isNull);
        expect(channel(repo, 'netflix')!.count, 3);
      });
    });

    test('a film of another studio that streams on Apple TV+ is in Apple TV, once', () async {
      server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
      server.add('1', MediaKind.movie, studio: 'Imagine Documentaries', title: 'Tenzing');
      available('1', 'Tenzing', {'appletv'});
      // Apple's own films stream there too: they are not counted twice.
      available('1', 'Apple Studios', {'appletv'});
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);

      final apple = channel(repo, 'appletv')!;
      expect(apple.count, 4);
      expect(apple.extras.map((extra) => extra.id), ids('1', 'Tenzing'));
      // Newest title first: the tile and the wall show Tenzing.
      expect(apple.art.first.posterPath, '/library/metadata/3/thumb/1');

      final shelf = await repo.shelf(apple, KChannelShelfKind.recentlyAdded, clientFor);
      expect(shelf.items.map((item) => item.title), [
        'Tenzing 3',
        'Apple Studios 2',
        'Apple Studios 1',
        'Apple Studios 0',
      ]);
      expect(shelf.more, isFalse);
      final films = await repo.shelf(apple, KChannelShelfKind.movies, clientFor);
      expect(films.items, hasLength(4));
      expect(films.items.map((item) => item.id).toSet(), hasLength(4));
      expect((await repo.shelf(apple, KChannelShelfKind.shows, clientFor)).items, isEmpty);
      expect(
        (await _readAll(repo.pager(apple, KChannelShelfKind.movies, clientFor))).map((i) => i.id).toSet(),
        hasLength(4),
      );
    });

    test('an offline server fails the shelf and the pager instead of reading as empty', () async {
      server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
      server.add('1', MediaKind.movie, studio: 'Imagine Documentaries', title: 'Tenzing');
      available('1', 'Tenzing', {'appletv'});
      available('1', 'Apple Studios', {'appletv'});
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      final apple = channel(repo, 'appletv')!;

      MediaServerClient? offline(String? serverId) => null;
      final shelf = await repo.shelf(apple, KChannelShelfKind.movies, offline);
      expect(shelf.failed, isTrue);

      final pager = repo.pager(apple, KChannelShelfKind.movies, offline);
      await expectLater(pager.page(0, 10), throwsA(anything));
      // Back online: the same pager retries the chunk it did not skip.
      final online = repo.pager(apple, KChannelShelfKind.movies, clientFor);
      expect((await online.page(0, 10)).items, hasLength(4));
    });

    test('MUBI appears once three of the films stream there, with no origin at all', () async {
      server.add('1', MediaKind.movie, studio: 'Charades', title: 'Aftersun', count: 2);
      available('1', 'Aftersun', {'mubi'});
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(repo.channels.value, isEmpty);

      server.add('1', MediaKind.movie, studio: 'Film4', title: 'Decision to Leave');
      available('1', 'Decision to Leave', {'mubi', 'netflix'});
      movies = fakeLibrary('1', MediaKind.movie, updatedAt: 2);
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);

      final mubi = channel(repo, 'mubi')!;
      expect(mubi.count, 3);
      expect(mubi.legs, isEmpty);
      expect(mubi.art, hasLength(3));
      expect(channel(repo, 'netflix'), isNull, reason: 'one title is not a channel');
      final shelf = await repo.shelf(mubi, KChannelShelfKind.recentlyAdded, clientFor);
      expect(shelf.items.map((item) => item.title), ['Decision to Leave 2', 'Aftersun 1', 'Aftersun 0']);

      // The list restores from disk with its availability titles.
      final cold = repository();
      await cold.load(libraries: [movies], clientFor: clientFor);
      expect(channel(cold, 'mubi')!.extras, hasLength(3));
    });

    test('a show its network already puts in the channel is not counted again', () async {
      server.add('2', MediaKind.show, network: 'Netflix', count: 3);
      server.add('2', MediaKind.show, network: 'Antena 3', title: 'La casa');
      // The service carries its own shows and one it licensed.
      for (final title in server.libraries['2']!) {
        source.available[title.item.id] = {'netflix'};
      }
      final repo = repository();
      await repo.load(libraries: [shows], clientFor: clientFor, availability: factory);
      final netflix = channel(repo, 'netflix')!;
      expect(netflix.count, 4);
      expect(netflix.extras.map((extra) => extra.id), ids('2', 'La casa'));
      expect(netflix.extras.single.kind, MediaKind.show);
      final shelf = await repo.shelf(netflix, KChannelShelfKind.shows, clientFor);
      expect(shelf.items, hasLength(4));
      expect((await repo.shelf(netflix, KChannelShelfKind.movies, clientFor)).items, isEmpty);
    });

    test('a shelf merges both halves in the row\'s order and keeps movies apart from shows', () async {
      server.add('1', MediaKind.movie, studio: 'Netflix', count: 2); // added 1000, 1001
      server.add('2', MediaKind.show, network: 'Netflix', count: 2); // 1002, 1003
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Godzilla', count: 30); // 1004..1033
      server.add('2', MediaKind.show, network: 'TV Tokyo', title: 'Anime', viewedLeafCount: 2); // 1034
      available('1', 'Godzilla', {'netflix'});
      available('2', 'Anime', {'netflix'});
      final repo = repository();
      await repo.load(libraries: [movies, shows], clientFor: clientFor, availability: factory);
      final netflix = channel(repo, 'netflix')!;
      expect(netflix.count, 35);

      final recent = await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor);
      expect(recent.items, hasLength(KChannelsRepository.shelfSize));
      expect(recent.items.first.title, 'Anime 34');
      final added = [for (final item in recent.items) item.addedAt!];
      expect(added, [...added]..sort((a, b) => b.compareTo(a)));
      expect(recent.more, isTrue);

      final films = await repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
      expect(films.items.every((item) => item.kind == MediaKind.movie), isTrue);
      final years = [for (final item in films.items) item.year!];
      expect(years, [...years]..sort((a, b) => b.compareTo(a)));
      final series = await repo.shelf(netflix, KChannelShelfKind.shows, clientFor);
      expect(series.items.map((item) => item.title), unorderedEquals(['Netflix 2', 'Netflix 3', 'Anime 34']));
      final watching = await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
      expect(watching.items.map((item) => item.title), ['Anime 34']);

      final all = await _readAll(repo.pager(netflix, KChannelShelfKind.movies, clientFor), pageSize: 7);
      expect(all, hasLength(32));
      expect(all.map((i) => i.globalKey).toSet(), hasLength(32));
      final allYears = [for (final item in all) item.year!];
      expect(allYears, [...allYears]..sort((a, b) => b.compareTo(a)), reason: 'both halves merged in the row order');
      // Availability titles are asked by id, at most 50 per request.
      expect(idRequests.every((request) => request.length <= 50), isTrue);
    });

    test('continue watching looks past the first 100 availability titles for ones in progress', () async {
      // The in-progress film is the oldest of 130 that stream on Netflix.
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Started', viewOffsetMs: 1200000);
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Film', count: 130);
      available('1', 'Started', {'netflix'});
      available('1', 'Film', {'netflix'});
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      final netflix = channel(repo, 'netflix')!;
      final shelf = await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
      expect(shelf.items.map((item) => item.title), [startsWith('Started')]);
    });

    test('without a plex.tv session, or on a server with no index, channels are origin-only', () async {
      server.add('1', MediaKind.movie, studio: 'Apple Studios', count: 3);
      server.add('1', MediaKind.movie, studio: 'Imagine Documentaries', title: 'Tenzing');
      available('1', 'Tenzing', {'appletv'});

      final signedOut = repository();
      await signedOut.load(libraries: [movies], clientFor: clientFor, availability: () async => null);
      expect(channel(signedOut, 'appletv')!.count, 3);
      expect(source.asked, isEmpty);

      final noFactory = repository();
      await noFactory.load(libraries: [movies], clientFor: clientFor);
      expect(channel(noFactory, 'appletv')!.count, 3);
      expect(availabilityStore.writes, 1, reason: 'only the signed-out pass touched the cache (its index)');

      // Jellyfin and Emby: no listing, so nothing to ask Discover about.
      final jellyfin = KChannelsRepository(
        studioLister: lister.call,
        store: MemoryChannelsStore(),
        now: () => now,
        availabilityStore: _MemoryAvailabilityStore(),
        indexer: (client, library, {filters = const []}) async => null,
        itemsByIds: itemsByIds,
      );
      await jellyfin.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(channel(jellyfin, 'appletv')!.count, 3);
      expect(source.asked, isEmpty);
    });

    test('answers are kept for a week and asked per title, never the whole library again', () async {
      server.add('1', MediaKind.movie, studio: 'Charades', title: 'Aftersun', count: 4);
      available('1', 'Aftersun', {'mubi'});
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(4));
      expect(source.closed, 1);
      expect(indexCalls, 1);
      final saved = availabilityStore.writes;
      expect(saved, greaterThan(0));

      // A new launch two days later: the cache answers, Discover is not asked.
      now = now.add(const Duration(days: 2));
      source.asked.clear();
      final next = repository();
      await next.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, isEmpty);
      expect(channel(next, 'mubi')!.count, 4);

      // One film is added: only it is asked about.
      server.add('1', MediaKind.movie, studio: 'Film4', title: 'Decision to Leave');
      movies = fakeLibrary('1', MediaKind.movie, updatedAt: 2);
      await next.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, ids('1', 'Decision to Leave'));

      // Past a week the first four are asked again; the new one is not.
      now = now.add(KChannelsRepository.availabilityTtl - const Duration(days: 1));
      source.asked.clear();
      source.available.clear();
      final later = repository();
      await later.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, unorderedEquals(ids('1', 'Aftersun')));
      expect(channel(later, 'mubi'), isNull, reason: 'they left the service');
    });

    test('lookups are capped per refresh, newest titles first, three at a time', () async {
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Film', count: KChannelsRepository.maxNewLookups + 40);
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(KChannelsRepository.maxNewLookups));
      expect(source.maxInFlight, 3);
      expect(source.asked.first, server.libraries['1']!.last.item.id);
      expect(source.asked, isNot(contains('item-0')));

      // The rest are picked up by the next launch.
      source.asked.clear();
      await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(40));
    });

    test('request volume: a first pass is bounded, and a library\'s answers are renewed a slice at a time', () async {
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Film', count: 1200);
      final now0 = now;
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(KChannelsRepository.maxNewLookups));
      expect(source.asked.length, lessThan(1000), reason: 'the first pass asked 1000 before');

      // The rest of the library, over the next launches.
      for (var launch = 0; launch < 2; launch++) {
        source.asked.clear();
        await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
        expect(source.asked, hasLength(KChannelsRepository.maxNewLookups));
      }
      source.asked.clear();
      await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(0), reason: 'every title is known: nothing is asked');

      // Past the TTL all 1200 answers are expired (1000 re-asks before): a slice is renewed.
      now = now0.add(KChannelsRepository.availabilityTtl + const Duration(hours: 1));
      source.asked.clear();
      await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(KChannelsRepository.maxRenewLookups));
    });

    test('a refusal stops the pass at once; failures leave origin-only channels', () async {
      server.add('1', MediaKind.movie, studio: 'A24', count: 3);
      server.add('1', MediaKind.movie, studio: 'Toho', title: 'Film', count: 60);
      source.error = const PlexDiscoverException(429, 'slow down');
      final repo = repository();
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked.length, lessThanOrEqualTo(3));
      expect(source.closed, 1);
      expect(repo.channels.value!.map((summary) => summary.channel.id), ['a24']);

      // Plain errors: given up after a few in a row.
      source
        ..asked.clear()
        ..error = StateError('offline');
      await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked.length, lessThan(10));

      // Nothing was learnt, so everything is still to be asked.
      source
        ..asked.clear()
        ..error = null;
      await repository().load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(source.asked, hasLength(63));
    });

    test('the list is published once per change: a pass that learns nothing new notifies nobody', () async {
      server.add('1', MediaKind.movie, studio: 'A24', count: 3);
      server.add('1', MediaKind.movie, studio: 'Charades', title: 'Aftersun', count: 3);
      available('1', 'Aftersun', {'mubi'});
      final repo = repository();
      var notifications = 0;
      repo.channels.addListener(() => notifications++);
      await repo.load(libraries: [movies], clientFor: clientFor, availability: factory);
      // Origin first (the row appears without waiting for Discover), then MUBI.
      expect(notifications, 2);
      expect(repo.channels.value!.map((summary) => summary.channel.id), ['a24', 'mubi']);

      // The next launch has both caches: one notification, already complete.
      final warm = repository();
      var warmNotifications = 0;
      warm.channels.addListener(() => warmNotifications++);
      final queries = server.queries.length;
      await warm.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(warmNotifications, 1);
      expect(warm.channels.value!.map((summary) => summary.channel.id), ['a24', 'mubi']);
      expect(server.queries, hasLength(queries), reason: 'a fresh list asks the server nothing');

      // Stale list, same answers: refreshed silently.
      now = now.add(const Duration(hours: 7));
      final list = warm.channels.value;
      await warm.load(libraries: [movies], clientFor: clientFor, availability: factory);
      expect(warmNotifications, 1);
      expect(identical(warm.channels.value, list), isTrue);
    });
  });
}
