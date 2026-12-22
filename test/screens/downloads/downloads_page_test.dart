import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/offline_mode_provider.dart';
import 'package:plezy/screens/downloads/downloads_page.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';

class _Offline extends OfflineModeProvider {
  _Offline(super.manager);
  @override
  bool get isOffline => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late DownloadManagerService manager;
  late DownloadProvider provider;
  final sid = ServerId('srv');

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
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
  });

  tearDown(() async {
    provider.dispose();
    manager.dispose();
    await db.close();
  });

  DownloadsActions actions({void Function(List<String>)? retry}) => DownloadsActions(
    view: (_) {},
    play: (_) {},
    pause: (_) {},
    resume: (_) {},
    retry: retry ?? (_) {},
    delete: (_) {},
    openSyncRules: () {},
  );

  Future<void> pump(
    WidgetTester tester, {
    bool offline = false,
    void Function(List<String>)? retry,
    Future<int?> Function()? freeBytes,
    EdgeInsets notch = EdgeInsets.zero,
  }) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DownloadProvider>.value(value: provider),
          if (offline) ChangeNotifierProvider<OfflineModeProvider>(create: (_) => _Offline(MultiServerManager())),
        ],
        child: MaterialApp(
          theme: monoTheme(MonoPalette.kinora),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: notch, viewPadding: notch),
            child: child!,
          ),
          home: KDownloadsPage(
            actions: actions(retry: retry),
            freeBytes: freeBytes ?? () async => null,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  void seedSeries() {
    final eps = [
      for (var i = 1; i <= 4; i++)
        testMediaItem(
          id: 'e$i',
          kind: MediaKind.episode,
          serverId: sid,
          title: 'Ep $i',
          index: i,
          parentIndex: 1,
          parentId: 's1',
          grandparentId: 'show',
          grandparentTitle: 'Lost Realm',
        ),
    ];
    provider.debugSeedState(
      downloads: {
        'srv:e1': const DownloadProgress(
          globalKey: 'srv:e1',
          status: DownloadStatus.completed,
          downloadedBytes: 1000,
          totalBytes: 1000,
        ),
        'srv:e2': const DownloadProgress(
          globalKey: 'srv:e2',
          status: DownloadStatus.completed,
          downloadedBytes: 1000,
          totalBytes: 1000,
        ),
        'srv:e3': const DownloadProgress(
          globalKey: 'srv:e3',
          status: DownloadStatus.downloading,
          downloadedBytes: 500,
          totalBytes: 1000,
        ),
        'srv:e4': const DownloadProgress(globalKey: 'srv:e4', status: DownloadStatus.queued),
      },
      metadata: {for (final e in eps) 'srv:${e.id}': e},
      ownedDownloadKeys: const {'srv:e1', 'srv:e2', 'srv:e3', 'srv:e4'},
    );
  }

  testWidgets('opens with nothing downloaded, no server and no connectivity provider', (tester) async {
    await pump(tester);
    expect(find.text('Downloads'), findsWidgets);
    expect(find.text('No downloads yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a series row says episodes done of all, and its state', (tester) async {
    seedSeries();
    await pump(tester);
    expect(find.text('Lost Realm'), findsOneWidget);
    expect(find.textContaining('2 of 4 episodes'), findsOneWidget);
    expect(find.text('Downloading'), findsOneWidget);
    // Chips: only the kinds that have content.
    expect(find.text('Series'), findsOneWidget);
    expect(find.text('Movies'), findsNothing);
    expect(find.text('Music'), findsNothing);
  });

  testWidgets('offline, a running download waits for a connection', (tester) async {
    seedSeries();
    await pump(tester, offline: true);
    expect(find.text('Waiting for connection'), findsOneWidget);
  });

  testWidgets('a failed download says so and retries only its failed episodes', (tester) async {
    seedSeries();
    provider.debugSeedState(
      downloads: {'srv:e3': const DownloadProgress(globalKey: 'srv:e3', status: DownloadStatus.failed)},
    );
    // Nothing is running any more: the failed episode decides the state.
    provider.debugSeedState(
      downloads: {
        'srv:e4': const DownloadProgress(
          globalKey: 'srv:e4',
          status: DownloadStatus.completed,
          downloadedBytes: 10,
          totalBytes: 10,
        ),
      },
    );
    List<String>? retried;
    await pump(tester, retry: (keys) => retried = keys);
    expect(find.text("Couldn't download"), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(retried, ['srv:e3']);
  });

  testWidgets('progress events rebuild the row, not the page', (tester) async {
    seedSeries();
    await pump(tester);
    var pageRebuilds = 0;
    var rowRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is KDownloadsPage) pageRebuilds++;
      if (element.widget is DownloadRow) rowRebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (var i = 1; i <= 5; i++) {
      manager.debugEmitProgress(
        DownloadProgress(
          globalKey: 'srv:e3',
          status: DownloadStatus.downloading,
          progress: 50 + i * 5,
          downloadedBytes: 500 + i * 100,
          totalBytes: 1000,
        ),
      );
      await tester.pump();
    }
    expect(pageRebuilds, 0);
    expect(rowRebuilds, greaterThan(0));
  });

  testWidgets('the more button keeps its focus while the download runs', (tester) async {
    seedSeries();
    await pump(tester);
    final more = find.descendant(of: find.byType(DownloadRow), matching: find.byIcon(Symbols.more_horiz_rounded));
    Focus.of(tester.element(more)).requestFocus();
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus;
    expect(focused?.context, isNotNull);
    manager.debugEmitProgress(
      const DownloadProgress(
        globalKey: 'srv:e3',
        status: DownloadStatus.downloading,
        progress: 80,
        downloadedBytes: 800,
        totalBytes: 1000,
      ),
    );
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(focused));
    expect(focused?.context?.mounted, isTrue);
  });

  testWidgets('the free space is read again after a download finishes', (tester) async {
    seedSeries();
    var free = 5 * 1024 * 1024 * 1024;
    var reads = 0;
    await pump(
      tester,
      freeBytes: () async {
        reads++;
        return free;
      },
    );
    await tester.pump();
    expect(find.textContaining('5.00 GB'), findsOneWidget);
    free = 3 * 1024 * 1024 * 1024;
    for (final key in ['srv:e3', 'srv:e4']) {
      manager.debugEmitProgress(
        DownloadProgress(
          globalKey: key,
          status: DownloadStatus.completed,
          progress: 100,
          downloadedBytes: 1000,
          totalBytes: 1000,
        ),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.textContaining('3.00 GB'), findsOneWidget);
    expect(reads, 2);
  });

  testWidgets('rows clear the notch of a phone in landscape', (tester) async {
    seedSeries();
    await pump(tester, notch: const EdgeInsets.only(left: 50));
    expect(tester.getTopLeft(find.byType(DownloadRow)).dx, greaterThanOrEqualTo(50));
  });
}
