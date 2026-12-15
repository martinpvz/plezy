import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/services/plex_api_cache.dart';

import '../../test_helpers/backend_client_fixtures.dart';
import 'channel_fakes.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

void main() {
  group('grouping a library\'s studios into channels', () {
    final shows = fakeLibrary('2', MediaKind.show);

    KStudioValue studio(String name) => KStudioValue(field: kChannelStudioField, value: name, title: name);
    KStudioValue network(String id, String name) => KStudioValue(field: kChannelNetworkField, value: id, title: name);

    test('aliases of a channel are OR-ed in one clause; unknown studios are dropped', () {
      final legs = buildChannelLegs(fakeLibrary('1', MediaKind.movie), [
        studio('Warner Bros. Pictures'),
        studio('New Line Cinema'),
        studio('Studio Ghibli'),
        studio('Pixar'),
      ]);
      expect(legs.keys, unorderedEquals(['max', 'disneyplus']));
      final max = legs['max']!.single;
      expect(max.libraryId, '1');
      expect(max.kind, MediaKind.movie);
      expect(max.filters.single.field, 'studio');
      expect(max.filters.single.values, ['Warner Bros. Pictures', 'New Line Cinema']);
    });

    test('a show library selects by network and by studio', () {
      final legs = buildChannelLegs(shows, [
        network('10', 'Netflix'),
        network('11', 'NBC'),
        studio('Netflix Studios'),
        studio('Warner Bros. Television'),
      ]);
      expect(legs['netflix']!.map((leg) => leg.filters.first.field), ['network', 'studio']);
      expect(legs['netflix']!.first.filters.single.values, ['10']);
      expect(legs['universal']!.single.filters.single.values, ['11']);
    });

    test("a studio selection leaves out what aired on another channel's own service", () {
      final legs = buildChannelLegs(shows, [
        network('10', 'Netflix'),
        network('12', 'HBO'),
        network('11', 'NBC'),
        studio('Sony Pictures Television'),
        studio('Warner Bros. Television'),
      ]);
      // Sony made it, Netflix or HBO aired it: it is theirs, not Sony's.
      final sony = legs['sonypictures']!.single;
      expect(sony.filters.first.values, ['Sony Pictures Television']);
      expect(sony.filters.last.field, 'network');
      expect(sony.filters.last.op, LibraryFilterOperator.isNot);
      expect(sony.filters.last.values, unorderedEquals(['10', '12']));
      // HBO is Max's own network: only Netflix is left out of its studios.
      final maxStudios = legs['max']!.last;
      expect(maxStudios.filters.last.values, ['10']);
      // NBC is not a streaming service's name: nothing is taken from it.
      expect(legs['universal']!.single.filters, hasLength(1));
    });

    test('a value that cannot be sent in a comma-joined clause is skipped', () {
      expect(
        buildChannelLegs(shows, [
          studio('Netflix, Inc.'),
          const KStudioValue(field: 'studio', value: '', title: 'A24'),
        ]),
        isEmpty,
      );
    });

    test('legs survive a round trip through the cache', () {
      final legs = buildChannelLegs(shows, [network('10', 'Netflix'), studio('Sony Pictures Television')]);
      for (final leg in legs.values.expand((list) => list)) {
        final copy = KChannelLeg.fromJson(jsonDecode(jsonEncode(leg.toJson())))!;
        expect(copy.serverId, leg.serverId);
        expect(copy.libraryId, leg.libraryId);
        expect(copy.kind, leg.kind);
        expect(copy.filters, leg.filters);
      }
      expect(KChannelLeg.fromJson({'library': '1', 'kind': 'movie', 'filters': <Object>[]}), isNull);
      expect(KChannelLeg.fromJson('junk'), isNull);
    });
  });

  group('the repository', () {
    late FakeChannelServer server;
    late FakeStudioLister lister;
    late MemoryChannelsStore store;
    late DateTime now;
    late List<MediaLibrary> libraries;

    MediaServerClient? clientFor(String? id) => id == 'srv' ? server : null;
    KChannelsRepository repository() => KChannelsRepository(studioLister: lister.call, store: store, now: () => now);

    setUp(() {
      server = FakeChannelServer();
      lister = FakeStudioLister(server);
      store = MemoryChannelsStore();
      now = DateTime(2026, 12, 8, 10);
      libraries = [fakeLibrary('1', MediaKind.movie, updatedAt: 100), fakeLibrary('2', MediaKind.show, updatedAt: 200)];
      server
        ..add('1', MediaKind.movie, studio: 'Netflix', count: 4)
        ..add('1', MediaKind.movie, studio: 'Pixar', count: 20)
        ..add('1', MediaKind.movie, studio: 'A24', count: 2)
        ..add('1', MediaKind.movie, studio: 'Studio Ghibli', count: 9)
        ..add('2', MediaKind.show, network: 'Netflix', count: 3)
        ..add('2', MediaKind.show, network: 'HBO', count: 1);
    });

    test('only channels with at least three titles, the largest first', () async {
      final repo = repository();
      expect(repo.channels.value, isNull);
      await repo.load(libraries: libraries, clientFor: clientFor);

      final channels = repo.channels.value!;
      expect(channels.map((c) => (c.channel.id, c.count)), [('disneyplus', 20), ('netflix', 7)]);
      // Netflix spans both libraries; its art is the most recently added.
      expect(channels.last.legs.map((leg) => leg.libraryId), unorderedEquals(['1', '2']));
      expect(channels.last.art.first.posterPath, isNotNull);
      expect(channels.last.art.first.serverId, 'srv');
    });

    test('finding them never scans a library: one listing per library, one small page per selection', () async {
      await repository().load(libraries: libraries, clientFor: clientFor);
      expect(lister.calls, 2);
      // Netflix ×2, Disney+, A24, Max: five selections, each a single page.
      expect(server.queries, hasLength(5));
      for (final (_, query) in server.queries) {
        expect(query.offset, 0);
        expect(query.limit, lessThanOrEqualTo(12));
        expect(query.filters, isNotEmpty, reason: 'filtered server-side');
        expect(query.sort, const LibrarySort(field: 'addedAt'));
      }
    });

    test('a title matched by two selections is counted once', () async {
      server.libraries.clear();
      // Three shows, each on Netflix and by Netflix Studios.
      server.add('2', MediaKind.show, network: 'Netflix', count: 3);
      server.libraries['2'] = [
        for (final title in server.libraries['2']!)
          FakeTitle(title.item, networks: title.networks, studios: ['Netflix Studios']),
      ];
      final repo = repository();
      await repo.load(libraries: libraries, clientFor: clientFor);
      expect(repo.channels.value!.single.count, 3);
    });

    test('hidden, shared, music and offline libraries are not asked', () async {
      final repo = repository();
      await repo.load(
        libraries: [
          const MediaLibrary(
            id: '9',
            backend: MediaBackend.plex,
            title: 'Music',
            kind: MediaKind.artist,
            serverId: 'srv',
          ),
          const MediaLibrary(
            id: '1',
            backend: MediaBackend.plex,
            title: 'Hidden',
            kind: MediaKind.movie,
            serverId: 'srv',
            hidden: true,
          ),
          const MediaLibrary(
            id: '1',
            backend: MediaBackend.plex,
            title: 'Shared',
            kind: MediaKind.movie,
            serverId: 'srv',
            isShared: true,
          ),
          fakeLibrary('1', MediaKind.movie, serverId: 'offline'),
        ],
        clientFor: clientFor,
      );
      expect(repo.channels.value, isEmpty);
      expect(lister.calls, 0);
      expect(server.queries, isEmpty);
    });

    test('a loaded list is served from memory until it ages or the library changes', () async {
      final repo = repository();
      await repo.load(libraries: libraries, clientFor: clientFor);
      final first = repo.channels.value;
      final requests = server.queries.length;

      await repo.load(libraries: libraries, clientFor: clientFor);
      expect(server.queries, hasLength(requests));
      expect(lister.calls, 2);

      // Past the TTL: asked again, and an unchanged answer keeps the list's
      // identity, so nothing that listens rebuilds.
      var notified = 0;
      repo.channels.addListener(() => notified++);
      now = now.add(KChannelsRepository.listTtl + const Duration(minutes: 1));
      await repo.load(libraries: libraries, clientFor: clientFor);
      expect(lister.calls, 4);
      expect(repo.channels.value, same(first));
      expect(notified, 0);

      // The server stamped the movie library as updated: asked again.
      server.add('1', MediaKind.movie, studio: 'A24', count: 5);
      await repo.load(
        libraries: [fakeLibrary('1', MediaKind.movie, updatedAt: 101), libraries.last],
        clientFor: clientFor,
      );
      expect(lister.calls, 6);
      expect(repo.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix', 'a24']);
      expect(notified, 1);
    });

    test('force asks again; concurrent loads share one refresh', () async {
      final repo = repository();
      await Future.wait([
        repo.load(libraries: libraries, clientFor: clientFor),
        repo.load(libraries: libraries, clientFor: clientFor),
      ]);
      expect(lister.calls, 2);
      await repo.load(libraries: libraries, clientFor: clientFor, force: true);
      expect(lister.calls, 4);
    });

    test('the list is saved, and the next launch shows it without asking the server', () async {
      await repository().load(libraries: libraries, clientFor: clientFor);
      expect(store.writes, 1);
      final requests = server.queries.length;

      final next = repository();
      await next.load(libraries: libraries, clientFor: clientFor);
      expect(next.channels.value!.map((c) => (c.channel.id, c.count)), [('disneyplus', 20), ('netflix', 7)]);
      expect(next.channels.value!.first.legs.single.filters.single.values, ['Pixar']);
      expect(server.queries, hasLength(requests));
      expect(lister.calls, 2);
    });

    test('a saved list that is stale shows at once and is then replaced', () async {
      await repository().load(libraries: libraries, clientFor: clientFor);
      server.add('1', MediaKind.movie, studio: 'A24', count: 5);
      now = now.add(const Duration(days: 2));

      final next = repository();
      final seen = <List<String>>[];
      next.channels.addListener(
        () => seen.add([for (final c in next.channels.value ?? const <KChannelSummary>[]) c.channel.id]),
      );
      await next.load(libraries: libraries, clientFor: clientFor);
      expect(seen, [
        ['disneyplus', 'netflix'],
        ['disneyplus', 'netflix', 'a24'],
      ]);
      expect(store.writes, 2);
    });

    test('a saved list for other libraries is ignored', () async {
      await repository().load(libraries: libraries, clientFor: clientFor);
      final next = repository();
      await next.load(libraries: [libraries.first], clientFor: clientFor);
      expect(next.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix']);
      expect(next.channels.value!.last.count, 4);
      expect(lister.calls, 3);
    });

    test('another profile never sees the previous profile\'s list, saved list or shelves', () async {
      server.add('1', MediaKind.movie, studio: 'Netflix', title: 'Half watched', viewOffsetMs: 1200000);
      final repo = repository()..adoptProfile('adult');
      await repo.load(libraries: libraries, clientFor: clientFor);
      final netflix = repo.channels.value!.firstWhere((c) => c.channel.id == 'netflix');
      final watching = await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
      expect(watching.items, isNotEmpty);

      // Same server, same libraries, other profile: nothing carries over.
      repo.adoptProfile('kid');
      expect(repo.channels.value, isNull);
      server.queries.clear();
      await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
      expect(server.queries, isNotEmpty, reason: 'the shelf is asked again, not served from the adult\'s cache');

      // A relaunch as the kid does not restore the adult's saved list either:
      // with the servers down, nothing is shown.
      lister.fail = true;
      final relaunched = repository()..adoptProfile('kid');
      await relaunched.load(libraries: libraries, clientFor: clientFor);
      expect(relaunched.channels.value, isEmpty);
      // ...while the adult's own relaunch still gets it from disk.
      final adult = repository()..adoptProfile('adult');
      await adult.load(libraries: libraries, clientFor: clientFor);
      expect(adult.channels.value, isNotEmpty);
    });

    test('a server that fails does not wipe a list that is known, nor get saved', () async {
      final repo = repository();
      await repo.load(libraries: libraries, clientFor: clientFor);
      final known = repo.channels.value;

      lister.fail = true;
      await repo.load(libraries: libraries, clientFor: clientFor, force: true);
      expect(repo.channels.value, same(known));
      expect(store.writes, 1);

      // Nothing known yet and nothing answers: no channels, nothing saved,
      // and the next load asks again.
      final cold = KChannelsRepository(studioLister: lister.call, store: MemoryChannelsStore(), now: () => now);
      await cold.load(libraries: libraries, clientFor: clientFor);
      expect(cold.channels.value, isEmpty);
      lister.fail = false;
      await cold.load(libraries: libraries, clientFor: clientFor);
      expect(cold.channels.value, hasLength(2));
    });

    group('shelves', () {
      late KChannelsRepository repo;
      late KChannelSummary netflix;
      late KChannelSummary disney;

      setUp(() async {
        server
          ..add('1', MediaKind.movie, studio: 'Pixar', count: 30)
          ..add('1', MediaKind.movie, studio: 'Netflix', title: 'Half watched', viewOffsetMs: 1200000)
          ..add('2', MediaKind.show, network: 'Netflix', title: 'Mid season', viewedLeafCount: 4);
        repo = repository();
        await repo.load(libraries: libraries, clientFor: clientFor);
        netflix = repo.channels.value!.firstWhere((c) => c.channel.id == 'netflix');
        disney = repo.channels.value!.firstWhere((c) => c.channel.id == 'disneyplus');
        server.queries.clear();
      });

      test('recently added mixes movies and shows, newest first', () async {
        final shelf = await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor);
        expect(shelf.items, hasLength(9));
        expect(shelf.items.map((i) => i.kind).toSet(), {MediaKind.movie, MediaKind.show});
        final added = [for (final item in shelf.items) item.addedAt!];
        expect(added, [...added]..sort((a, b) => b.compareTo(a)));
        expect(shelf.more, isFalse);
        expect(server.queries, hasLength(2));
      });

      test('movies and shows each ask only their own libraries, a page at a time', () async {
        final movies = await repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
        final shows = await repo.shelf(netflix, KChannelShelfKind.shows, clientFor);
        expect(movies.items.every((i) => i.kind == MediaKind.movie), isTrue);
        expect(movies.items, hasLength(5));
        expect(shows.items.every((i) => i.kind == MediaKind.show), isTrue);
        expect(shows.items, hasLength(4));
        expect(server.queries.map((q) => (q.$1, q.$2.limit)), [('1', 24), ('2', 24)]);

        final big = await repo.shelf(disney, KChannelShelfKind.movies, clientFor);
        expect(big.items, hasLength(KChannelsRepository.shelfSize));
        expect(big.more, isTrue);
        expect(await repo.shelf(disney, KChannelShelfKind.shows, clientFor), same(KChannelShelf.empty));
      });

      test('continue watching keeps only what is in progress', () async {
        final shelf = await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
        expect(
          shelf.items.map((i) => i.title),
          unorderedEquals([startsWith('Half watched'), startsWith('Mid season')]),
        );
        expect(shelf.more, isFalse);
        expect((await repo.shelf(disney, KChannelShelfKind.continueWatching, clientFor)).items, isEmpty);
      });

      test('a shelf is cached, then asked again when it has aged', () async {
        final first = await repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
        expect(await repo.shelf(netflix, KChannelShelfKind.movies, clientFor), same(first));
        expect(server.queries, hasLength(1));
        now = now.add(KChannelsRepository.shelfTtl + const Duration(seconds: 1));
        await repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
        expect(server.queries, hasLength(2));
      });

      test('a selection that fails leaves the rest of the shelf', () async {
        server.failures = 1;
        final shelf = await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor);
        expect(shelf.items, isNotEmpty);
        expect(shelf.items.map((i) => i.kind).toSet(), hasLength(1));
      });

      test('a shelf that came back short is not cached: asking again reaches the server', () async {
        server.failures = 1;
        final short = await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor);
        server.queries.clear();
        final whole = await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor);
        expect(server.queries, hasLength(2), reason: 'both selections asked again, not the short answer served');
        expect(whole.items.length, greaterThan(short.items.length));
        // The whole one is cached as before.
        expect(await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor), same(whole));
        // And `force` goes past even a whole one.
        server.queries.clear();
        await repo.shelf(netflix, KChannelShelfKind.recentlyAdded, clientFor, force: true);
        expect(server.queries, hasLength(2));
      });

      test('a shelf answered for the previous profile is not kept for the next one', () async {
        repo.adoptProfile('adult');
        final inFlight = repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
        repo.adoptProfile('kid');
        await inFlight;
        server.queries.clear();
        await repo.shelf(netflix, KChannelShelfKind.movies, clientFor);
        expect(server.queries, isNotEmpty, reason: 'the adult\'s late answer must not serve the kid');
      });

      test('continue watching finds started titles that finished ones crowd out of the first page', () async {
        // 60 films watched to the end since: the started ones are not in the
        // 24 most recently viewed.
        server.add('1', MediaKind.movie, studio: 'Netflix', title: 'Finished', count: 60, watched: true);
        final shelf = await repo.shelf(netflix, KChannelShelfKind.continueWatching, clientFor);
        expect(
          shelf.items.map((i) => i.title),
          unorderedEquals([startsWith('Half watched'), startsWith('Mid season')]),
        );
        expect(shelf.items.any((i) => i.title!.startsWith('Finished')), isFalse);
      });

      test('see all pages through every title', () async {
        final pager = repo.pager(disney, KChannelShelfKind.movies, clientFor);
        final all = <MediaItem>[];
        while (true) {
          final page = await pager.page(all.length, 20);
          if (page.items.isEmpty) break;
          all.addAll(page.items);
        }
        expect(all, hasLength(50));
        expect(all.map((i) => i.globalKey).toSet(), hasLength(50));
        expect(server.queries.map((q) => (q.$2.offset, q.$2.limit)), [(0, 100)]);
      });

      test('see all fetches only as far as the user scrolled', () async {
        server.add('1', MediaKind.movie, studio: 'Pixar', count: 450);
        final pager = repo.pager(disney, KChannelShelfKind.movies, clientFor);
        final first = await pager.page(0, 60);
        expect(first.items, hasLength(60));
        expect(first.totalCount, 500);
        // One server page of 100, not the 500 titles.
        expect(server.queries.map((q) => (q.$2.offset, q.$2.limit)), [(0, 100)]);

        await pager.page(60, 60);
        expect(server.queries.map((q) => q.$2.offset), [0, 100]);
        // Titles already read are served from memory.
        final again = await pager.page(0, 60);
        expect(again.items.map((i) => i.id), first.items.map((i) => i.id));
        expect(server.queries, hasLength(2));
        final years = [
          for (final item in [...first.items]) item.year!,
        ];
        expect(years, [...years]..sort((a, b) => b.compareTo(a)));
      });
    });
  });

  group('on the wire', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('Plex: studios and networks come from the section\'s filter listings', () async {
      final paths = <String>[];
      final client = testPlexClient(
        handler: (request) async {
          paths.add(request.url.path);
          return _json({
            'MediaContainer': {
              'Directory': request.url.path.endsWith('/network')
                  ? [
                      {'fastKey': '/library/sections/2/all?network=4821', 'key': '4821', 'title': 'Netflix'},
                    ]
                  : [
                      {
                        'fastKey': '/library/sections/2/all?studio=Warner%20Bros.%20Television',
                        'key': 'Warner Bros. Television',
                        'title': 'Warner Bros. Television',
                      },
                      {'key': '20th%20Century%20Fox', 'title': '20th Century Fox'},
                    ],
            },
          });
        },
      );
      addTearDown(client.close);

      final shows = await listLibraryStudioValues(client, fakeLibrary('2', MediaKind.show));
      expect(paths, unorderedEquals(['/library/sections/2/studio', '/library/sections/2/network']));
      expect(shows.map((v) => (v.field, v.value, v.title)), [
        ('studio', 'Warner Bros. Television', 'Warner Bros. Television'),
        ('studio', '20th Century Fox', '20th Century Fox'),
        ('network', '4821', 'Netflix'),
      ]);

      paths.clear();
      await listLibraryStudioValues(client, fakeLibrary('1', MediaKind.movie));
      expect(paths, ['/library/sections/1/studio']);
    });

    test('Plex: a missing network listing still yields the studios', () async {
      final client = testPlexClient(
        handler: (request) async => request.url.path.endsWith('/network')
            ? http.Response('not found', 404)
            : _json({
                'MediaContainer': {
                  'Directory': [
                    {'key': 'HBO', 'title': 'HBO'},
                  ],
                },
              }),
      );
      addTearDown(client.close);
      final values = await listLibraryStudioValues(client, fakeLibrary('2', MediaKind.show));
      expect(values.map((v) => v.title), ['HBO']);
    });

    test('Plex: a channel is one filtered, sorted, paged section query', () async {
      final requests = <Uri>[];
      final client = testPlexClient(
        handler: (request) async {
          requests.add(request.url);
          return _json({
            'MediaContainer': {'size': 0, 'totalSize': 0, 'Metadata': <Object>[]},
          });
        },
      );
      addTearDown(client.close);
      final legs = buildChannelLegs(fakeLibrary('2', MediaKind.show), const [
        KStudioValue(field: 'network', value: '4821', title: 'Netflix'),
        KStudioValue(field: 'studio', value: 'Warner Bros. Television', title: 'Warner Bros. Television'),
        KStudioValue(field: 'studio', value: 'HBO Films', title: 'HBO Films'),
      ]);
      final leg = legs['max']!.single;
      await client.fetchLibraryPagedContent(
        leg.libraryId,
        query: LibraryQuery(
          kind: leg.kind,
          limit: 12,
          sort: const LibrarySort(field: 'addedAt'),
          filters: leg.filters,
        ),
        libraryKind: leg.kind,
      );

      final url = requests.single;
      expect(url.path, '/library/sections/2/all');
      expect(url.queryParameters['type'], '2');
      expect(url.queryParameters['studio'], 'Warner Bros. Television,HBO Films');
      expect(url.queryParameters['network!'], '4821');
      expect(url.queryParameters['sort'], 'addedAt:desc');
      expect(url.queryParameters['X-Plex-Container-Size'], '12');
      expect(url.queryParameters['X-Plex-Container-Start'], '0');
    });

    for (final (name, makeClient) in [('Jellyfin', testJellyfinClient), ('Emby', testEmbyClient)]) {
      test('$name: studios come from /Studios, titles from /Items?StudioIds', () async {
        final requests = <Uri>[];
        final client = makeClient(
          handler: (request) async {
            requests.add(request.url);
            return request.url.path == '/Studios'
                ? _json({
                    'Items': [
                      {'Id': 'st-1', 'Name': 'Netflix'},
                      {'Id': 'st-2', 'Name': 'Netflix Studios'},
                      {'Id': 'st-3', 'Name': 'Toho'},
                      {'Id': '', 'Name': 'Broken'},
                    ],
                  })
                : _json({'Items': <Object>[], 'TotalRecordCount': 0});
          },
        );
        addTearDown(client.close);
        final library = MediaLibrary(
          id: 'lib-1',
          backend: MediaBackend.jellyfin,
          title: 'Shows',
          kind: MediaKind.show,
          serverId: 'srv-1',
        );

        final values = await listLibraryStudioValues(client, library);
        final listing = requests.single;
        expect(listing.path, '/Studios');
        expect(listing.queryParameters, containsPair('ParentId', 'lib-1'));
        expect(listing.queryParameters, containsPair('IncludeItemTypes', 'Series'));
        expect(listing.queryParameters, containsPair('UserId', 'user-1'));
        expect(listing.queryParameters, containsPair('EnableImages', 'false'));
        expect(values.map((v) => (v.field, v.value, v.title)), [
          ('studio', 'st-1', 'Netflix'),
          ('studio', 'st-2', 'Netflix Studios'),
          ('studio', 'st-3', 'Toho'),
        ]);

        final leg = buildChannelLegs(library, values)['netflix']!.single;
        requests.clear();
        await client.fetchLibraryPagedContent(
          leg.libraryId,
          query: LibraryQuery(
            kind: leg.kind,
            limit: 12,
            sort: const LibrarySort(field: 'addedAt'),
            filters: leg.filters,
          ),
          libraryKind: leg.kind,
        );
        final items = requests.single;
        expect(items.path, endsWith('/Items'));
        expect(items.queryParameters, containsPair('StudioIds', 'st-1|st-2'));
        expect(items.queryParameters, containsPair('ParentId', 'lib-1'));
        expect(items.queryParameters, containsPair('IncludeItemTypes', 'Series'));
        expect(items.queryParameters, containsPair('Limit', '12'));
        expect(items.queryParameters, containsPair('SortBy', 'DateCreated'));
        expect(items.queryParameters, containsPair('SortOrder', 'Descending'));
      });
    }
  });
}
