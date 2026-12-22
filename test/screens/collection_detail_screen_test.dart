import 'dart:async';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/kinora/detail/list_header.dart';
import 'package:plezy/screens/collection_detail_screen.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/device_performance.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/focusable_media_card.dart';
import 'package:plezy/widgets/app_bar_back_button.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/cycling_media_backdrop.dart';
import 'package:plezy/widgets/rasterized_gradient.dart';
import 'package:plezy/widgets/media_card_sliver_layout.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/paged_fakes.dart';
import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
    TvDetectionService.debugSetAppleTVOverride(false);
  });

  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  testWidgets('music collection contents use square grid geometry and cards', (tester) async {
    final album = testMediaItem(
      id: 'album_1',
      backend: MediaBackend.plex,
      kind: MediaKind.album,
      title: 'Album 1',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final harness = await _createHarness([album]);
    TvDetectionService.debugSetAppleTVOverride(true);
    await SettingsService.instance.write(SettingsService.tvFullCardLayout, true);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: _collection))),
    );
    await tester.pumpAndSettle();

    final layout = tester.widget<MediaCardSliverLayout>(find.byType(MediaCardSliverLayout));
    expect(layout.shape, CardShape.square);
    expect(layout.fullBleedImage, isFalse);
    expect(tester.widget<FocusableMediaCard>(find.byType(FocusableMediaCard)).cardShapeOverride, CardShape.square);
  });

  testWidgets('collection cards announce list position without duplicate actions', (tester) async {
    final semantics = tester.ensureSemantics();
    final items = [
      testMediaItem(
        id: 'movie_1',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'First movie',
        serverId: 'server_1',
        serverName: 'Server',
      ),
      testMediaItem(
        id: 'movie_2',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'Second movie',
        serverId: 'server_1',
        serverName: 'Server',
      ),
    ];
    final harness = await _createHarness(items);
    await SettingsService.instance.write(SettingsService.viewMode, ViewMode.list);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: _collection))),
    );
    await tester.pumpAndSettle();

    final cards = tester.widgetList<FocusableMediaCard>(find.byType(FocusableMediaCard)).toList();
    expect(cards.map((card) => card.semanticValue), ['Row 1 of 2', 'Row 2 of 2']);

    final first = tester.getSemantics(find.bySemanticsLabel(mediaCardSemanticLabel(items.first))).getSemanticsData();
    expect(first.value, 'Row 1 of 2');
    semantics.dispose();
  });

  testWidgets('header shows title, item count, year span and summary above the grid', (tester) async {
    final harness = await _createHarness([
      _movie('movie_1', 'First movie', year: 2007),
      _movie('movie_2', 'Second movie', year: 2013),
    ]);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: _movieCollection))),
    );
    await tester.pumpAndSettle();

    // Header title plus the pinned (initially invisible) bar title.
    expect(find.text('Sinners'), findsNWidgets(2));
    expect(find.text('2 titles'), findsOneWidget);
    expect(find.textContaining('ten animated films'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.byTooltip('Shuffle'), findsOneWidget);
    expect(find.byType(FocusableMediaCard), findsNWidgets(2));

    // The grid sits below the header, not beside or over it.
    final headerBottom = tester.getBottomLeft(find.byType(KListHeader)).dy;
    expect(tester.getTopLeft(find.byType(FocusableMediaCard).first).dy, greaterThan(headerBottom));
  });

  testWidgets('year span waits for every page so a partial load never reports a narrower range', (tester) async {
    final items = [for (var i = 0; i < 4; i++) _movie('movie_$i', 'Movie $i', year: 2000 + i)];
    final harness = await _createHarness(items, pageSize: 2);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: _movieCollection))),
    );
    // Skeleton cards shimmer indefinitely, so settle by hand.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('4 titles'), findsOneWidget);
    expect(find.text('Movie 1'), findsOneWidget);
    expect(find.text('Movie 3'), findsNothing);
    expect(find.textContaining('2000–2003'), findsNothing);
  });

  testWidgets('pinned title only appears once the header has scrolled away', (tester) async {
    final items = [for (var i = 0; i < 9; i++) _movie('movie_$i', 'Movie $i', year: 2010)];
    final harness = await _createHarness(items);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 400, height: 700, child: CollectionDetailScreen(collection: _movieCollection))),
    );
    await tester.pumpAndSettle();

    Opacity pinnedTitle() =>
        tester.widget<Opacity>(find.ancestor(of: find.text('Sinners').last, matching: find.byType(Opacity)).first);
    expect(pinnedTitle().opacity, 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(pinnedTitle().opacity, 1);
  });

  testWidgets('circular back button pops the collection route', (tester) async {
    final harness = await _createHarness([_movie('movie_1', 'First movie', year: 2007)]);

    await tester.pumpWidget(
      harness.wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => CollectionDetailScreen(collection: _movieCollection))),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDetailScreen), findsOneWidget);

    await tester.tap(find.byType(AppBarBackButton));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDetailScreen), findsNothing);
  });

  testWidgets('d-pad up from the first row lands on the header action row', (tester) async {
    final harness = await _createHarness([_movie('movie_1', 'First movie', year: 2007)]);

    await tester.pumpWidget(
      harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: _movieCollection))),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    tester.widget<FocusableMediaCard>(find.byType(FocusableMediaCard)).focusNode!.requestFocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    final focused = FocusManager.instance.primaryFocus!.context!.widget;
    expect(find.ancestor(of: find.byWidget(focused), matching: find.byType(KListHeader)), findsOneWidget);
  });

  group('Kinora header', () {
    Future<void> pump(
      WidgetTester tester,
      List<MediaItem> items, {
      double width = 400,
      double scale = 1.0,
      MediaItem? collection,
    }) async {
      final harness = await _createHarness(items);
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
          child: harness.wrap(CollectionDetailScreen(collection: collection ?? _movieCollection)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('delete lives in the red last row of "…" and still asks first', (tester) async {
      await pump(tester, [_movie('movie_1', 'First movie', year: 2007)]);

      await tester.tap(find.byTooltip(t.common.options));
      await tester.pumpAndSettle();
      expect(find.text(t.common.delete), findsOneWidget);

      await tester.tap(find.text(t.common.delete));
      await tester.pumpAndSettle();
      expect(find.text(t.collections.deleteCollection), findsWidgets);
      expect(find.text(t.collections.deleteConfirm(title: 'Sinners')), findsOneWidget);
    });

    testWidgets('an empty collection offers no Play or Shuffle', (tester) async {
      await pump(tester, const []);

      expect(find.text(t.common.play), findsNothing);
      expect(find.byTooltip(t.common.shuffle), findsNothing);
      expect(find.byTooltip(t.common.options), findsOneWidget);
    });

    testWidgets('focus walks play, shuffle, download, more, then the first item', (tester) async {
      await pump(tester, [_movie('movie_1', 'First movie', year: 2007)], width: 1280);

      final header = tester.state<KListHeaderState>(find.byType(KListHeader));
      header.requestFocusOnFirst();
      await tester.pump();
      final labels = <String?>[FocusManager.instance.primaryFocus?.debugLabel];
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        labels.add(FocusManager.instance.primaryFocus?.debugLabel);
      }
      expect(labels.take(4), ['list_header_play', 'list_header_shuffle', 'list_header_download', 'list_header_more']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        find.ancestor(
          of: find.byWidget(FocusManager.instance.primaryFocus!.context!.widget),
          matching: find.byType(FocusableMediaCard),
        ),
        findsWidgets,
      );
    });

    testWidgets('a long Spanish title at 1.3 text scale does not overflow', (tester) async {
      // The Spanish bundle is a deferred library: load it outside fake async.
      await tester.runAsync(() => LocaleSettings.setLocale(AppLocale.es));
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));
      final long = MediaItem(
        id: 'collection_9',
        backend: MediaBackend.plex,
        kind: MediaKind.collection,
        title: 'Las aventuras extraordinarias de los grandes maestros del cine mudo europeo',
        libraryId: 'movies',
        serverId: 'server_1',
        serverName: 'Server',
      );
      await pump(tester, [_movie('movie_1', 'First movie', year: 2007)], scale: 1.3, collection: long);

      expect(tester.takeException(), isNull);
      expect(find.text(t.common.play), findsOneWidget);
      expect(find.text('Reproducir'), findsOneWidget);
    });
  });

  group('backdrop poster stand-in blur', () {
    // Poster-only: `art` missing, so the header wash has to come from the
    // poster and the screen decides whether to blur it.
    final posterOnly = MediaItem(
      id: 'collection_3',
      backend: MediaBackend.plex,
      kind: MediaKind.collection,
      title: 'Poster only',
      thumbPath: '/library/metadata/collection_3/thumb',
      libraryId: 'movies',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final withArt = MediaItem(
      id: 'collection_4',
      backend: MediaBackend.plex,
      kind: MediaKind.collection,
      title: 'With art',
      thumbPath: '/library/metadata/collection_4/thumb',
      artPath: '/library/metadata/collection_4/art',
      libraryId: 'movies',
      serverId: 'server_1',
      serverName: 'Server',
    );

    tearDown(DevicePerformance.debugReset);

    Future<void> pumpCollection(WidgetTester tester, MediaItem collection) async {
      final harness = await _createHarness([_movie('movie_1', 'First movie', year: 2007)]);
      await tester.pumpWidget(
        harness.wrap(SizedBox(width: 1280, height: 720, child: CollectionDetailScreen(collection: collection))),
      );
      await tester.pumpAndSettle();
    }

    /// The header wash: whatever sits beside the scrim gradient in the layer
    /// painted behind the scroll view. Grid cards carry the same surface
    /// colour, so the finder has to be scoped to that layer.
    Finder backdropLayer() => find.ancestor(of: find.byType(RasterizedGradient), matching: find.byType(Stack)).first;

    Finder flatSurface(WidgetTester tester) {
      final surface = Theme.of(tester.element(find.byType(CollectionDetailScreen))).colorScheme.surfaceContainerHighest;
      return find.descendant(
        of: backdropLayer(),
        matching: find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == surface),
      );
    }

    testWidgets('reduced tier flattens the poster stand-in instead of blurring it', (tester) async {
      DevicePerformance.debugReset(autoReduced: true);
      await pumpCollection(tester, posterOnly);

      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(CyclingMediaBackdrop), findsNothing);
      expect(flatSurface(tester), findsOneWidget);
    });

    testWidgets('full tier keeps the blurred poster stand-in', (tester) async {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);
      await pumpCollection(tester, posterOnly);

      expect(
        find.descendant(of: find.byType(ImageFiltered), matching: find.byType(CyclingMediaBackdrop)),
        findsOneWidget,
      );
    });

    testWidgets('reduced tier still shows real backdrop art, unblurred', (tester) async {
      DevicePerformance.debugReset(autoReduced: true);
      await pumpCollection(tester, withArt);

      final backdrop = find.byType(CyclingMediaBackdrop);
      expect(backdrop, findsOneWidget);
      expect(tester.widget<CyclingMediaBackdrop>(backdrop).imagePaths, ['/library/metadata/collection_4/art']);
      expect(find.byType(ImageFiltered), findsNothing);
    });
  });
}

final _collection = MediaItem(
  id: 'collection_1',
  backend: MediaBackend.plex,
  kind: MediaKind.collection,
  title: 'Music Collection',
  libraryId: 'music',
  serverId: 'server_1',
  serverName: 'Server',
);

final _movieCollection = MediaItem(
  id: 'collection_2',
  backend: MediaBackend.plex,
  kind: MediaKind.collection,
  title: 'Sinners',
  summary: 'Kara no Kyōkai: a series of ten animated films by ufotable adapting Kinoko Nasu\'s novels.',
  libraryId: 'movies',
  serverId: 'server_1',
  serverName: 'Server',
);

MediaItem _movie(String id, String title, {required int year}) => testMediaItem(
  id: id,
  backend: MediaBackend.plex,
  kind: MediaKind.movie,
  title: title,
  year: year,
  serverId: 'server_1',
  serverName: 'Server',
);

/// [pageSize] caps the first page; later pages never resolve, which pins the
/// screen in a partially loaded state for as long as the test needs.
Future<_CollectionHarness> _createHarness(List<MediaItem> items, {int? pageSize}) async {
  await SettingsService.getInstance();

  final database = AppDatabase.forTesting(NativeDatabase.memory());
  PlexApiCache.initialize(database);
  JellyfinApiCache.initialize(database);

  final downloadManager = DownloadManagerService(
    database: database,
    storageService: DownloadStorageService.instance,
    clientResolver: (serverId, {clientScopeId}) => null,
  );
  downloadManager.recoveryFuture = Future<void>.value();
  final downloadProvider = DownloadProvider.forTesting(downloadManager: downloadManager, database: database);
  await downloadProvider.ensureInitialized();

  final client = _CollectionClient(items, pageSize: pageSize);
  final manager = MultiServerManager()..debugRegisterClientForTesting(client);
  final multiServerProvider = testMultiServerProvider(manager);

  addTearDown(() async {
    downloadProvider.dispose();
    downloadManager.dispose();
    multiServerProvider.dispose();
    await database.close();
  });

  return _CollectionHarness(multiServerProvider: multiServerProvider, downloadProvider: downloadProvider);
}

class _CollectionHarness {
  final MultiServerProvider multiServerProvider;
  final DownloadProvider downloadProvider;

  const _CollectionHarness({required this.multiServerProvider, required this.downloadProvider});

  Widget wrap(Widget child) {
    return TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ChangeNotifierProvider<DownloadProvider>.value(value: downloadProvider),
        ],
        child: InputModeTracker(
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: child),
        ),
      ),
    );
  }
}

class _CollectionClient implements MediaServerClient {
  final List<MediaItem> items;
  final int? pageSize;

  const _CollectionClient(this.items, {this.pageSize});

  @override
  ServerId get serverId => ServerId('server_1');

  @override
  String? get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionPage(
    String collectionId, {
    int? start,
    int? size,
    AbortController? abort,
    String? libraryId,
    String? libraryTitle,
  }) {
    final cap = pageSize;
    if (cap != null && (start ?? 0) > 0) return Completer<LibraryPage<MediaItem>>().future;
    return Future.value(fakeLibraryPage(items, start: start, size: cap == null ? size : math.min(size ?? cap, cap)));
  }

  /// Empty URL: the backdrop declines to build a provider and falls back to
  /// its flat colour instead of touching the network.
  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) => '';

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
