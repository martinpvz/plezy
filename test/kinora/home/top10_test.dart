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

  group('KTop10.fetch', () {
    test('asks every visible movie and show library for its most played, then merges', () async {
      final client = _FakeClient({
        'movies': [_item('m1', 8), _item('m2', 3)],
        'shows': [_item('s1', 6, kind: MediaKind.show), _item('s2', 0, kind: MediaKind.show)],
      });
      final top = await KTop10.fetch(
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
      final top = await KTop10.fetch(
        libraries: [_library('a', MediaKind.movie), _library('b', MediaKind.show)],
        hiddenLibraryKeys: const {},
        clientFor: (_) => partial,
      );
      expect([for (final item in top) item.id], ['x']);

      final broken = _FakeClient(const {}, failing: {'a', 'b'});
      await expectLater(
        KTop10.fetch(
          libraries: [_library('a', MediaKind.movie), _library('b', MediaKind.show)],
          hiddenLibraryKeys: const {},
          clientFor: (_) => broken,
        ),
        throwsStateError,
      );
    });
  });

  group('KTop10Controller', () {
    test('hides under three titles, shows from three, keeps the last ranking when a refresh fails', () async {
      var round = 0;
      final controller = KTop10Controller(
        fetch: () async {
          round++;
          return switch (round) {
            1 => [_item('a', 3), _item('b', 2)],
            2 => [_item('a', 3), _item('b', 2), _item('c', 1)],
            _ => throw StateError('offline'),
          };
        },
      );
      await controller.refresh();
      expect(controller.visible, isFalse);
      await controller.refresh();
      expect(controller.visible, isTrue);
      expect(controller.items, hasLength(3));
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

    testWidgets('the rank numbers are cached glyphs, laid out once', (tester) async {
      final first = KTop10Rank.of(1);
      expect(KTop10Rank.of(1), same(first));
      expect(KTop10Rank.of(10).width, greaterThan(first.width));
      await pumpRow(tester, [for (var i = 0; i < 3; i++) _item('m$i', 9 - i)]);
      expect(KTop10Rank.of(1), same(first));
    });
  });
}
