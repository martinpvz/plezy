import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/exceptions/media_server_exceptions.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/plex_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/bif_fixtures.dart';
import '../test_helpers/http_fixtures.dart';
import '../test_helpers/media_items.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    PlexApiCache.initialize(db);
    JellyfinApiCache.initialize(db);
  });
  tearDown(() => db.close());

  final bif = buildBif([
    (timestamp: 0, bytes: [0xFF, 0xD8, 0x01, 0xFF, 0xD9]),
    (timestamp: 10, bytes: [0xFF, 0xD8, 0x02, 0xFF, 0xD9]),
  ]);

  group('Plex', () {
    Map<String, Object?> metadata({required List<int> parts}) => {
      'MediaContainer': {
        'Metadata': [
          {
            'ratingKey': '42',
            'type': 'movie',
            'Media': [
              {
                'id': 7,
                'aspectRatio': 1.78,
                'Part': [
                  for (final id in parts) {'id': id, 'key': '/library/parts/$id/file.mkv', 'duration': 600000},
                ],
              },
            ],
          },
        ],
      },
    };

    final item = testMediaItem(id: '42', backend: MediaBackend.plex, kind: MediaKind.movie, serverId: 'server-id');

    test('fetches the BIF of the part, one request per file of a stacked version', () async {
      final requested = <String>[];
      final client = testPlexClient(
        serverId: ServerId('server-id'),
        handler: (request) async {
          if (request.url.path.startsWith('/library/parts/')) {
            requested.add(request.url.path);
            return http.Response.bytes(bif, 200);
          }
          return jsonResponse(metadata(parts: [10, 11]));
        },
      );
      addTearDown(client.close);

      final first = await client.fetchScrubPreviewForDownload(item: item);
      final second = await client.fetchScrubPreviewForDownload(item: item, partIndex: 1);
      final third = await client.fetchScrubPreviewForDownload(item: item, partIndex: 2);

      expect(first?.bif, bif);
      expect(second?.bif, bif);
      expect(third, isNull, reason: 'the version has no third file');
      expect(requested, ['/library/parts/10/indexes/sd', '/library/parts/11/indexes/sd']);
    });

    test('a server without the index answers null; a server error is thrown', () async {
      var status = 404;
      final client = testPlexClient(
        serverId: ServerId('server-id'),
        handler: (request) async {
          if (request.url.path.startsWith('/library/parts/')) return http.Response('', status);
          return jsonResponse(metadata(parts: [10]));
        },
      );
      addTearDown(client.close);

      expect(await client.fetchScrubPreviewForDownload(item: item), isNull);

      status = 500;
      await expectLater(client.fetchScrubPreviewForDownload(item: item), throwsA(isA<MediaServerHttpException>()));
    });

    test('a header-only BIF is no previews', () async {
      final client = testPlexClient(
        serverId: ServerId('server-id'),
        handler: (request) async => request.url.path.startsWith('/library/parts/')
            ? http.Response.bytes(buildBif(const []), 200)
            : jsonResponse(metadata(parts: [10])),
      );
      addTearDown(client.close);

      expect(await client.fetchScrubPreviewForDownload(item: item), isNull);
    });
  });

  group('Emby', () {
    final item = testMediaItem(id: 'item-1', backend: MediaBackend.emby, kind: MediaKind.movie, serverId: 'srv');

    Future<http.Response> Function(http.Request) handler(http.Response Function(http.Request) bifAnswer) {
      return (request) async {
        if (request.url.path == '/Videos/item-1/index.bif') return bifAnswer(request);
        if (request.url.path.endsWith('/Items/item-1')) {
          return jsonResponse({
            'Id': 'item-1',
            'Type': 'Movie',
            'Name': 'Movie',
            'MediaSources': [
              {
                'Id': 'src-1',
                'Container': 'mkv',
                'MediaStreams': [
                  {'Type': 'Video', 'Index': 0, 'Width': 1920, 'Height': 1080},
                ],
              },
            ],
          });
        }
        return http.Response('{}', 404);
      };
    }

    test('keeps the 320 px BIF', () async {
      late Uri sent;
      final client = testEmbyClient(
        handler: handler((request) {
          sent = request.url;
          return http.Response.bytes(bif, 200);
        }),
      );
      addTearDown(client.close);

      final fetched = await client.fetchScrubPreviewForDownload(item: item);

      expect(fetched?.bif, bif);
      expect(sent.queryParameters, {'Width': '320'});
    });

    test('a header-only BIF and a 404 are no previews, a 500 is an error', () async {
      var answer = http.Response.bytes(buildBif(const []), 200);
      final client = testEmbyClient(handler: handler((_) => answer));
      addTearDown(client.close);

      expect(await client.fetchScrubPreviewForDownload(item: item), isNull);
      answer = http.Response('', 404);
      expect(await client.fetchScrubPreviewForDownload(item: item), isNull);
      answer = http.Response('', 500);
      await expectLater(client.fetchScrubPreviewForDownload(item: item), throwsA(isA<MediaServerHttpException>()));
    });
  });

  group('Jellyfin', () {
    final item = testMediaItem(id: 'item-1', backend: MediaBackend.jellyfin, kind: MediaKind.movie, serverId: 'srv');

    Map<String, Object?> trickplay(Map<int, int> thumbnailsByWidth) => {
      'src-1': {
        for (final entry in thumbnailsByWidth.entries)
          '${entry.key}': {
            'Width': entry.key,
            'Height': entry.key * 9 ~/ 16,
            'TileWidth': 10,
            'TileHeight': 10,
            'ThumbnailCount': entry.value,
            'Interval': 10000,
            'Bandwidth': 1,
          },
      },
    };

    Future<http.Response> Function(http.Request) handler({
      required Map<String, Object?>? manifest,
      List<String>? sheetRequests,
      int sheetStatus = 200,
    }) {
      return (request) async {
        if (request.url.path.endsWith('/Items/item-1')) {
          return jsonResponse({
            'Id': 'item-1',
            'Type': 'Movie',
            'Name': 'Movie',
            'MediaSources': [
              {'Id': 'src-1', 'Container': 'mkv', 'MediaStreams': []},
            ],
            'Trickplay': ?manifest,
          });
        }
        if (request.url.path.contains('/Trickplay/')) {
          sheetRequests?.add(request.url.path);
          return http.Response.bytes(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]), sheetStatus);
        }
        return http.Response('{}', 404);
      };
    }

    test('keeps the sheets of the width nearest 320 from above, with the numbers to read them', () async {
      final requests = <String>[];
      final client = testJellyfinClient(
        handler: handler(manifest: trickplay({160: 250, 320: 250, 640: 250}), sheetRequests: requests),
      );
      addTearDown(client.close);

      final fetched = await client.fetchScrubPreviewForDownload(item: item);

      expect(fetched, isNotNull);
      expect(fetched!.trickplay!.width, 320);
      expect(fetched.trickplay!.thumbnailCount, 250);
      expect(fetched.trickplay!.interval, 10000);
      expect(fetched.sheets, hasLength(3), reason: '250 thumbnails at 100 per sheet');
      expect(requests, [
        '/Videos/item-1/Trickplay/320/0.jpg',
        '/Videos/item-1/Trickplay/320/1.jpg',
        '/Videos/item-1/Trickplay/320/2.jpg',
      ]);
    });

    test('takes the largest width when none reaches 320', () async {
      final client = testJellyfinClient(handler: handler(manifest: trickplay({160: 100, 240: 100})));
      addTearDown(client.close);

      expect((await client.fetchScrubPreviewForDownload(item: item))!.trickplay!.width, 240);
    });

    test('an item without a trickplay manifest has no previews', () async {
      final client = testJellyfinClient(handler: handler(manifest: null));
      addTearDown(client.close);

      expect(await client.fetchScrubPreviewForDownload(item: item), isNull);
    });

    test('a failing sheet fails the fetch instead of keeping a part of it', () async {
      final client = testJellyfinClient(handler: handler(manifest: trickplay({320: 250}), sheetStatus: 500));
      addTearDown(client.close);

      await expectLater(client.fetchScrubPreviewForDownload(item: item), throwsA(isA<MediaServerHttpException>()));
    });

    test('a second file is none: a version has one file', () async {
      final client = testJellyfinClient(handler: handler(manifest: trickplay({320: 100})));
      addTearDown(client.close);

      expect(await client.fetchScrubPreviewForDownload(item: item, partIndex: 1), isNull);
    });
  });
}
