import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/home/top10.dart';
import 'package:plezy/kinora/home/top10_row.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/media_card.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

MediaItem _item(String id, int plays, {MediaKind kind = MediaKind.movie, String serverId = 's1', String? guid}) =>
    testMediaItem(
      id: id,
      kind: kind,
      title: 'Title $id',
      guid: guid,
      viewCount: plays,
      serverId: serverId,
      libraryId: 'lib',
    );

MediaLibrary _library(String id, MediaKind kind, {String serverId = 's1', bool hidden = false}) =>
    MediaLibrary(id: id, backend: MediaBackend.plex, title: 'Lib $id', kind: kind, serverId: serverId, hidden: hidden);

class _FakeClient implements MediaServerClient {
  _FakeClient(this.byLibrary, {this.failing = const {}});

  final Map<String, List<MediaItem>> byLibrary;
  final Set<String> failing;
  final queries = <(String, LibraryQuery)>[];

  /// Plays the fake history holds, and the titles it can look up by id.
  List<MediaPlayEvent> plays = const [];
  Map<String, MediaItem> byId = const {};
  Object? playsError;
  DateTime? askedSince;
  Set<String> askedExcluded = const {};
  int askedMaxRows = 0;
  List<String> askedIds = const [];

  @override
  Future<List<MediaPlayEvent>> fetchPlaysSince(
    DateTime since, {
    int maxRows = 1000,
    Set<String> excludedLibraryIds = const {},
  }) async {
    askedSince = since;
    askedMaxRows = maxRows;
    askedExcluded = excludedLibraryIds;
    if (playsError != null) throw playsError!;
    return plays;
  }

  @override
  Future<List<MediaItem>> fetchItemsByIds(List<String> ids) async {
    askedIds = ids;
    return [for (final id in ids) ?byId[id]];
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    dynamic abort,
  }) async {
    queries.add((libraryId, query));
    if (failing.contains(libraryId)) throw StateError('boom');
    final items = byLibrary[libraryId] ?? const [];
    return LibraryPage<MediaItem>(items: items.take(query.limit).toList(), totalCount: items.length);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KTop10.select', () {
    test('ranks by play count, drops never-played titles and takes ten', () {
      final items = [for (var i = 0; i < 14; i++) _item('m$i', i), _item('zero', 0)];
      final top = KTop10.select(items);
      expect(top, hasLength(10));
      expect(top.first.id, 'm13');
      expect(top.last.id, 'm4');
      expect(top.every((item) => (item.viewCount ?? 0) > 0), isTrue);
    });

    test('merges movies and shows, and counts a title on two servers once', () {
      final top = KTop10.select([
        _item('a', 5, guid: 'plex://movie/1'),
        _item('b', 9, kind: MediaKind.show),
        _item('a2', 7, serverId: 's2', guid: 'plex://movie/1'),
        _item('ep', 50, kind: MediaKind.episode),
      ]);
      expect([for (final item in top) item.id], ['b', 'a2']);
    });

    test('ties keep the most recently watched first', () {
      final older = testMediaItem(id: 'old', viewCount: 3, lastViewedAt: 10, serverId: 's1');
      final newer = testMediaItem(id: 'new', viewCount: 3, lastViewedAt: 20, serverId: 's1');
      expect(
        [
          for (final item in KTop10.select([older, newer])) item.id,
        ],
        ['new', 'old'],
      );
    });

    test('fewer than three played titles are not worth a row', () {
      expect(KTop10.isWorthShowing(KTop10.select([_item('a', 4), _item('b', 2), _item('c', 0)])), isFalse);
      expect(KTop10.isWorthShowing(KTop10.select([_item('a', 4), _item('b', 2), _item('c', 1)])), isTrue);
    });
  });

  group('KTop10.fetchAllTime', () {
    test('asks every visible movie and show library for its most played, then merges', () async {
      final client = _FakeClient({
        'movies': [_item('m1', 8), _item('m2', 3)],
        'shows': [_item('s1', 6, kind: MediaKind.show), _item('s2', 0, kind: MediaKind.show)],
      });
      final top = await KTop10.fetchAllTime(
        libraries: [
          _library('movies', MediaKind.movie),
          _library('shows', MediaKind.show),
          _library('music', MediaKind.artist),
          _library('hiddenByUser', MediaKind.movie),
          _library('hiddenByServer', MediaKind.movie, hidden: true),
        ],
        hiddenLibraryKeys: {_library('hiddenByUser', MediaKind.movie).globalKey},
        clientFor: (_) => client,
      );
      expect([for (final item in top) item.id], ['m1', 's1', 'm2']);
      expect([for (final q in client.queries) q.$1]..sort(), ['movies', 'shows']);
      for (final (_, query) in client.queries) {
        expect(query.sort?.field, 'viewCount');
        expect(query.sort?.direction, LibrarySortDirection.descending);
        expect(query.limit, 10);
      }
      expect(client.queries.firstWhere((q) => q.$1 == 'shows').$2.kind, MediaKind.show);
    });

    test('a failing library is left out; all of them failing throws', () async {
      final partial = _FakeClient(
        {
          'a': [_item('x', 4)],
        },
        failing: {'b'},
      );
      final top = await KTop10.fetchAllTime(
        libraries: [_library('a', MediaKind.movie), _library('b', MediaKind.show)],
        hiddenLibraryKeys: const {},
        clientFor: (_) => partial,
      );
      expect([for (final item in top) item.id], ['x']);

      final broken = _FakeClient(const {}, failing: {'a', 'b'});
      await expectLater(
        KTop10.fetchAllTime(
          libraries: [_library('a', MediaKind.movie), _library('b', MediaKind.show)],
          hiddenLibraryKeys: const {},
          clientFor: (_) => broken,
        ),
        throwsStateError,
      );
    });

    test('backfills missing clearLogoPath on top items via fetchItemsByIds', () async {
      final client =
          _FakeClient({
              'movies': [_item('m1', 8), _item('m2', 5)],
            })
            ..byId = {
              'm1': _item('m1', 8).copyWith(clearLogoPath: '/logos/m1'),
              'm2': _item('m2', 5).copyWith(clearLogoPath: '/logos/m2'),
            };

      final top = await KTop10.fetchAllTime(
        libraries: [_library('movies', MediaKind.movie)],
        hiddenLibraryKeys: const {},
        clientFor: (_) => client,
      );

      expect(client.askedIds, ['m1', 'm2']);
      expect(top[0].clearLogoPath, '/logos/m1');
      expect(top[1].clearLogoPath, '/logos/m2');
    });
  });

  group('KTop10.fetch (last 30 days)', () {
    final now = DateTime.utc(2026, 12, 8);
    int at(int daysAgo) => now.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch ~/ 1000;
    MediaPlayEvent movie(String id, int daysAgo) => (
      itemId: id,
      seriesId: null,
      kind: MediaKind.movie,
      playedAt: at(daysAgo),
      libraryId: 'movies',
      accountId: null,
      plays: 1,
    );
    MediaPlayEvent episode(String id, String series, int daysAgo) => (
      itemId: id,
      seriesId: series,
      kind: MediaKind.episode,
      playedAt: at(daysAgo),
      libraryId: 'shows',
      accountId: null,
      plays: 1,
    );
    final libraries = [_library('movies', MediaKind.movie), _library('shows', MediaKind.show)];

    _FakeClient clientWith(List<MediaPlayEvent> plays) =>
        _FakeClient({
            'movies': [_item('m1', 9), _item('m2', 8), _item('m3', 7)],
          })
          ..plays = plays
          ..byId = {
            'm1': _item('m1', 1),
            'm2': _item('m2', 1),
            'm3': _item('m3', 1),
            'show1': _item('show1', 0, kind: MediaKind.show),
            'show2': _item('show2', 0, kind: MediaKind.show),
          };

    Future<KTop10Ranking> run(_FakeClient client, {Set<String> hidden = const {}}) =>
        KTop10.fetch(libraries: libraries, hiddenLibraryKeys: hidden, clientFor: (_) => client, now: () => now);

    test('ranks by plays in the window: a show counts its episodes, a movie each play', () async {
      final client = clientWith([
        episode('e1', 'show1', 1),
        episode('e2', 'show1', 2),
        episode('e3', 'show1', 3),
        movie('m1', 2),
        movie('m1', 4),
        movie('m2', 5),
        episode('e9', 'show2', 6),
        // Older than the window: never counted, even if the server sends it.
        movie('m3', 40),
        movie('m3', 41),
        movie('m3', 42),
        movie('m3', 43),
      ]);
      final ranking = await run(client);
      expect(ranking.recent, isTrue);
      expect([for (final item in ranking.items) item.id], ['show1', 'm1', 'm2', 'show2']);
      expect(client.askedSince, now.subtract(KTop10.window));
      expect(client.askedMaxRows, KTop10.maxHistoryRows);
      expect(client.askedIds, isNot(contains('m3')));
    });

    test('a same-day binge is one viewing; other accounts and days count again', () async {
      final client = clientWith([
        // show1: ten episodes in one day by one account = 1 viewing.
        for (var i = 0; i < 10; i++) episode('e$i', 'show1', 1),
        movie('m1', 2),
        movie('m1', 4),
        movie('m2', 3),
        movie('m3', 5),
        (
          itemId: 'm3',
          seriesId: null,
          kind: MediaKind.movie,
          playedAt: at(5),
          libraryId: 'movies',
          accountId: '7',
          plays: 1,
        ),
      ]);
      final ranking = await run(client);
      expect([for (final item in ranking.items) item.id], ['m1', 'm3', 'show1', 'm2']);
    });

    test('an entry that stands for several plays (Jellyfin PlayCount) outranks a more recent single play', () async {
      final client = clientWith([
        // Jellyfin: one entry per title, its latest play, with the title's count.
        (
          itemId: 'm1',
          seriesId: null,
          kind: MediaKind.movie,
          playedAt: at(20),
          libraryId: 'movies',
          accountId: null,
          plays: 5,
        ),
        (
          itemId: 'm2',
          seriesId: null,
          kind: MediaKind.movie,
          playedAt: at(1),
          libraryId: 'movies',
          accountId: null,
          plays: 1,
        ),
        (
          itemId: 'm3',
          seriesId: null,
          kind: MediaKind.movie,
          playedAt: at(3),
          libraryId: 'movies',
          accountId: null,
          plays: 2,
        ),
      ]);
      final ranking = await run(client);
      expect([for (final item in ranking.items) item.id], ['m1', 'm3', 'm2'], reason: 'by play count, not recency');
    });

    test('a tie goes to the most recently played title', () async {
      final client = clientWith([movie('m1', 9), movie('m2', 1), movie('m3', 5)]);
      final ranking = await run(client);
      expect([for (final item in ranking.items) item.id], ['m2', 'm3', 'm1']);
    });

    test('hidden libraries are passed to the client and filtered from the result', () async {
      final client = clientWith([movie('m1', 1), movie('m2', 2), movie('m3', 3), movie('m3', 4)]);
      client.byId = {
        ...client.byId,
        'm3': testMediaItem(id: 'm3', viewCount: 1, serverId: 's1', libraryId: 'hiddenLib'),
      };
      final hiddenLib = _library('hiddenLib', MediaKind.movie);
      final all = [...libraries, hiddenLib];

      final ranking = await KTop10.fetch(
        libraries: all,
        hiddenLibraryKeys: {hiddenLib.globalKey},
        clientFor: (_) => client,
        now: () => now,
      );
      expect(client.askedExcluded, {'hiddenLib'});
      expect(ranking.recent, isFalse, reason: 'only two visible titles left: the all-time ranking answers');

      final shown = await KTop10.fetch(
        libraries: all,
        hiddenLibraryKeys: const {},
        clientFor: (_) => client,
        now: () => now,
      );
      expect(shown.recent, isTrue);
      expect([for (final item in shown.items) item.id], ['m3', 'm1', 'm2']);
    });

    test('fewer than three titles in the window falls back to the all-time ranking', () async {
      final client = clientWith([movie('m1', 1), movie('m2', 2), movie('m3', 60)]);
      final ranking = await run(client);
      expect(ranking.recent, isFalse);
      expect([for (final item in ranking.items) item.id], ['m1', 'm2', 'm3']);
      expect(ranking.items.first.viewCount, 9, reason: 'the all-time query answered');
    });

    test('a server that cannot give its plays falls back to the all-time ranking', () async {
      final client = clientWith(const [])..playsError = StateError('no history');
      final ranking = await run(client);
      expect(ranking.recent, isFalse);
      expect(ranking.items, hasLength(3));
    });
  });

  group('KTop10Controller', () {
    test('hides under three titles, shows from three, keeps the last ranking when a refresh fails', () async {
      var round = 0;
      final controller = KTop10Controller(
        fetch: () async {
          round++;
          return switch (round) {
            1 => (items: [_item('a', 3), _item('b', 2)], recent: false),
            2 => (items: [_item('a', 3), _item('b', 2), _item('c', 1)], recent: true),
            _ => throw StateError('offline'),
          };
        },
      );
      await controller.refresh();
      expect(controller.visible, isFalse);
      await controller.refresh();
      expect(controller.visible, isTrue);
      expect(controller.items, hasLength(3));
      expect(controller.recent, isTrue);
      await controller.refresh();
      expect(controller.visible, isTrue, reason: 'a failed refresh keeps what was there');
      controller.dispose();
    });

    test('a first load that fails leaves the row hidden', () async {
      final controller = KTop10Controller(fetch: () async => throw StateError('offline'));
      await controller.refresh();
      expect(controller.visible, isFalse);
      controller.dispose();
    });
  });

  group('KTop10Row', () {
    setUp(() async {
      LocaleSettings.setLocaleSync(AppLocale.en);
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
    });

    Future<void> pumpRow(WidgetTester tester, List<MediaItem> items) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(body: KTop10Row(items: items)),
        ),
      );
    }

    testWidgets('lists ten posters through a lazy horizontal builder', (tester) async {
      final items = [for (var i = 0; i < 10; i++) _item('m$i', 20 - i)];
      await pumpRow(tester, items);

      expect(find.text(t.kinoraHome.top10Title), findsOneWidget);
      expect(find.text(t.kinoraHome.top10Subtitle), findsOneWidget);

      final list = tester.widget<ListView>(find.byType(ListView));
      expect(list.scrollDirection, Axis.horizontal);
      final delegate = list.childrenDelegate as SliverChildBuilderDelegate;
      expect(delegate.estimatedChildCount, 10);

      // Lazy: only what the screen reaches is built.
      final built = find.byType(MediaCard).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThan(10));

      // Every poster is reachable, last one included, at 112x168.
      final seen = <String>{};
      for (var i = 0; i < 12; i++) {
        for (final card in tester.widgetList<MediaCard>(find.byType(MediaCard))) {
          seen.add((card.item as MediaItem).id);
          expect(card.width, 112);
          expect(card.height, 168);
        }
        await tester.drag(find.byType(ListView), const Offset(-250, 0));
        await tester.pump();
      }
      expect(seen, {for (final item in items) item.id});
    });

    testWidgets('the subtitle says "this month" for the window and nothing more for the fallback', (tester) async {
      final items = [for (var i = 0; i < 3; i++) _item('m$i', 9 - i)];
      await pumpRow(tester, items);
      expect(find.text(t.kinoraHome.top10Subtitle), findsOneWidget);
      expect(find.text(t.kinoraHome.top10SubtitleMonth), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(body: KTop10Row(items: items, recent: true)),
        ),
      );
      expect(find.text(t.kinoraHome.top10SubtitleMonth), findsOneWidget);
      expect(find.text(t.kinoraHome.top10Subtitle), findsNothing);
      expect(t.kinoraHome.top10SubtitleMonth, 'Most watched this month');
    });

    testWidgets('the rank numbers are cached glyphs, laid out once', (tester) async {
      final first = KTop10Rank.of(1);
      expect(KTop10Rank.of(1), same(first));
      expect(KTop10Rank.of(10).width, greaterThan(first.width));
      await pumpRow(tester, [for (var i = 0; i < 3; i++) _item('m$i', 9 - i)]);
      expect(KTop10Rank.of(1), same(first));
    });
  });
}
