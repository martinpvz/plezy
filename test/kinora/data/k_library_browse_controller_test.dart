import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/data/k_library_browse_controller.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';

import '../../test_helpers/library_fake_client.dart';
import '../../test_helpers/media_items.dart';

List<MediaItem> _items(String p, int from, int n) => [for (var i = from; i < from + n; i++) testMediaItem(id: '$p$i')];

/// A source over one numbered library whose answers the test can hold, fail
/// and inspect.
class _Source {
  _Source(this.tag);

  final String tag;
  final int total = 150;
  final List<String> log = [];
  Completer<void>? gate;
  bool fail = false;
  List<MediaHub> hubs = [];

  Future<LibraryPage<MediaItem>> _page(String kind, int start, int size) async {
    log.add('$kind:$start:$size');
    if (gate != null) await gate!.future;
    if (fail) throw Exception('boom');
    final end = (start + size).clamp(0, total);
    return LibraryPage(items: _items('$tag$kind', start, end - start), totalCount: total, offset: start);
  }

  /// Sort hooks, when a test exercises them.
  Future<List<MediaSort>> Function()? sortOptions;
  Future<KLibrarySort?> Function()? savedSort;
  final saved = <KLibrarySort>[];

  KLibrarySource get source => KLibrarySource(
    loadSortOptions: sortOptions,
    loadSavedSort: savedSort,
    saveSort: savedSort == null ? null : (sort) async => saved.add(sort),
    clientFor: (_) => null,
    loadHubs: () async {
      log.add('hubs');
      if (gate != null) await gate!.future;
      if (fail) throw Exception('boom');
      return hubs;
    },
    loadPage: (start, size, sort) => _page('browse-${sort.name}', start, size),
    loadCollections: (start, size) => _page('collections', start, size),
  );
}

MediaHub _hub(String id, {String? type, int n = 1}) =>
    MediaHub(id: id, title: id, type: type ?? 'movie', items: _items(id, 0, n), size: n);

void main() {
  group('explore and collections paging', () {
    test('opening loads the first page once; loadMore appends contiguous pages', () async {
      final s = _Source('a');
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      c.ensureExplore();
      await pumpEventQueue();
      expect(s.log, ['browse-added:0:60']);
      c.loadMore(c.explore);
      await pumpEventQueue();
      c.loadMore(c.explore);
      await pumpEventQueue();
      c.loadMore(c.explore);
      await pumpEventQueue();
      expect(s.log, ['browse-added:0:60', 'browse-added:60:60', 'browse-added:120:60']);
      expect(c.explore.loadedItems.length, 150);
      expect(c.explore.hasMore, isFalse);
    });

    test('loadMore while a page is in flight asks nothing', () async {
      final s = _Source('a')..gate = Completer<void>();
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureCollections();
      for (var i = 0; i < 5; i++) {
        c.loadMore(c.collections);
      }
      s.gate!.complete();
      await pumpEventQueue();
      expect(s.log, ['collections:0:60']);
    });

    test('a failed page is not asked again until retry, and retry asks once', () async {
      final s = _Source('a')..fail = true;
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      for (var i = 0; i < 10; i++) {
        c.loadMore(c.explore);
        await pumpEventQueue();
      }
      expect(s.log, ['browse-added:0:60']);
      expect(c.explore.failed, isTrue);

      s.fail = false;
      c.retry(c.explore);
      await pumpEventQueue();
      expect(s.log, ['browse-added:0:60', 'browse-added:0:60']);
      expect(c.explore.loadedItems.length, 60);
      expect(c.explore.failed, isFalse);
    });

    test('re-opening a view whose first page failed asks again', () async {
      final s = _Source('a')..fail = true;
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureCollections();
      await pumpEventQueue();
      s.fail = false;
      c.ensureCollections();
      await pumpEventQueue();
      expect(c.collections.loadedItems.length, 60);
    });

    test('toggling the sort reloads Explorar from the first page with the new sort', () async {
      final s = _Source('a');
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      c.selectSort(KLibrarySort.title);
      expect(c.sort, KLibrarySort.title);
      expect(c.explore.loadedItems, isEmpty);
      c.ensureExplore();
      await pumpEventQueue();
      expect(s.log.last, 'browse-title:0:60');
      expect(c.explore.loadedItems[0]!.id, 'abrowse-title0');
    });

    test('the saved order is restored before the first page, and picks are saved', () async {
      final s = _Source('a')
        ..savedSort = (() async => const KLibrarySort('titleSort', descending: true))
        ..sortOptions = (() async => const [MediaSort(key: 'titleSort', title: 'Título', defaultDirection: 'asc')]);
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      expect(s.log.where((l) => l.startsWith('browse')), [
        'browse-titleSort:desc:0:60',
      ], reason: 'one request, in the saved order');
      expect(c.sortName, 'Título');
      c.selectSort(const KLibrarySort('titleSort'));
      expect(s.saved, [const KLibrarySort('titleSort')]);
      c.ensureExplore();
      await pumpEventQueue();
      expect(s.log.last, 'browse-titleSort:0:60');
    });

    test('a saved order the server does not offer falls back to recently added', () async {
      final s = _Source('a')
        ..savedSort = (() async => const KLibrarySort('gone'))
        ..sortOptions = (() async => const [MediaSort(key: 'addedAt', title: 'Fecha', defaultDirection: 'desc')]);
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      expect(c.sort, KLibrarySort.added);
      expect(s.log.where((l) => l.startsWith('browse')).last, 'browse-added:0:60');
      expect(c.explore.loadedItems, isNotEmpty);
    });

    test('a failing sort list offers today\'s two orders', () async {
      final s = _Source('a')..sortOptions = (() async => throw Exception('boom'));
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      expect(c.sortChoices.map((o) => o.key), ['addedAt', 'title']);
      expect(c.explore.loadedItems, isNotEmpty, reason: 'the grid does not wait for the list');
    });

    test('a profile switch forgets the order and reads the new profile\'s', () async {
      var profile = 0;
      final s = _Source('a')..savedSort = (() async => profile == 0 ? KLibrarySort.title : KLibrarySort.added);
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      expect(c.sort, KLibrarySort.title);
      profile = 1;
      c.reset();
      c.ensureExplore();
      await pumpEventQueue();
      expect(c.sort, KLibrarySort.added);
    });

    test('a page that lands after a sort change is dropped', () async {
      final s = _Source('a')..gate = Completer<void>();
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      c.selectSort(KLibrarySort.title);
      s.gate!.complete();
      await pumpEventQueue();
      expect(c.explore.loadedItems, isEmpty);
      expect(c.explore.hasLoaded, isFalse);
    });
  });

  group('scope', () {
    test('rebind drops what was loaded and answers still in flight', () async {
      final a = _Source('a')..gate = Completer<void>();
      final b = _Source('b');
      final c = KLibraryBrowseController(source: a.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      c.ensureHubs();
      await pumpEventQueue();
      c.rebind(b.source);
      a.gate!.complete();
      await pumpEventQueue();
      expect(c.explore.loadedItems, isEmpty, reason: 'the old scope answered late');
      expect(c.hubs, isNull);

      c.ensureExplore();
      await pumpEventQueue();
      expect(c.explore.loadedItems[0]!.id, 'bbrowse-added0');
      expect(b.log, ['browse-added:0:60']);
    });

    test('reset drops what was loaded and answers in flight but keeps the source', () async {
      final a = _Source('a')..gate = Completer<void>();
      final c = KLibraryBrowseController(source: a.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      await pumpEventQueue();
      c.reset();
      a.gate!.complete();
      await pumpEventQueue();
      expect(c.explore.loadedItems, isEmpty);
      c.ensureExplore();
      await pumpEventQueue();
      expect(c.explore.loadedItems, hasLength(60));
      expect(a.log, ['browse-added:0:60', 'browse-added:0:60']);
    });

    test('rebind clears a failure', () async {
      final a = _Source('a')..fail = true;
      final c = KLibraryBrowseController(source: a.source);
      addTearDown(c.dispose);
      c.ensureExplore();
      c.ensureHubs();
      await pumpEventQueue();
      expect(c.explore.failed, isTrue);
      expect(c.hubsFailed, isTrue);
      c.rebind(_Source('b').source);
      expect(c.explore.failed, isFalse);
      expect(c.hubsFailed, isFalse);
    });

    test('a hubs answer from the old scope never shows', () async {
      final a = _Source('a')
        ..gate = Completer<void>()
        ..hubs = [_hub('old')];
      final b = _Source('b')..hubs = [_hub('new')];
      final c = KLibraryBrowseController(source: a.source);
      addTearDown(c.dispose);
      c.ensureHubs();
      await pumpEventQueue();
      c.rebind(b.source);
      c.ensureHubs();
      await pumpEventQueue();
      a.gate!.complete();
      await pumpEventQueue();
      expect([for (final h in c.hubs!) h.id], ['new']);
    });
  });

  group('hubs', () {
    test('empty hubs are dropped and Continue Watching goes first', () async {
      final s = _Source('a')
        ..hubs = [
          _hub('recent'),
          MediaHub(id: 'empty', title: 'Empty', type: 'movie', items: const [], size: 0),
          MediaHub(
            id: 'home.continue',
            title: 'Continue',
            type: 'movie',
            items: _items('cw', 0, 2),
            size: 2,
            identifier: 'home.continue',
          ),
        ];
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureHubs();
      await pumpEventQueue();
      expect([for (final h in c.hubs!) h.id], ['home.continue', 'recent']);
    });

    test('one request while loading; failure is explicit; retry asks once', () async {
      final s = _Source('a')
        ..gate = Completer<void>()
        ..fail = true;
      final c = KLibraryBrowseController(source: s.source);
      addTearDown(c.dispose);
      c.ensureHubs();
      c.ensureHubs();
      expect(c.hubsLoading, isTrue);
      s.gate!.complete();
      await pumpEventQueue();
      expect(s.log, ['hubs']);
      expect(c.hubsFailed, isTrue);
      s.fail = false;
      s.hubs = [_hub('recent')];
      c.retryHubs();
      await pumpEventQueue();
      expect(s.log, ['hubs', 'hubs']);
      expect(c.hubsFailed, isFalse);
      expect(c.hubs, hasLength(1));
    });
  });

  group('requests and the hidden-library rule', () {
    MediaLibrary lib(String id, MediaKind kind) =>
        MediaLibrary(id: id, backend: MediaBackend.plex, title: id, kind: kind, serverId: 'srv');

    test('withoutHiddenLibraries drops hidden keys and filters by kind, keeping order', () {
      final all = [lib('1', MediaKind.movie), lib('2', MediaKind.show), lib('3', MediaKind.movie)];
      expect(
        [
          for (final l in withoutHiddenLibraries(all, {all[0].globalKey})) l.id,
        ],
        ['2', '3'],
      );
      expect(
        [
          for (final l in withoutHiddenLibraries(all, {all[2].globalKey}, kind: MediaKind.movie)) l.id,
        ],
        ['1'],
      );
      expect(withoutHiddenLibraries(all, {for (final l in all) l.globalKey}), isEmpty);
    });

    test('forLibrary asks the client for the library: browse sort, collections, hubs', () async {
      final client = FakeLibraryClient();
      final library = lib('1', MediaKind.movie);
      final source = KLibrarySource.forLibrary(library: library, clientOf: (_) => client);
      final page = await source.loadPage(0, 20, KLibrarySort.title);
      expect(page.items, hasLength(20));
      await source.loadCollections(20, 10);
      expect(await source.loadHubs(), hasLength(1));
      expect(client.requests, [(kind: 'browse', start: 0, size: 20), (kind: 'collections', start: 20, size: 10)]);
    });

    test('with no client (server offline) every request fails, so the view can offer Retry', () async {
      final library = lib('1', MediaKind.movie);
      final source = KLibrarySource.forLibrary(library: library, clientOf: (_) => null);
      await expectLater(source.loadPage(0, 20, KLibrarySort.added), throwsStateError);
      await expectLater(source.loadCollections(0, 20), throwsStateError);
    });

    test('with no client the hubs fail too, so an empty answer is not kept as good', () async {
      final source = KLibrarySource.forLibrary(library: lib('1', MediaKind.movie), clientOf: (_) => null);
      await expectLater(source.loadHubs(), throwsStateError);
    });

    test('the client is looked up at each request: a server that connects later is reached', () async {
      final client = FakeLibraryClient();
      MediaServerClient? current;
      final source = KLibrarySource.forLibrary(library: lib('1', MediaKind.movie), clientOf: (_) => current);
      await expectLater(source.loadPage(0, 20, KLibrarySort.added), throwsStateError);
      current = client;
      expect((await source.loadPage(0, 20, KLibrarySort.added)).items, hasLength(20));
    });
  });
}
