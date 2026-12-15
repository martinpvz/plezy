import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/search/explore_genres.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/utils/media_server_http_client.dart';

import '../../test_helpers/media_items.dart';

class _Client implements MediaServerClient {
  _Client(this.server, this.genres, this.log);
  final String server;
  final Map<String, List<LibraryGenre>> genres;
  final _Log log;

  @override
  ServerId get serverId => ServerId(server);

  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async {
    log.start('$server/$libraryId');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    log.end();
    return genres[libraryId] ?? const [];
  }

  /// Titles per library id (a library's whole list).
  final Map<String, List<MediaItem>> titles = {};
  final pageCalls = <String>[];

  /// Per library id: a total count larger than what the library holds.
  final Map<String, int> claimedTotal = {};

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    pageCalls.add('$server/$libraryId@${query.offset}x${query.limit}:${query.filters.single.values.single}');
    final all = titles[libraryId] ?? const <MediaItem>[];
    final from = query.offset.clamp(0, all.length);
    final to = (from + query.limit).clamp(0, all.length);
    return LibraryPage(
      items: all.sublist(from, to),
      totalCount: claimedTotal[libraryId] ?? all.length,
      offset: query.offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Log {
  final queried = <String>[];
  int running = 0;
  int maxRunning = 0;

  void start(String key) {
    queried.add(key);
    maxRunning = running + 1 > maxRunning ? running + 1 : maxRunning;
    running++;
  }

  void end() => running--;
}

MediaLibrary _lib(String id, MediaKind kind, String server, {bool hidden = false, bool shared = false}) => MediaLibrary(
  id: id,
  backend: MediaBackend.plex,
  title: 'Lib $server/$id',
  kind: kind,
  serverId: server,
  hidden: hidden,
  isShared: shared,
);

void main() {
  test('queries every eligible library across servers, skipping hidden and shared ones', () async {
    final log = _Log();
    final clientA = _Client('A', {
      'm1': [const LibraryGenre(title: 'Action', filterValue: '1')],
      's1': [const LibraryGenre(title: 'Action', filterValue: '9')],
    }, log);
    final clientB = _Client('B', {
      'm2': [const LibraryGenre(title: 'Drama', filterValue: 'Drama')],
    }, log);
    final libraries = [
      _lib('m1', MediaKind.movie, 'A'),
      _lib('m2', MediaKind.movie, 'B'),
      _lib('s1', MediaKind.show, 'A'),
      _lib('mh', MediaKind.movie, 'A', hidden: true),
      _lib('mk', MediaKind.movie, 'B'),
      _lib('ms', MediaKind.movie, 'B', shared: true),
      _lib('mu', MediaKind.artist, 'A'),
    ];
    await loadExploreGenres(
      libraries: libraries,
      hiddenLibraryKeys: {libraries[4].globalKey},
      clientFor: (library) => library.serverId == 'A' ? clientA : clientB,
    );
    expect(log.queried.toSet(), {'A/m1', 'B/m2', 'A/s1'});
  });

  test('merges genres with the same name into one entry over every library, capped concurrency', () async {
    final log = _Log();
    final clientA = _Client('A', {
      'm1': [
        const LibraryGenre(title: 'Action', filterValue: '1'),
        const LibraryGenre(title: 'Comedy', filterValue: '2'),
      ],
      's1': [const LibraryGenre(title: 'action', filterValue: 'Action', artPath: '/art')],
    }, log);
    final clientB = _Client('B', {
      'm2': [const LibraryGenre(title: 'Action ', filterValue: '7')],
    }, log);
    final libraries = [
      _lib('m1', MediaKind.movie, 'A'),
      _lib('m2', MediaKind.movie, 'B'),
      _lib('m3', MediaKind.movie, 'B'),
      _lib('m4', MediaKind.movie, 'B'),
      _lib('m5', MediaKind.movie, 'B'),
      _lib('s1', MediaKind.show, 'A'),
    ];
    final entries = await loadExploreGenres(
      libraries: libraries,
      hiddenLibraryKeys: const {},
      clientFor: (library) => library.serverId == 'A' ? clientA : clientB,
      concurrency: 2,
    );
    expect(log.maxRunning, lessThanOrEqualTo(2));
    expect(log.queried.length, 6);
    expect([for (final e in entries) e.genre.title], ['Action', 'Comedy']);
    final action = entries.first;
    expect(
      [for (final s in action.sources) '${s.library.serverId}/${s.library.id}:${s.genre.filterValue}'],
      ['A/m1:1', 'B/m2:7', 'A/s1:Action'],
    );
    expect(action.genre.artPath, '/art', reason: 'artwork from the first source that has some');
    expect(entries.last.sources, hasLength(1));
  });

  test('the pager browses the titles of every library of a merged genre', () async {
    final log = _Log();
    final clientA = _Client('A', {}, log)
      ..titles['m1'] = [for (var i = 0; i < 5; i++) testMediaItem(id: 'a$i', title: 'A $i', serverId: 'A')];
    final clientB = _Client('B', {}, log)
      ..titles['m2'] = [for (var i = 0; i < 4; i++) testMediaItem(id: 'b$i', title: 'B $i', serverId: 'B')];
    final entry = KExploreGenre(
      sources: [
        KExploreGenreSource(
          library: _lib('m1', MediaKind.movie, 'A'),
          genre: const LibraryGenre(title: 'Action', filterValue: '1'),
          client: clientA,
        ),
        KExploreGenreSource(
          library: _lib('m2', MediaKind.movie, 'B'),
          genre: const LibraryGenre(title: 'Action', filterValue: '7'),
          client: clientB,
        ),
      ],
    );
    final pager = KGenrePager(entry);
    final first = await pager.loadPage(0, 3);
    expect([for (final i in first.items) i.id], ['a0', 'a1', 'a2']);
    final second = await pager.loadPage(3, 3);
    expect([for (final i in second.items) i.id], ['a3', 'a4', 'b0'], reason: 'the page spans both libraries');
    expect(clientB.pageCalls, ['B/m2@0x1:7'], reason: 'the second library is asked only when reached');
    final third = await pager.loadPage(6, 3);
    expect([for (final i in third.items) i.id], ['b1', 'b2', 'b3']);
    expect(third.totalCount, 9);
    expect((await pager.loadPage(9, 3)).items, isEmpty);
    expect(clientA.pageCalls.every((c) => c.endsWith(':1')), isTrue, reason: 'each library gets its own genre value');
  });

  test('the pager does not repeat titles when a library holds fewer than its count', () async {
    final log = _Log();
    final clientA = _Client('A', {}, log)
      ..titles['m1'] = [for (var i = 0; i < 3; i++) testMediaItem(id: 'a$i', title: 'A $i', serverId: 'A')]
      ..claimedTotal['m1'] = 5;
    final clientB = _Client('B', {}, log)
      ..titles['m2'] = [for (var i = 0; i < 4; i++) testMediaItem(id: 'b$i', title: 'B $i', serverId: 'B')];
    final entry = KExploreGenre(
      sources: [
        KExploreGenreSource(
          library: _lib('m1', MediaKind.movie, 'A'),
          genre: const LibraryGenre(title: 'Action', filterValue: '1'),
          client: clientA,
        ),
        KExploreGenreSource(
          library: _lib('m2', MediaKind.movie, 'B'),
          genre: const LibraryGenre(title: 'Action', filterValue: '7'),
          client: clientB,
        ),
      ],
    );
    final pager = KGenrePager(entry);
    final first = await pager.loadPage(0, 4);
    expect([for (final i in first.items) i.id], ['a0', 'a1', 'a2', 'b0']);
    final second = await pager.loadPage(4, 4);
    expect([for (final i in second.items) i.id], ['b1', 'b2', 'b3']);
  });
}
