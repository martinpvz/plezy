import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/plex_api_cache.dart';

import '../test_helpers/media_items.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late DownloadManagerService manager;
  late DownloadProvider provider;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    PlexApiCache.initialize(db);
    JellyfinApiCache.initialize(db);
    manager = DownloadManagerService(
      database: db,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => null,
    )..recoveryFuture = Future<void>.value();
    provider = DownloadProvider.forTesting(downloadManager: manager, database: db);
    await provider.ensureInitialized();
    final episodes = [
      for (var i = 1; i <= 3; i++)
        testMediaItem(
          id: 'e$i',
          kind: MediaKind.episode,
          serverId: ServerId('srv'),
          index: i,
          parentIndex: 1,
          parentId: 's1',
          grandparentId: 'show',
          grandparentTitle: 'Reino',
        ),
    ];
    provider.debugSeedState(
      downloads: {
        'srv:e1': const DownloadProgress(
          globalKey: 'srv:e1',
          status: DownloadStatus.completed,
          downloadedBytes: 10,
          totalBytes: 10,
        ),
        'srv:e2': const DownloadProgress(globalKey: 'srv:e2', status: DownloadStatus.downloading, totalBytes: 1000000),
        'srv:e3': const DownloadProgress(globalKey: 'srv:e3', status: DownloadStatus.queued),
      },
      metadata: {for (final e in episodes) 'srv:${e.id}': e},
      ownedDownloadKeys: const {'srv:e1', 'srv:e2', 'srv:e3'},
    );
  });

  tearDown(() async {
    provider.dispose();
    manager.dispose();
    await db.close();
  });

  Future<void> emit(int bytes, {DownloadStatus status = DownloadStatus.downloading}) async {
    manager.debugEmitProgress(
      DownloadProgress(
        globalKey: 'srv:e2',
        status: status,
        progress: bytes ~/ 10000,
        downloadedBytes: bytes,
        totalBytes: 1000000,
      ),
    );
    await Future<void>.delayed(Duration.zero);
  }

  test('every progress event still notifies exactly once, as before', () async {
    var notifications = 0;
    provider.addListener(() => notifications++);
    await emit(100000);
    await emit(200000);
    await emit(300000);
    expect(notifications, 3);
  });

  test('structureVersion moves on a status change but not on plain progress', () async {
    await emit(100000);
    final version = provider.structureVersion;
    await emit(200000);
    await emit(300000);
    expect(provider.structureVersion, version, reason: 'bytes moved, the list did not');
    await emit(300000, status: DownloadStatus.paused);
    expect(provider.structureVersion, isNot(version));
  });

  test('the grouped list is cached until the structure changes', () async {
    final first = provider.downloadGroups;
    expect(first.single.leafKeys, ['srv:e1', 'srv:e2', 'srv:e3']);
    await emit(100000);
    await emit(200000);
    expect(identical(provider.downloadGroups, first), isTrue);
    await emit(200000, status: DownloadStatus.paused);
    expect(identical(provider.downloadGroups, first), isFalse);
  });

  test('summaryFor follows progress without any list rebuild', () async {
    final group = provider.downloadGroups.single;
    await emit(100000);
    final a = provider.summaryFor(group);
    await emit(600000);
    final b = provider.summaryFor(group);
    expect(a.itemsDone, 1);
    expect(a.itemsTotal, 3);
    expect(b.bytesOnDisk, greaterThan(a.bytesOnDisk));
    expect(b.fraction, greaterThan(a.fraction));
  });

  test('bytesOnDisk adds finished downloads in full and running ones as far as they got', () async {
    await emit(400000);
    expect(provider.bytesOnDisk, 10 + 400000);
  });

  test('progressFor is O(1) and null for downloads the profile does not own', () {
    expect(provider.progressFor('srv:e2')?.status, DownloadStatus.downloading);
    expect(provider.progressFor('other:1'), isNull);
  });
}
