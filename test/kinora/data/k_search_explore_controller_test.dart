import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/data/k_search_explore_controller.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';

import '../../test_helpers/search_fake_client.dart';

MediaLibrary _lib(String id, String server, {MediaKind kind = MediaKind.movie}) =>
    MediaLibrary(id: id, backend: MediaBackend.plex, title: 'Lib $id', kind: kind, serverId: server);

void main() {
  group('recents', () {
    test('newest first, case-insensitive, capped', () {
      final c = KSearchExploreController(maxRecents: 3);
      addTearDown(c.dispose);
      for (final q in ['uno', 'dos', 'tres', 'DOS', ' cuatro ']) {
        c.remember(q);
      }
      expect(c.recents, ['cuatro', 'DOS', 'tres']);
      c.remember('  ');
      expect(c.recents, hasLength(3));
    });

    test('clearing notifies once, and only when there is something to clear', () {
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      var notified = 0;
      c.addListener(() => notified++);
      c.clearRecents();
      expect(notified, 0);
      c.remember('uno');
      c.clearRecents();
      expect(c.recents, isEmpty);
      expect(notified, 2);
    });
  });

  group('genres', () {
    late FakeSearchClient a;
    late FakeSearchClient b;
    setUp(() {
      a = FakeSearchClient(serverId: 'a');
      b = FakeSearchClient(serverId: 'b');
      a.genres['1'] = const [LibraryGenre(title: 'Drama', filterValue: 'd1')];
      a.genres['2'] = const [
        LibraryGenre(title: 'drama', filterValue: 'd2'),
        LibraryGenre(title: 'Comedia', filterValue: 'c'),
      ];
      b.genres['1'] = const [LibraryGenre(title: 'Drama', filterValue: 'd3')];
    });

    MediaServerClient? clientOf(MediaLibrary l) => l.serverId == 'a' ? a : b;
    final libraries = [_lib('1', 'a'), _lib('2', 'a', kind: MediaKind.show), _lib('1', 'b')];

    test('loads once per library set and merges same-name genres over every library', () async {
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      var notified = 0;
      c.addListener(() => notified++);
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      await pumpEventQueue();
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      await pumpEventQueue();
      expect([for (final g in c.genres!) g.genre.title], ['Drama', 'Comedia']);
      expect(c.genres!.first.sources, hasLength(3));
      expect([...a.genreLibraries, ...b.genreLibraries]..sort(), ['1', '1', '2']);
      expect(notified, 1);
    });

    test('a hidden library is never asked; hiding one reloads', () async {
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: {libraries[1].globalKey}, clientFor: clientOf);
      await pumpEventQueue();
      expect(a.genreLibraries, ['1']);
      expect([for (final g in c.genres!) g.genre.title], ['Drama']);
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      await pumpEventQueue();
      expect([for (final g in c.genres!) g.genre.title], ['Drama', 'Comedia']);
    });

    test('a failing library costs only its own genres, and nothing asks again by itself', () async {
      a.genresDown.add('2');
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      for (var i = 0; i < 3; i++) {
        c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
        await pumpEventQueue();
      }
      expect([for (final g in c.genres!) g.genre.title], ['Drama']);
      expect(a.genreLibraries, ['1', '2']);
      a.genresDown.clear();
      c.reload();
      c.reload();
      await pumpEventQueue();
      expect([for (final g in c.genres!) g.genre.title], ['Drama', 'Comedia']);
      expect(a.genreLibraries, hasLength(4), reason: 'one reload, one more ask per library');
    });

    test('a server that comes online after the libraries loads its genres', () async {
      var bOnline = false;
      MediaServerClient? lazy(MediaLibrary l) => l.serverId == 'a' ? a : (bOnline ? b : null);
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: lazy);
      await pumpEventQueue();
      expect(c.genres!.first.sources, hasLength(2));
      bOnline = true;
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: lazy);
      await pumpEventQueue();
      expect(c.genres!.first.sources, hasLength(3));
      expect(b.genreLibraries, ['1']);
    });

    test('reset drops a load still in flight and forgets genres and recents', () async {
      a.genresGate = Completer<void>();
      final c = KSearchExploreController();
      addTearDown(c.dispose);
      c.remember('uno');
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      c.reset();
      a.genresGate!.complete();
      await pumpEventQueue();
      expect(c.genres, isNull, reason: 'the old profile\'s answer must not show');
      expect(c.recents, isEmpty);
      // The next ensure loads afresh, for the same library set.
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      await pumpEventQueue();
      expect(c.genres, isNotEmpty);
    });

    test('disposed with a load in flight: nothing throws', () async {
      a.genresGate = Completer<void>();
      final c = KSearchExploreController();
      c.ensureGenres(libraries: libraries, hiddenLibraryKeys: const {}, clientFor: clientOf);
      c.dispose();
      a.genresGate!.complete();
      await pumpEventQueue();
    });
  });
}
