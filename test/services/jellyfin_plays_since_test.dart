import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';

const _views = [
  {'Id': 'lib-movies', 'Name': 'Movies', 'CollectionType': 'movies', 'Type': 'CollectionFolder'},
  {'Id': 'lib-kids', 'Name': 'Kids', 'CollectionType': 'movies', 'Type': 'CollectionFolder'},
  {'Id': 'lib-shows', 'Name': 'Shows', 'CollectionType': 'tvshows', 'Type': 'CollectionFolder'},
  {'Id': 'lib-music', 'Name': 'Music', 'CollectionType': 'music', 'Type': 'CollectionFolder'},
];

Map<String, dynamic> _played(String id, String type, String lastPlayed, {int plays = 1, String? seriesId}) => {
  'Id': id,
  'Type': type,
  'Name': id,
  'SeriesId': ?seriesId,
  'UserData': {'Played': true, 'PlayCount': plays, 'LastPlayedDate': lastPlayed},
};

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    JellyfinApiCache.initialize(db);
  });

  tearDown(() async {
    await db.close();
  });

  final since = DateTime.utc(2026, 11, 1);

  test('a hidden library cannot leak into the plays: one scoped request per visible library, rows stamped', () async {
    final captured = <Uri>[];
    final byParent = {
      'lib-movies': [_played('m1', 'Movie', '2026-12-01T10:00:00Z')],
      'lib-kids': [_played('k1', 'Movie', '2026-12-02T10:00:00Z')],
      'lib-shows': [_played('e1', 'Episode', '2026-12-03T10:00:00Z', seriesId: 's1')],
    };
    final client = testJellyfinClient(
      httpClient: MockClient((request) async {
        captured.add(request.url);
        if (request.url.path.endsWith('/Views')) return jsonResponse({'Items': _views});
        if (request.url.path == '/Items') {
          final parent = request.url.queryParameters['ParentId'];
          // An unscoped request is what lets a hidden library's titles through.
          if (parent == null) fail('Unscoped /Items: ${request.url}');
          return jsonResponse({'Items': byParent[parent] ?? const []});
        }
        fail('Unexpected request: ${request.url}');
      }),
    );
    addTearDown(client.close);

    final events = await client.fetchPlaysSince(since, excludedLibraryIds: {'lib-kids'});

    expect([for (final e in events) e.itemId], ['e1', 'm1'], reason: 'newest first, the hidden library left out');
    expect([for (final e in events) e.libraryId], ['lib-shows', 'lib-movies']);
    expect(events.first.seriesId, 's1');
    expect(captured.where((u) => u.queryParameters['ParentId'] == 'lib-kids'), isEmpty);
    expect(captured.where((u) => u.queryParameters['ParentId'] == 'lib-music'), isEmpty);
  });

  test('each title carries its PlayCount, so the ranking can use more than the last play', () async {
    final client = testJellyfinClient(
      httpClient: MockClient((request) async {
        if (request.url.path == '/Items') {
          return jsonResponse({
            'Items': [
              _played('m1', 'Movie', '2026-12-03T10:00:00Z'),
              _played('m2', 'Movie', '2026-12-02T10:00:00Z', plays: 6),
            ],
          });
        }
        fail('Unexpected request: ${request.url}');
      }),
    );
    addTearDown(client.close);

    final events = await client.fetchPlaysSince(since);

    expect({for (final e in events) e.itemId: e.plays}, {'m1': 1, 'm2': 6});
  });
}
