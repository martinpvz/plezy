import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/database/download_operations.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_part_timeline.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/scrub_preview_download.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/scrub_preview_loader.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/stored_scrub_preview.dart';

import '../test_helpers/bif_fixtures.dart';
import '../test_helpers/download_fixtures.dart';
import '../test_helpers/io_fakes.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

void main() {
  late Directory tempDir;
  late PathProviderPlatform previousPathProvider;
  late AppDatabase db;
  late DownloadStorageService storage;
  final item = testMediaItem(
    id: 'item-1',
    backend: MediaBackend.plex,
    kind: MediaKind.movie,
    serverId: ServerId('srv'),
    title: 'Movie',
  );
  final bif = buildBif([
    (timestamp: 0, bytes: [0xFF, 0xD8, 0x01, 0xFF, 0xD9]),
    (timestamp: 10, bytes: [0xFF, 0xD8, 0x02, 0xFF, 0xD9]),
  ]);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    DownloadStorageService.resetForTesting();
    tempDir = await Directory.systemTemp.createTemp('scrub_preview_loader_test_');
    previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProvider(tempDir);
    storage = DownloadStorageService.instance;
    await storage.initialize(await SettingsService.getInstance());
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    DownloadStorageService.resetForTesting();
    SettingsService.resetForTesting();
    PathProviderPlatform.instance = previousPathProvider;
    await tempDir.delete(recursive: true);
  });

  MediaSourceInfo mediaSource({String? sourceId = 'src-1', int? mediaIndex = 0, MediaPartTimeline? timeline}) =>
      MediaSourceInfo(
        videoUrl: '',
        audioTracks: const [],
        subtitleTracks: const [],
        chapters: const [],
        mediaSourceId: sourceId,
        mediaIndex: mediaIndex,
        partTimeline: timeline,
      );

  /// A completed download whose files are at `videoN.mkv`, with previews stored
  /// for the files in [stored].
  Future<void> seedDownload({
    int parts = 1,
    Set<int> stored = const {0},
    int status = 3,
    String sourceId = 'src-1',
  }) async {
    final key = item.globalKey;
    await db.insertDownload(
      serverId: ServerId('srv'),
      ratingKey: item.id,
      globalKey: key,
      type: 'movie',
      status: status,
      mediaSourceId: sourceId,
    );
    if (parts > 1) await db.resetDownloadParts(key, additionalPartCount: parts - 1);
    final paths = [for (var i = 0; i < parts; i++) p.join(tempDir.path, 'video$i.mkv')];
    await db.updateVideoFilePath(key, paths[0]);
    for (var i = 1; i < parts; i++) {
      await db.updateAdditionalPartPath(key, i, paths[i]);
    }
    for (final part in stored) {
      final dir = await storage.getPreviewsDirectory(
        paths[part],
        serverId: ServerId('srv'),
        ratingKey: item.id,
        partIndex: part,
      );
      await StoredScrubPreview.write(dir, FetchedScrubPreview.bif(bytes: bif));
    }
  }

  Future<ScrubPreviewSource?> load(MediaSourceInfo source, {MediaServerClient? client}) =>
      loadScrubPreviewSource(database: db, item: item, mediaSource: source, onlineClient: client, storage: storage);

  test('offline, the stored previews are read from the file', () async {
    await seedDownload();

    final source = await load(mediaSource());
    addTearDown(() => source?.dispose());

    expect(source, isA<LocalBifPreviewSource>());
    expect(source!.isAvailable, isTrue);
    expect((source.getFrame(const Duration(seconds: 12))! as BytesScrubFrame).bytes, [0xFF, 0xD8, 0x02, 0xFF, 0xD9]);
  });

  test('online, the stored previews still come first: the server is not asked', () async {
    await seedDownload();
    final client = _Client();

    final source = await load(mediaSource(), client: client);
    addTearDown(() => source?.dispose());

    expect(source, isA<LocalBifPreviewSource>());
    expect(client.created, 0);
  });

  test('without stored previews and with a reachable server, the online path stays', () async {
    await seedDownload(stored: const {});
    final client = _Client();

    final source = await load(mediaSource(), client: client);

    expect(source, same(client.source));
    expect(client.created, 1);
  });

  test('a server that has none (remembered) and is reachable is asked for its own', () async {
    await seedDownload(stored: const {});
    final dir = await storage.getPreviewsDirectory(
      p.join(tempDir.path, 'video0.mkv'),
      serverId: ServerId('srv'),
      ratingKey: item.id,
      partIndex: 0,
    );
    await StoredScrubPreview.writeNone(dir);
    final client = _Client();

    expect(await load(mediaSource(), client: client), same(client.source));
  });

  test('without stored previews and without a server there are none', () async {
    await seedDownload(stored: const {});

    expect(await load(mediaSource()), isNull);
  });

  test('an item that is not downloaded goes to the server', () async {
    final client = _Client();

    expect(await load(mediaSource(), client: client), same(client.source));
  });

  test('another version than the downloaded one is not given its previews', () async {
    await seedDownload();
    final client = _Client();

    final source = await load(mediaSource(sourceId: 'src-2', mediaIndex: 1), client: client);

    expect(source, same(client.source));
  });

  test('a download that is not complete has no previews to use', () async {
    await seedDownload(status: DownloadStatus.downloading.index);

    expect(await load(mediaSource()), isNull);
  });

  test('a stacked item: each file has its own, and a file without shows no frames', () async {
    await seedDownload(parts: 2, stored: const {1});
    final timeline = MediaPartTimeline.fromParts([
      const MediaPart(id: '10', durationMs: 60000),
      const MediaPart(id: '11', durationMs: 60000),
    ])!;

    final source = await load(mediaSource(timeline: timeline));
    addTearDown(() => source?.dispose());

    expect(source, isA<StackedScrubPreviewSource>());
    expect(source!.getFrame(const Duration(seconds: 10)), isNull, reason: 'file 1 has none');
    expect(source.getFrame(const Duration(seconds: 70)), isNotNull, reason: 'file 2 does: 10 s into it');
  });
}

class _Client implements MediaServerClient {
  final source = _FakeSource();
  var created = 0;

  @override
  Future<ScrubPreviewSource?> createScrubPreviewSource({
    required MediaItem item,
    required MediaSourceInfo mediaSource,
  }) async {
    created++;
    return source;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSource implements ScrubPreviewSource {
  @override
  bool get isAvailable => true;

  @override
  ScrubFrame? getFrame(Duration time) => null;

  @override
  void dispose() {}
}
