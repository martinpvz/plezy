import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/plex_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: const {'content-type': 'application/json'});

void main() {
  final now = DateTime.utc(2026, 12, 8);
  final since = now.subtract(const Duration(days: 30));
  int at(int daysAgo) => now.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch ~/ 1000;

  group('Plex fetchPlaysSince', () {
    late AppDatabase db;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
    });
    tearDown(() => db.close());

    test('reads the play history newest first, keeps movies and episodes, stops at the window', () async {
      final requests = <Uri>[];
      final client = testPlexClient(
        handler: (request) async {
          requests.add(request.url);
          return _json({
            'MediaContainer': {
              'Metadata': [
                {'ratingKey': '10', 'type': 'movie', 'viewedAt': at(1), 'librarySectionID': 1, 'accountID': 5},
                {
                  'ratingKey': '22',
                  'type': 'episode',
                  'grandparentKey': '/library/metadata/77',
                  'viewedAt': at(2),
                  'librarySectionID': 2,
                },
                {
                  'ratingKey': '21',
                  'type': 'episode',
                  'grandparentRatingKey': '20',
                  'viewedAt': at(2),
                  'librarySectionID': 2,
                },
                {'ratingKey': '30', 'type': 'track', 'viewedAt': at(3), 'librarySectionID': 3},
                {'ratingKey': '11', 'type': 'movie', 'viewedAt': at(4), 'librarySectionID': 9},
                {'ratingKey': '12', 'type': 'movie', 'viewedAt': at(45), 'librarySectionID': 1},
                {'ratingKey': '13', 'type': 'movie', 'viewedAt': at(1), 'librarySectionID': 1},
              ],
            },
          });
        },
      );
      addTearDown(client.close);

      final events = await client.fetchPlaysSince(since, excludedLibraryIds: {'9'});

      expect([for (final e in events) e.itemId], ['10', '22', '21']);
      expect(events[0].accountId, '5');
      expect(events[1].seriesId, '77', reason: 'falls back to the last segment of grandparentKey');
      expect(events[2].seriesId, '20');
      expect(events[2].kind, MediaKind.episode);
      expect(events[0].seriesId, isNull);
      final history = requests.firstWhere((uri) => uri.path == '/status/sessions/history/all');
      expect(history.queryParameters['sort'], 'viewedAt:desc');
      expect(history.queryParameters['viewedAt>>'], '${since.millisecondsSinceEpoch ~/ 1000}');
    });

    test('pages at most maxRows rows', () async {
      var pages = 0;
      final client = testPlexClient(
        handler: (request) async {
          pages++;
          return _json({
            'MediaContainer': {
              'Metadata': [
                for (var i = 0; i < 200; i++) {'ratingKey': '$i', 'type': 'movie', 'viewedAt': at(1)},
              ],
            },
          });
        },
      );
      addTearDown(client.close);

      final events = await client.fetchPlaysSince(since, maxRows: 400);
      expect(events, hasLength(400));
      expect(pages, 2);
    });
  });

  group('Jellyfin fetchPlaysSince', () {
    Map<String, dynamic> row(String id, String type, int daysAgo, {String? seriesId}) => {
      'Id': id,
      'Name': 'Item $id',
      'Type': type,
      'SeriesId': ?seriesId,
      'UserData': {
        'Played': true,
        'PlayCount': 1,
        'LastPlayedDate': DateTime.fromMillisecondsSinceEpoch(at(daysAgo) * 1000, isUtc: true).toIso8601String(),
      },
    };

    test(
      'lists played episodes (with their series) and movies, stopping at the first one outside the window',
      () async {
        final requests = <Uri>[];
        final client = testJellyfinClient(
          handler: (request) async {
            requests.add(request.url);
            return _json({
              'Items': [
                row('e1', 'Episode', 1, seriesId: 'show1'),
                row('m1', 'Movie', 2),
                row('e2', 'Episode', 3, seriesId: 'show1'),
                row('old', 'Movie', 50),
                row('older', 'Movie', 60),
              ],
            });
          },
        );
        addTearDown(client.close);

        final events = await client.fetchPlaysSince(since);

        expect([for (final e in events) e.itemId], ['e1', 'm1', 'e2']);
        expect([for (final e in events) e.seriesId], ['show1', null, 'show1']);
        expect(events.first.kind, MediaKind.episode);
        final query = requests.firstWhere((uri) => uri.path.endsWith('/Items')).queryParameters;
        expect(query['IncludeItemTypes'], 'Episode,Movie');
        expect(query['Filters'], 'IsPlayed');
        expect(query['SortBy'], 'DatePlayed');
        expect(query['SortOrder'], 'Descending');
        expect(requests.where((uri) => uri.path.endsWith('/Items')), hasLength(1));
      },
    );

    test('fetchItemsByIds asks for the ids in one request', () async {
      final requests = <Uri>[];
      final client = testJellyfinClient(
        handler: (request) async {
          requests.add(request.url);
          return _json({
            'Items': [
              {'Id': 'show1', 'Name': 'Show', 'Type': 'Series'},
              {'Id': 'm1', 'Name': 'Movie', 'Type': 'Movie'},
            ],
          });
        },
      );
      addTearDown(client.close);

      final items = await client.fetchItemsByIds(['show1', 'm1']);
      expect([for (final item in items) item.id], ['show1', 'm1']);
      expect(requests.single.queryParameters['Ids'], 'show1,m1');
    });
  });
}
