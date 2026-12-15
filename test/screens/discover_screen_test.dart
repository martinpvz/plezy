import 'dart:async';
import '../test_helpers/layer_audit.dart';
import 'package:drift/native.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/loader.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/home/home_header.dart';
import 'package:plezy/kinora/home/home_hero.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/optimized_media_image.dart';
import 'package:plezy/widgets/skeleton_media_card.dart';
import 'package:plezy/widgets/still_image.dart';
import 'package:plezy/media/ids.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/page_transitions.dart';
import 'package:plezy/kinora/profile_entry.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/focus/covered_route_focus_boundary.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/focusable_action_bar.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/mixins/refreshable.dart';
import 'package:plezy/mixins/tab_visibility_aware.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/providers/companion_remote_provider.dart';
import 'package:plezy/providers/discover_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/discover_screen.dart';
import 'package:plezy/screens/main_screen.dart';
import 'package:plezy/services/data_aggregation_service.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/layout_constants.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/watch_together.dart';
import 'package:plezy/widgets/rasterized_gradient.dart';
import 'package:plezy/widgets/side_navigation_rail.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';
import 'package:plezy/widgets/system_clock.dart';
import 'package:plezy/widgets/toolbar_scrim.dart';
import 'package:plezy/widgets/tv_spotlight_background.dart';
import 'package:provider/provider.dart';

import '../test_helpers/frame_audit.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => initializeDateFormatting('en'));

  setUp(() {
    // Tablet-sized windows get the Kinora phone layout too; these tests pin Plezy's.
    debugKinoraPhoneLayoutOverride = false;
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  testWidgets('TV tab focus returns to discover browse rail instead of reload action', (tester) async {
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.libraryDensity, LibraryDensity.max);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final item = testMediaItem(
      id: 'movie_1',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Movie 1',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final hub = MediaHub(id: 'hub_1', title: 'Recommended', type: 'movie', items: [item], size: 1);
    final client = _FakeMediaServerClient(hubs: [hub]);
    final manager = MultiServerManager()..debugRegisterClientForTesting(client);
    final multiServerProvider = testMultiServerProvider(manager);
    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    final librariesProvider = LibrariesProvider();
    final watchTogetherProvider = WatchTogetherProvider();
    final companionRemoteProvider = CompanionRemoteProvider();

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final profileRegistry = _FakeProfileRegistry(db);
    final connectionRegistry = _FakeConnectionRegistry(db);
    final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfileProvider = ActiveProfileProvider(
      registry: profileRegistry,
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
    );
    final discoverProvider = DiscoverProvider(
      multiServerProvider,
      hiddenLibrariesProvider,
      librariesProvider,
      profileId: null,
      isProfileBinding: () => activeProfileProvider.isBinding,
    );
    final discoverKey = GlobalKey<State<DiscoverScreen>>();
    const targetSidebarOffset = SideNavigationRailState.expandedWidth;
    const currentForegroundLeft = 120.0;
    const foregroundWidth = 1280 - SideNavigationRailState.tvCollapsedWidth;

    addTearDown(() async {
      discoverProvider.dispose();
      activeProfileProvider.dispose();
      companionRemoteProvider.dispose();
      watchTogetherProvider.dispose();
      librariesProvider.dispose();
      hiddenLibrariesProvider.dispose();
      multiServerProvider.dispose();
      await plexHome.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
            ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: MainScreenFocusScope(
              focusSidebar: () {},
              sideNavigationWidth: targetSidebarOffset,
              reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
              foregroundLeft: currentForegroundLeft,
              foregroundWidth: foregroundWidth,
              viewportWidth: 1280,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: foregroundWidth,
                  height: 720,
                  child: DiscoverScreen(key: discoverKey),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(TvBrowseRail), findsOneWidget);

    final scale = TvLayoutConstants.scaleForSize(const Size(1280, 720));
    final spotlightLeft = (24 * scale).clamp(18.0, 40.0).toDouble();
    final spotlightBackground = tester.widget<TvSpotlightBackground>(find.byType(TvSpotlightBackground));
    expect(spotlightBackground.contentLeft, closeTo(spotlightLeft + currentForegroundLeft, 0.001));

    final railHeight = TvBrowseRailLayout.estimateHeight(
      size: const Size(foregroundWidth, 720),
      hubs: [hub],
      density: LibraryDensity.max,
      episodePosterMode: settings.read(SettingsService.episodePosterMode),
      fullCardLayout: settings.read(SettingsService.tvFullCardLayout),
      tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
      widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
    );
    final minimumSpotlightBottom = railHeight + (8 * scale);
    final baseSpotlightBottom = (720 * 0.48).clamp(160.0, 820.0).toDouble();
    final desiredSpotlightBottom = minimumSpotlightBottom > baseSpotlightBottom
        ? minimumSpotlightBottom
        : baseSpotlightBottom;
    final maxSpotlightBottom = (720 - ((720 * 0.075).clamp(64.0 * scale, 120.0 * scale)) - (96 * scale))
        .clamp(0.0, double.infinity)
        .toDouble();
    final expectedSpotlightBottom = desiredSpotlightBottom > maxSpotlightBottom
        ? maxSpotlightBottom
        : desiredSpotlightBottom;
    expect(spotlightBackground.contentBottom, closeTo(expectedSpotlightBottom, 0.001));

    // The rail no longer receives the bleed via constructor (a per-flip param
    // would rebuild the whole rail); its bleed layer reads the scope's
    // sideNavigationWidth itself. Assert the rendered bleed position instead.
    final browseRail = tester.widget<TvBrowseRail>(find.byType(TvBrowseRail));
    expect(browseRail.backgroundBleedLeft, isNull);
    final railBleedPositions = tester
        .widgetList<Positioned>(find.descendant(of: find.byType(TvBrowseRail), matching: find.byType(Positioned)))
        .where((p) => p.left == -targetSidebarOffset);
    expect(railBleedPositions, isNotEmpty, reason: 'rail bleed layer positions at -sideNavigationWidth');

    final backgroundPosition = tester.widget<Positioned>(
      find.ancestor(of: find.byType(TvSpotlightBackground), matching: find.byType(Positioned)).first,
    );
    expect(backgroundPosition.left, -currentForegroundLeft);
    expect(backgroundPosition.width, 1280);

    tester.state<FocusableActionBarState>(find.byType(FocusableActionBar)).requestFocusOnFirst();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    tester.state<FocusableActionBarState>(find.byType(FocusableActionBar)).requestFocusOnFirst();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    (discoverKey.currentState! as FocusableTab).focusActiveTabIfReady();
    (discoverKey.currentState! as TabVisibilityAware).onTabHidden();
    await tester.pump();
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    (discoverKey.currentState! as TabVisibilityAware).onTabShown();
    (discoverKey.currentState! as FocusableTab).focusActiveTabIfReady();
    await tester.pump();
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });
  testWidgets('startup prime does not duplicate the load DiscoverScreen started in initState', (tester) async {
    // DiscoverScreen.initState fires load(); main_screen._primeOnlineServices
    // then primes the content tabs once libraries land. Asking for a full
    // refresh there queued a trailing pass through CoalescedLoadCoordinator and
    // ran the whole home fan-out twice on every cold start (#1784).
    await SettingsService.getInstance();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final hub = MediaHub(id: 'hub_1', title: 'Recommended', type: 'movie', items: const [], size: 0);
    final client = _GatedHubsFakeClient(hubs: [hub]);
    // Disposes both the provider and the manager it wraps; MultiServerProvider
    // does not own the manager, and manager.dispose() is what closes its
    // status/progress controllers and the registered clients.
    final multiServerProvider = testMultiServer(clients: [client]).provider;
    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    final librariesProvider = LibrariesProvider();
    final watchTogetherProvider = WatchTogetherProvider();
    final companionRemoteProvider = CompanionRemoteProvider();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final connectionRegistry = _FakeConnectionRegistry(db);
    final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfileProvider = ActiveProfileProvider(
      registry: _FakeProfileRegistry(db),
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
    );
    final discoverProvider = DiscoverProvider(
      multiServerProvider,
      hiddenLibrariesProvider,
      librariesProvider,
      profileId: null,
      isProfileBinding: () => false,
    );
    addTearDown(() async {
      discoverProvider.dispose();
      activeProfileProvider.dispose();
      companionRemoteProvider.dispose();
      watchTogetherProvider.dispose();
      librariesProvider.dispose();
      hiddenLibrariesProvider.dispose();
      // multiServerProvider + its manager are torn down by testMultiServer.
      await plexHome.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: MainScreenFocusScope(
              focusSidebar: () {},
              sideNavigationWidth: SideNavigationRailState.expandedWidth,
              reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
              foregroundLeft: 0,
              foregroundWidth: 1280,
              viewportWidth: 1280,
              child: const SizedBox(width: 1280, height: 720, child: DiscoverScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The initState pass is in flight, waiting on the server.
    expect(discoverProvider.isLoadInFlight, isTrue);
    expect(client.hubCalls, 1);

    final screen = tester.state(find.byType(DiscoverScreen)) as FullRefreshable;
    screen.primeRefresh();

    client.release();
    // Bounded pumps, not pumpAndSettle: the hero carousel runs a repeating
    // auto-scroll timer, so the frame loop never goes quiet.
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(client.hubCalls, 1, reason: 'the prime rode along with the load already running');
    expect(discoverProvider.isLoadInFlight, isFalse);

    // A prime with nothing in flight (reconnect-from-offline) must still refetch.
    screen.primeRefresh();
    await tester.pump();
    client.release();
    await tester.pump();
    await tester.pump();

    expect(client.hubCalls, 2);
  });

  testWidgets('Refreshable.refresh refetches hubs only once they are stale (#1646)', (tester) async {
    // The stale-resume gate goes through Refreshable.refresh(). A fresh
    // refresh must stay Continue Watching-only (zero hub calls), but once the
    // hub list is older than DiscoverProvider.staleAfter it must run a full
    // pass — otherwise media added server-side never appears until a restart.
    await SettingsService.getInstance();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    var currentTime = DateTime(2026, 1, 1, 12);
    final hub = MediaHub(id: 'hub_1', title: 'Recommended', type: 'movie', items: const [], size: 0);
    final client = _GatedHubsFakeClient(hubs: [hub]);
    final multiServerProvider = testMultiServer(clients: [client]).provider;
    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    final librariesProvider = LibrariesProvider();
    final watchTogetherProvider = WatchTogetherProvider();
    final companionRemoteProvider = CompanionRemoteProvider();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final connectionRegistry = _FakeConnectionRegistry(db);
    final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfileProvider = ActiveProfileProvider(
      registry: _FakeProfileRegistry(db),
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
    );
    final discoverProvider = DiscoverProvider(
      multiServerProvider,
      hiddenLibrariesProvider,
      librariesProvider,
      profileId: null,
      isProfileBinding: () => false,
      now: () => currentTime,
    );
    addTearDown(() async {
      discoverProvider.dispose();
      activeProfileProvider.dispose();
      companionRemoteProvider.dispose();
      watchTogetherProvider.dispose();
      librariesProvider.dispose();
      hiddenLibrariesProvider.dispose();
      // multiServerProvider + its manager are torn down by testMultiServer.
      await plexHome.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: MainScreenFocusScope(
              focusSidebar: () {},
              sideNavigationWidth: SideNavigationRailState.expandedWidth,
              reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
              foregroundLeft: 0,
              foregroundWidth: 1280,
              viewportWidth: 1280,
              child: const SizedBox(width: 1280, height: 720, child: DiscoverScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Let the initState load pass commit, stamping hub freshness at T0.
    client.release();
    await tester.pump();
    await tester.pump();
    expect(client.hubCalls, 1);
    expect(discoverProvider.isLoadInFlight, isFalse);

    final screen = tester.state(find.byType(DiscoverScreen)) as Refreshable;

    // Fresh: the resume refresh stays Continue Watching-only.
    screen.refresh();
    await tester.pump();
    await tester.pump();
    expect(client.hubCalls, 1, reason: 'a fresh refresh must not refetch hubs');

    // Stale: the same refresh entry point now runs the full pass.
    currentTime = currentTime.add(DiscoverProvider.staleAfter + const Duration(seconds: 1));
    screen.refresh();
    await tester.pump();
    client.release();
    await tester.pump();
    await tester.pump();
    expect(client.hubCalls, 2, reason: 'a stale refresh must refetch the home hubs');
  });

  testWidgets('TV selects Continue Watching when it arrives after recommendation hubs', (tester) async {
    await SettingsService.getInstance();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final recommendedItem = testMediaItem(
      id: 'recommended',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Recommended',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final continueItem = testMediaItem(
      id: 'continue',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Continue Watching',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final recommendedHub = MediaHub(
      id: 'recommended_hub',
      title: 'Recommended',
      type: 'movie',
      items: [recommendedItem],
      size: 1,
    );
    final client = _FakeMediaServerClient(hubs: [recommendedHub]);
    final manager = MultiServerManager()..debugRegisterClientForTesting(client);
    final multiServerProvider = MultiServerProvider(manager, DataAggregationService(manager));
    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    final librariesProvider = LibrariesProvider();
    final watchTogetherProvider = WatchTogetherProvider();
    final companionRemoteProvider = CompanionRemoteProvider();

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final profileRegistry = _FakeProfileRegistry(db);
    final connectionRegistry = _FakeConnectionRegistry(db);
    final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfileProvider = ActiveProfileProvider(
      registry: profileRegistry,
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
    );
    final discoverProvider = DiscoverProvider(
      multiServerProvider,
      hiddenLibrariesProvider,
      librariesProvider,
      profileId: null,
      isProfileBinding: () => activeProfileProvider.isBinding,
    );
    const foregroundWidth = 1280 - SideNavigationRailState.tvCollapsedWidth;

    addTearDown(() async {
      discoverProvider.dispose();
      activeProfileProvider.dispose();
      companionRemoteProvider.dispose();
      watchTogetherProvider.dispose();
      librariesProvider.dispose();
      hiddenLibrariesProvider.dispose();
      multiServerProvider.dispose();
      await plexHome.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
            ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: MainScreenFocusScope(
              focusSidebar: () {},
              sideNavigationWidth: SideNavigationRailState.expandedWidth,
              reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
              foregroundLeft: 0,
              foregroundWidth: foregroundWidth,
              viewportWidth: 1280,
              child: const SizedBox(width: foregroundWidth, height: 720, child: DiscoverScreen()),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
    expect(tester.widget<TvSpotlightBackground>(find.byType(TvSpotlightBackground)).item?.id, recommendedItem.id);

    client.continueWatching = [continueItem];
    await discoverProvider.load();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
    expect(tester.widget<TvSpotlightBackground>(find.byType(TvSpotlightBackground)).item?.id, continueItem.id);
  });

  testWidgets('non-TV hero keeps indicators visible in keyboard mode and fades to solid bg', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(false);
    await SettingsService.getInstance();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    final onDeck = [
      for (var i = 0; i < 3; i++)
        testMediaItem(
          id: 'movie_$i',
          backend: MediaBackend.plex,
          kind: MediaKind.movie,
          title: 'Movie $i',
          serverId: 'server_1',
          serverName: 'Server',
        ),
    ];
    final client = _FakeMediaServerClient(hubs: const [], continueWatching: onDeck);
    final manager = MultiServerManager()..debugRegisterClientForTesting(client);
    final multiServerProvider = testMultiServerProvider(manager);
    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    final librariesProvider = LibrariesProvider();
    final watchTogetherProvider = WatchTogetherProvider();
    final companionRemoteProvider = CompanionRemoteProvider();

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final profileRegistry = _FakeProfileRegistry(db);
    final connectionRegistry = _FakeConnectionRegistry(db);
    final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfileProvider = ActiveProfileProvider(
      registry: profileRegistry,
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: profileConnectionRegistry,
      storage: storage,
    );
    final discoverProvider = DiscoverProvider(
      multiServerProvider,
      hiddenLibrariesProvider,
      librariesProvider,
      profileId: null,
      isProfileBinding: () => activeProfileProvider.isBinding,
    );

    addTearDown(() async {
      discoverProvider.dispose();
      activeProfileProvider.dispose();
      companionRemoteProvider.dispose();
      watchTogetherProvider.dispose();
      librariesProvider.dispose();
      hiddenLibrariesProvider.dispose();
      multiServerProvider.dispose();
      await plexHome.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
            ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              theme: monoTheme(MonoPalette.dark),
              home: MainScreenFocusScope(
                focusSidebar: () {},
                sideNavigationWidth: SideNavigationRailState.expandedWidth,
                reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
                foregroundLeft: 0,
                foregroundWidth: 1280,
                viewportWidth: 1280,
                child: const DiscoverScreen(),
              ),
            ),
          ),
        ),
      ),
    );

    // Bounded pumps only: the hero runs periodic auto-scroll/indicator timers,
    // so pumpAndSettle would never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(PageView), findsOneWidget);
    expect(find.byIcon(Symbols.pause_rounded), findsOneWidget, reason: 'hero indicators render in pointer mode');

    // Entering keyboard mode must not hide the indicators on non-TV devices
    // (regression: back-key/BT-keyboard events left them permanently hidden).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      find.byIcon(Symbols.pause_rounded),
      findsOneWidget,
      reason: 'hero indicators stay visible in keyboard mode on non-TV',
    );

    // The bottom fade must end in solid scaffold background before the hero
    // edge so the artwork cannot ghost through at the hero/content boundary.
    final scaffoldBg = Theme.of(tester.element(find.byType(DiscoverScreen))).scaffoldBackgroundColor;
    final heroFades = tester
        .widgetList<RasterizedGradient>(
          // The overlaid toolbar paints its own rasterised scrim; skip it.
          find.byWidgetPredicate(
            (w) =>
                w is RasterizedGradient &&
                find.ancestor(of: find.byWidget(w), matching: find.byType(ToolbarScrim)).evaluate().isEmpty,
          ),
        )
        .map((r) => r.gradient)
        .where((g) => g.begin == Alignment.topCenter && g.end == Alignment.bottomCenter && g.colors.length == 4)
        .toList();
    expect(heroFades, isNotEmpty, reason: 'hero bottom fade overlay renders');
    for (final fade in heroFades) {
      expect(fade.stops, const [0.5, 0.85, 0.94, 1.0]);
      expect(fade.colors[2], scaffoldBg, reason: 'fade reaches full bg at 94%');
      expect(fade.colors[3], scaffoldBg);
    }

    // Dispose the screen so the hero's periodic timers are cancelled before
    // the binding's pending-timer check.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Kinora phone Home: nothing inside the scroll view reads the backdrop', (tester) async {
    final onDeck = [
      for (var i = 0; i < 3; i++)
        testMediaItem(
          id: 'movie_$i',
          backend: MediaBackend.plex,
          kind: MediaKind.movie,
          title: 'Movie $i',
          serverId: 'server_1',
          serverName: 'Server',
        ),
    ];
    await _pumpDiscoverShell(tester, isTv: false, size: const Size(390, 844), continueWatching: onDeck);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(KinoraHomeHero), findsOneWidget);
    expect(find.byType(GlassCircle), findsWidgets, reason: 'the hero still carries its glass info circle');
    expect(
      find.descendant(of: find.byType(CustomScrollView), matching: find.byType(BackdropFilter)),
      findsNothing,
      reason: 'a backdrop read inside scrolling content re-runs on every scroll frame',
    );
    expect(
      find.descendant(of: find.byType(KinoraHomeHeader), matching: find.byType(BackdropFilter)),
      findsOneWidget,
      reason: 'only the small floating avatar ring keeps real glass; the header strip is a gradient',
    );
    // All that Home itself draws offscreen (the shell adds the tab bar and its
    // Search circle): no opacity, mask or filter layer over its rows or hero,
    // and the ring's backdrop filter is clipped to the ring.
    final passes = offscreenPasses(tester);
    expect(passes, hasLength(1), reason: '$passes');
    expect(passes.single.isBackdrop, isTrue);
    expect(passes.single.bounds!.size, const Size(52, 52));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the home clock is TV-only chrome', (tester) async {
    await _pumpDiscoverShell(tester, isTv: false);
    expect(find.text(t.discover.title), findsOneWidget);
    expect(
      find.byType(SystemClock),
      findsNothing,
      reason: 'a phone status bar and a desktop menu bar already show the time',
    );
    await tester.pumpWidget(const SizedBox());

    await _pumpDiscoverShell(tester, isTv: true);
    expect(find.byType(SystemClock), findsOneWidget, reason: 'a fullscreen leanback app hides the system clock');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('clicking the Watch Together participant count opens Watch Together (#2846)', (tester) async {
    await _pumpDiscoverShell(tester, isTv: false, watchTogether: _InSessionWatchTogether(participantCount: 3));
    final badge = find.descendant(of: find.byType(FocusableActionBar), matching: find.text('3'));
    expect(badge, findsOneWidget);

    // Click where the badge is drawn; the button underneath must take it.
    await tester.tapAt(tester.getCenter(badge));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(WatchTogetherScreen), findsOneWidget, reason: 'the badge sits on the button it labels');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a pending TV rail focus is dropped once the user has moved to the sidebar', (tester) async {
    // The first load arms "focus the rail when it has hubs"; an empty-items
    // hub keeps it armed because the rail has nothing to render yet. Items
    // landing on a later pass must not pull focus off a sidebar item the
    // user has since navigated to.
    final gated = await _pumpGatedDiscover(tester);
    gated.sidebarItem.requestFocus();
    await tester.pump();

    await gated.landItems(tester);

    expect(find.byType(TvBrowseRail), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus,
      same(gated.sidebarItem),
      reason: 'items landing must not steal the sidebar',
    );
  });

  testWidgets('a settled-empty first load parks on the toolbar and still claims the rail when hubs land', (
    tester,
  ) async {
    // Startup shape: the first pass found nothing to show. Focus rests on the
    // toolbar — the only control, and home of the profile menu (#3117) — and
    // the rail keeps its initial-focus claim for when hubs arrive.
    final gated = await _pumpGatedDiscover(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    await gated.landItems(tester);

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('an explicit tab handoff claims the rail while focus still sits on the sidebar', (tester) async {
    // Sidebar → Home: MainScreen calls focusActiveTabIfReady() without moving
    // focus off the sidebar item that selected the tab. Focus resting there
    // is the handoff in flight, not the user navigating away.
    final gated = await _pumpGatedDiscover(tester);
    await gated.landItems(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');

    gated.sidebarItem.requestFocus();
    await tester.pump();
    (tester.state(find.byType(DiscoverScreen)) as FocusableTab).focusActiveTabIfReady();
    await tester.pump();
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('a handoff to an empty Home parks on the toolbar and claims the rail when hubs land', (tester) async {
    // Sidebar → Home with nothing to show (#3117): the claim rests on the
    // toolbar, where the profile menu is, instead of leaving the D-pad on a
    // bare scope. Items landing later still honor it — focus has not moved.
    final gated = await _pumpGatedDiscover(tester);
    gated.sidebarItem.requestFocus();
    await tester.pump();
    (tester.state(find.byType(DiscoverScreen)) as FocusableTab).focusActiveTabIfReady();
    await tester.pump();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    await gated.landItems(tester);

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('a handoff claim lapses once the user moves to another sidebar item', (tester) async {
    final gated = await _pumpGatedDiscover(tester);
    gated.sidebarItem.requestFocus();
    await tester.pump();
    (tester.state(find.byType(DiscoverScreen)) as FocusableTab).focusActiveTabIfReady();
    await tester.pump();

    gated.otherSidebarItem.requestFocus();
    await tester.pump();

    await gated.landItems(tester);

    expect(find.byType(TvBrowseRail), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus,
      same(gated.otherSidebarItem),
      reason: 'the user navigated on; do not yank focus',
    );
  });

  testWidgets('the first-load rail claim made under a root route lands when it pops (#2817)', (tester) async {
    final gated = await _pumpGatedDiscover(tester, underRootCover: true);
    await gated.landItems(tester);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'root_cover',
      reason: 'the claim must not steal the covering route',
    );

    gated.rootNavigator!.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('the profile menu is reachable with the D-pad from an empty TV Home (#3117)', (tester) async {
    await _pumpGatedDiscover(tester);
    final lastAction = tester.widget<FocusableActionBar>(find.byType(FocusableActionBar)).actions.length - 1;
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    for (var i = 0; i < lastAction; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[$lastAction]');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'ActionBar[$lastAction]',
      reason: 'with no rail below, Down must not drop focus',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(t.profiles.sectionTitle), findsWidgets);
  });

  testWidgets('hubs landing later leave focus on the toolbar control the user moved to', (tester) async {
    final gated = await _pumpGatedDiscover(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[1]');

    await gated.landItems(tester);

    expect(find.byType(TvBrowseRail), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'ActionBar[1]',
      reason: 'the user navigated on; do not yank focus',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('an empty first load under a root route parks on the toolbar when it pops', (tester) async {
    final gated = await _pumpGatedDiscover(tester, underRootCover: true);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'root_cover');

    gated.rootNavigator!.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');
  });

  testWidgets('a TV Home with no servers parks on Retry, which reaches the toolbar and the sidebar', (tester) async {
    final gated = await _pumpGatedDiscover(tester, serverOnline: false);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'discover_tv_retry');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ActionBar[0]');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'discover_tv_retry');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(gated.sidebarItem));
  });

  testWidgets('Retry hands focus to the rail once the server is back', (tester) async {
    final gated = await _pumpGatedDiscover(tester, serverOnline: false);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'discover_tv_retry');

    // The provider reads the manager's online set live; no status emit needed.
    gated.manager.debugRegisterClientForTesting(gated.client);
    gated.stockItems();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    gated.client.release();
    await tester.pump();
    await tester.pump();

    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_browse_rail');
  });

  testWidgets('Kinora phone Home keeps its rows while a detail page covers it, and until that page has left', (
    tester,
  ) async {
    // The report: open an episode from Continue Watching, go back, and the
    // row reorders (what was just opened moves to the front) while the page
    // is still flying into its card: a black slot, then a flight to nowhere.
    MediaItem entry(String id, int viewedAt) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
      lastViewedAt: viewedAt,
    );
    final onDeck = [entry('a', 300), entry('b', 200), entry('c', 100)];
    await _pumpDiscoverShell(tester, isTv: false, size: const Size(390, 844), continueWatching: onDeck);
    await tester.pump(const Duration(milliseconds: 100));

    final provider = Provider.of<DiscoverProvider>(tester.element(find.byType(DiscoverScreen)), listen: false);
    final row = find.byWidgetPredicate((w) => w is HubSection && w.isInContinueWatching, skipOffstage: false);
    List<String> shown() => [for (final item in tester.widget<HubSection>(row).hub.items) item.id];
    List<String> loaded() => [for (final item in provider.onDeck) item.id];
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    expect(shown(), ['a', 'b', 'c']);
    await tester.ensureVisible(row);
    await frames(3);

    // Touch the first card and open a page out of it.
    final card = find.descendant(of: row, matching: find.byType(KHeroSource)).first;
    final cardRect = tester.getRect(card);
    final touch = await tester.startGesture(cardRect.center);
    final route = KDetailRoute<void>.fromPendingCard(
      builder: (context) => const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
      heroIds: [onDeck[0].globalKey],
    );
    expect(route.hero, isNotNull, reason: 'the page grows out of the Continue Watching card');
    await touch.cancel();
    final navigator = Navigator.of(tester.element(find.byType(DiscoverScreen)));
    unawaited(navigator.push(route));
    await frames(80);
    expect(route.animation!.isCompleted, isTrue);
    expect(KHeroRegistry.debugHiddenIds, isEmpty);

    // Under the page, Continue Watching is refreshed and reordered.
    onDeck[1] = entry('b', 400);
    unawaited(provider.refreshContinueWatching());
    await frames(4);
    expect(loaded(), ['b', 'a', 'c'], reason: 'the provider has the new order');
    expect(shown(), ['a', 'b', 'c'], reason: 'Home keeps what it shows while it is covered');

    // Back. The page flies into the card it came from, which is where it was.
    navigator.pop();
    await frames(3);
    expect(route.debugClosesIntoCard, isTrue);
    expect(KHeroRegistry.debugHiddenIds, [onDeck[0].globalKey]);
    expect(shown(), ['a', 'b', 'c']);

    // ...and reordered again while the page is on its way out.
    onDeck[2] = entry('c', 500);
    unawaited(provider.refreshContinueWatching());
    Rect? last;
    var flew = 0;
    while (find.byKey(const ValueKey('detail')).evaluate().isNotEmpty && flew < 200) {
      expect(shown(), ['a', 'b', 'c'], reason: 'nothing moves under a page that is still leaving (frame $flew)');
      expect(route.debugClosesIntoCard, isTrue, reason: 'the flight is never given up (frame $flew)');
      last = tester.getRect(find.byKey(const ValueKey('detail')));
      await tester.pump(const Duration(milliseconds: 16));
      flew++;
    }
    expect(find.byKey(const ValueKey('detail')), findsNothing);
    expect(flew, greaterThan(5));
    expect(loaded(), ['c', 'b', 'a']);
    // The page is fitted into the flying frame from its top edge.
    expect((last!.topCenter - cardRect.topCenter).distance, lessThan(12), reason: 'landed on the card it came from');
    expect(last.width, closeTo(cardRect.width, 12));

    // Only now, with the page gone, the row takes the new order.
    await frames(2);
    expect(shown(), ['c', 'b', 'a']);
    expect(KHeroRegistry.debugHiddenIds, isEmpty, reason: 'no card is left unpainted');
    expect(
      find.byType(KPaintHidden, skipOffstage: false).evaluate().where((e) => (e.widget as KPaintHidden).hidden),
      isEmpty,
    );
    await frames(60);
    expect(shown(), ['c', 'b', 'a']);
    expect(KHeroRegistry.debugHiddenIds, isEmpty);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Kinora phone Home: coming back from a page costs the flight nothing and rebuilds nothing', (
    tester,
  ) async {
    MediaItem entry(String id) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
    );
    final onDeck = [entry('a'), entry('b'), entry('c')];
    await _pumpDiscoverShell(tester, isTv: false, size: const Size(390, 844), continueWatching: onDeck);
    await tester.pump(const Duration(milliseconds: 100));
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final row = find.byWidgetPredicate((w) => w is HubSection && w.isInContinueWatching, skipOffstage: false);
    await tester.ensureVisible(row);
    await frames(3);
    final home = tester.state(find.byType(DiscoverScreen));
    final navigator = Navigator.of(home.context);
    final shown = tester.widget<HubSection>(row).hub.items;

    final card = find.descendant(of: row, matching: find.byType(KHeroSource)).first;
    final touch = await tester.startGesture(tester.getRect(card).center);
    final route = KDetailRoute<void>.fromPendingCard(
      builder: (context) => const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
    );
    await touch.cancel();
    unawaited(navigator.push(route));
    await frames(80);
    expect(route.animation!.isCompleted, isTrue);

    // Back: the shell tells Home it is visible again as the way out starts
    // (MainScreen.didPopNext).
    final fetchesBefore = _continueWatchingFetches;
    navigator.pop();
    (home as TabVisibilityAware).onTabShown();
    (home as Refreshable).refresh();
    var flew = 0;
    while (find.byKey(const ValueKey('detail')).evaluate().isNotEmpty && flew < 200) {
      expect(
        _continueWatchingFetches,
        fetchesBefore,
        reason: 'no request whose answer would be decoded and applied during the flight (frame $flew)',
      );
      await tester.pump(const Duration(milliseconds: 16));
      flew++;
    }
    expect(flew, greaterThan(5));

    // The page has left: now Continue Watching is asked for, once.
    await frames(6);
    expect(_continueWatchingFetches, fetchesBefore + 1);
    expect(
      identical(tester.widget<HubSection>(row).hub.items, shown),
      isTrue,
      reason: 'the answer says what Home already shows: the screen and its cards are not rebuilt for it',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Kinora phone Home: a page opening and closing over it rebuilds no row', (tester) async {
    MediaItem entry(String id) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
    );
    await _pumpDiscoverShell(
      tester,
      isTv: false,
      size: const Size(390, 844),
      continueWatching: [entry('a'), entry('b'), entry('c')],
      // As on a phone: Home's route draws what a detail page does to it.
      kinoraPageTransitions: true,
    );
    await tester.pump(const Duration(milliseconds: 100));
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final row = find.byWidgetPredicate((w) => w is HubSection && w.isInContinueWatching, skipOffstage: false);
    await tester.ensureVisible(row);
    await frames(3);
    final home = tester.state(find.byType(DiscoverScreen));
    final navigator = Navigator.of(home.context);

    // Every flip of the route's status (pushed over, offstage, leaving, gone)
    // used to rebuild the whole screen: every row and card, in the very frames
    // the page flies in.
    var rowBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is HubSection || element.widget is DiscoverScreen) rowBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    final card = find.descendant(of: row, matching: find.byType(KHeroSource)).first;
    final touch = await tester.startGesture(tester.getRect(card).center);
    final route = KDetailRoute<void>.fromPendingCard(
      builder: (context) => const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
    );
    await touch.cancel();
    unawaited(navigator.push(route));
    await frames(80);
    expect(route.animation!.isCompleted, isTrue);
    expect(rowBuilds, 0, reason: 'opening');

    navigator.pop();
    var flew = 0;
    while (find.byKey(const ValueKey('detail')).evaluate().isNotEmpty && flew < 200) {
      await tester.pump(const Duration(milliseconds: 16));
      flew++;
    }
    await frames(6);
    expect(rowBuilds, 0, reason: 'closing');
    debugOnRebuildDirtyWidget = previous;
    await tester.pumpWidget(const SizedBox());
  });

  group('Kinora phone Home rows', () {
    MediaItem movie(String id, {String? title}) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: title ?? 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
    );

    // A real Home: far more rows than fit on screen.
    const rowCount = 30;
    // Two wide Continue Watching cards, four posters in every other row.
    const allCards = 2 + rowCount * 4;
    List<MediaHub> Function() homeHubs({String suffix = ''}) =>
        () => [
          for (var h = 0; h < rowCount; h++)
            MediaHub(
              id: 'hub_$h',
              title: 'Row $h',
              type: 'movie',
              serverId: 'server_1',
              items: [for (var i = 0; i < 8; i++) movie('h${h}_$i', title: 'Movie $h.$i$suffix')],
              size: 8,
            ),
        ];

    Future<_FakeMediaServerClient> pumpHome(
      WidgetTester tester, {
      bool holdFirstLoad = false,
      bool kinoraPageTransitions = false,
    }) => _pumpDiscoverShell(
      tester,
      isTv: false,
      size: const Size(390, 844),
      continueWatching: [movie('a'), movie('b'), movie('c')],
      hubs: homeHubs(),
      holdFirstLoad: holdFirstLoad,
      kinoraPageTransitions: kinoraPageTransitions,
    );

    int cardCount() => find.byType(MediaCard, skipOffstage: false).evaluate().length;
    Finder rowOf(String hubId) =>
        find.byWidgetPredicate((w) => w is HubSection && w.hub.id == hubId, skipOffstage: false);
    Finder cardsOf(String hubId) =>
        find.descendant(of: rowOf(hubId), matching: find.byType(MediaCard, skipOffstage: false), skipOffstage: false);

    /// Counts what each frame builds until the returned callback is called.
    ({Map<Type, int> builds, VoidCallback stop}) countBuilds() {
      final builds = <Type, int>{};
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        builds.update(element.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
      };
      void stop() => debugOnRebuildDirtyWidget = previous;
      addTearDown(stop);
      return (builds: builds, stop: stop);
    }

    /// Pumps frames until every row has its cards; what each frame built of
    /// [type] comes back, frame by frame.
    Future<List<int>> settle(WidgetTester tester, Map<Type, int> builds, {Type type = MediaCard}) async {
      final perFrame = <int>[];
      for (var i = 0; i < 400; i++) {
        builds.clear();
        await tester.pump(const Duration(milliseconds: 8));
        perFrame.add(builds[type] ?? 0);
        if (cardCount() == allCards && perFrame.last == 0) break;
      }
      return perFrame;
    }

    testWidgets('data landing builds the rows in sight; the rest follow a card a frame, at rest', (tester) async {
      final client = await pumpHome(tester, holdFirstLoad: true);
      expect(find.byType(HubSection, skipOffstage: false), findsNothing);

      final counter = countBuilds();
      client.gate!.complete();
      client.gate = null;
      final perFrame = await settle(tester, counter.builds);
      counter.stop();

      // Every row of a scroll view is built, however far below the fold; all
      // 30 used to bring their cards with them in the frame the data landed.
      expect(find.byType(HubSection, skipOffstage: false), findsNWidgets(rowCount + 1));
      expect(cardCount(), allCards, reason: 'in the end every row has its cards: a fling finds them there');
      final landing = perFrame.reduce((a, b) => a > b ? a : b);
      expect(landing, lessThanOrEqualTo(4), reason: 'that frame builds the cards in sight, no more');
      expect(perFrame.where((n) => n > 1).length, lessThanOrEqualTo(1), reason: 'the rest come one card a frame');
      expect(perFrame.length, greaterThan(rowCount * 4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rows out of sight wait while the page scrolls, and a row coming near is built at once', (
      tester,
    ) async {
      final client = await pumpHome(tester, holdFirstLoad: true);
      client.gate!.complete();
      client.gate = null;
      await tester.pump();
      await tester.pump();
      final last = 'hub_${rowCount - 1}';
      expect(rowOf(last), findsOneWidget);
      expect(cardsOf(last), findsNothing);

      // Scrolling: no slot goes to a row nobody is about to see.
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      unawaited(scrollable.position.animateTo(600, duration: const Duration(milliseconds: 400), curve: Curves.linear));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(cardsOf(last), findsNothing);

      // Brought near: its cards are there on the next frames.
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 8));
      await tester.pump(const Duration(milliseconds: 8));
      await tester.pump(const Duration(milliseconds: 8));
      expect(cardsOf(last), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('while a page flies in over Home, the rows out of sight wait', (tester) async {
      // As on a phone: Home's route draws what a detail page does to it.
      final client = await pumpHome(tester, holdFirstLoad: true, kinoraPageTransitions: true);
      client.gate!.complete();
      client.gate = null;
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 8));
      final before = cardCount();
      expect(before, lessThan(allCards));

      final counter = countBuilds();
      final navigator = Navigator.of(tester.element(find.byType(DiscoverScreen)));
      final route = KDetailRoute<void>(
        builder: (context) => const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
      );
      unawaited(navigator.push(route));
      var flightFrames = 0;
      do {
        await tester.pump(const Duration(milliseconds: 8));
        flightFrames++;
      } while (!route.animation!.isCompleted && flightFrames < 200);
      expect(flightFrames, greaterThan(10));
      expect(counter.builds[MediaCard] ?? 0, 0, reason: 'the flight has its frames to itself');
      expect(counter.builds[HubSection] ?? 0, 0);

      // The page is in: Home goes on filling in underneath it.
      await settle(tester, counter.builds);
      counter.stop();
      expect(cardCount(), allCards);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refresh keeps the rows on screen and builds nothing until its answer lands', (tester) async {
      final client = await pumpHome(tester);
      final counter = countBuilds();
      await settle(tester, counter.builds);
      expect(cardCount(), allCards);
      final firstCard = cardsOf('hub_0').first;
      final cardState = tester.state(firstCard);
      final rowState = tester.state(rowOf('hub_0'));

      client
        ..gate = Completer<void>()
        ..freshHubs = homeHubs(suffix: ' (new)');
      counter.builds.clear();
      (tester.state(find.byType(DiscoverScreen)) as ManualRefreshable).manualRefresh();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // In flight: the provider says "loading", Home keeps what it shows.
      expect(tester.element(find.byType(DiscoverScreen)).read<DiscoverProvider>().isLoading, isTrue);
      expect(find.byType(KLoader, skipOffstage: false), findsNothing);
      expect(find.byType(SkeletonMediaCard, skipOffstage: false), findsNothing);
      expect(find.byType(HubSection, skipOffstage: false), findsNWidgets(rowCount + 1));
      expect(cardCount(), allCards);
      expect(tester.state(firstCard), same(cardState));
      expect(counter.builds[HubSection] ?? 0, 0, reason: 'no row is rebuilt while the refresh is in flight');
      expect(counter.builds[MediaCard] ?? 0, 0);
      expect(counter.builds[DiscoverScreen] ?? 0, 0);

      client.gate!.complete();
      client.gate = null;
      final perFrame = await settle(tester, counter.builds);
      counter.stop();

      // Swapped in place: the same rows with new cards, the ones in sight in
      // the frame the answer landed and the others a card a frame.
      expect(tester.state(rowOf('hub_0')), same(rowState));
      expect(find.text('Movie 0.0 (new)', skipOffstage: false), findsWidgets);
      expect(find.text('Movie ${rowCount - 1}.0 (new)', skipOffstage: false), findsWidgets);
      expect(find.byType(SkeletonMediaCard, skipOffstage: false), findsNothing);
      expect(cardCount(), allCards);
      expect(perFrame.reduce((a, b) => a > b ? a : b), 1, reason: 'never two cards in a frame');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a row out of sight that is handed new items comes back where it was scrolled to', (tester) async {
      final client = await pumpHome(tester);
      final counter = countBuilds();
      await settle(tester, counter.builds);
      ScrollPosition rowPosition() => tester
          .state<ScrollableState>(
            find.descendant(
              of: rowOf('hub_0'),
              matching: find.byType(Scrollable, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .position;
      // The user has scrolled this row sideways, then gone to the end of Home.
      rowPosition().jumpTo(150);
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 8));
      await tester.pump(const Duration(milliseconds: 8));
      final heightBefore = tester.getSize(rowOf('hub_0')).height;

      client.freshHubs = homeHubs(suffix: ' (new)');
      (tester.state(find.byType(DiscoverScreen)) as ManualRefreshable).manualRefresh();
      final perFrame = await settle(tester, counter.builds);
      counter.stop();

      expect(perFrame.reduce((a, b) => a > b ? a : b), 1, reason: 'never two cards in a frame');
      expect(find.text('Movie ${rowCount - 1}.0 (new)'), findsWidgets);
      expect(find.text('Movie 0.1 (new)', skipOffstage: false), findsWidgets);
      expect(tester.getSize(rowOf('hub_0')).height, heightBefore, reason: 'the page does not move');
      expect(rowPosition().pixels, 150, reason: 'the row comes back where it was left');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rows filling in during a fling rebuild their cards, not themselves', (tester) async {
      final client = await pumpHome(tester, holdFirstLoad: true);
      client.gate!.complete();
      client.gate = null;
      await tester.pump();
      await tester.pump();
      // Flung before the rows below had their cards.
      final counter = countBuilds();
      await tester.fling(find.byType(Scrollable).first, const Offset(0, -600), 4000);
      var skeletons = 0;
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        skeletons += find.byType(SkeletonMediaCard, skipOffstage: false).evaluate().length;
      }
      counter.stop();
      expect(skeletons, greaterThan(0), reason: 'the fling brought rows in faster than one card a frame');
      // A row with a placeholder to upgrade used to setState itself every
      // frame: header, settings builder, layout builder, list.
      expect(counter.builds[HubSection] ?? 0, 0);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Kinora phone Home under a page: the frames of the transition', () {
    // Device trace (120 Hz phone, profile build, UI thread): the frame a
    // pushed page lands in took 12.5 to 14.4 ms, 10 to 11 ms of it layout,
    // and the first frame of the pop 15 to 19 ms (layout 12.5 to 16 ms); a
    // detail page's pop the same (14 to 20 ms). The budget is about 5 ms: a
    // frame presented more than ~7 ms after its vsync is shown together with
    // the next one.
    //
    // Both frames are Home's. Its route goes offstage when the page on top
    // lands, and comes back in the first frame of the pop: TickerMode flips,
    // and every `Image` depends on it. Each one resolved its provider again,
    // left or rejoined its stream and was rebuilt; under its row's
    // LayoutBuilder that rebuild runs inside layout and re-runs the row's
    // (the sliver, its padding, the column, up to the viewport). Counted here
    // before artwork became a StillImage: 124 images rebuilt and 220 layouts
    // in the landing frame, 124 and 228 in the first frame of the pop.
    MediaItem movie(String id, {String? title}) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: title ?? 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
      thumbPath: 'https://img.test/$id.jpg',
      artPath: 'https://img.test/$id-art.jpg',
    );

    Future<NavigatorState> pumpHome(WidgetTester tester) async {
      await _pumpDiscoverShell(
        tester,
        isTv: false,
        size: const Size(390, 844),
        // As on a phone: a pixel ratio the snapshot of a covered page caps.
        dpr: 3,
        continueWatching: [movie('a'), movie('b'), movie('c')],
        hubs: () => [
          for (var h = 0; h < 30; h++)
            MediaHub(
              id: 'hub_$h',
              title: 'Row $h',
              type: 'movie',
              serverId: 'server_1',
              items: [for (var i = 0; i < 8; i++) movie('h${h}_$i', title: 'Movie $h.$i')],
              size: 8,
            ),
        ],
        kinoraPageTransitions: true,
      );
      // Every row gets its cards, one a frame.
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(find.byType(MediaCard, skipOffstage: false).evaluate().length, greaterThan(100));
      expect(find.byType(StillImage, skipOffstage: false).evaluate().length, greaterThan(100));
      return Navigator.of(tester.element(find.byType(DiscoverScreen)));
    }

    void expectHomeUntouched(FrameCost frame, String when, {required int maxLayouts}) {
      expect(frame.built(StillImage), 0, reason: '$when: $frame');
      expect(frame.built(OptimizedMediaImage), 0, reason: '$when: $frame');
      expect(frame.built(MediaCard), 0, reason: '$when: $frame');
      expect(frame.built(HubSection), 0, reason: '$when: $frame');
      expect(frame.built(DiscoverScreen), 0, reason: '$when: $frame');
      // A row's LayoutBuilder laid out again is a row with something rebuilt
      // in it (there are 31; the page on top may have one of its own).
      expect(frame.laidOut('_RenderLayoutBuilder'), lessThanOrEqualTo(2), reason: '$when: $frame');
      expect(frame.laidOut('RenderViewport'), 0, reason: '$when: $frame');
      expect(frame.laidOut('RenderParagraph'), 0, reason: '$when: $frame');
      expect(frame.layoutCount, lessThanOrEqualTo(maxLayouts), reason: '$when: $frame');
    }

    Future<void> pushAndPop(WidgetTester tester, NavigatorState navigator, Route<void> route) async {
      unawaited(navigator.push(route));
      // The first frame builds and lays out the page itself.
      await tester.pump(const Duration(milliseconds: 8));
      var landed = false;
      for (var i = 1; i < 160; i++) {
        final frame = await auditFrame(tester);
        final landing = !landed && route.isActive && (route as TransitionRoute<void>).animation!.isCompleted;
        landed = landed || landing;
        expectHomeUntouched(frame, landing ? 'the frame the page lands in' : 'push, frame $i', maxLayouts: 16);
      }
      expect(landed, isTrue);

      navigator.pop();
      for (var i = 0; i < 160; i++) {
        final frame = await auditFrame(tester);
        expectHomeUntouched(frame, i == 0 ? 'the first frame of the pop' : 'pop, frame $i', maxLayouts: 24);
      }
      expect(find.byKey(const ValueKey('page')), findsNothing);
    }

    testWidgets('a plain page landing, and leaving, rebuilds no image and lays out none of Home', (tester) async {
      final navigator = await pumpHome(tester);
      await pushAndPop(
        tester,
        navigator,
        MaterialPageRoute<void>(
          builder: (context) => const Scaffold(key: ValueKey('page'), backgroundColor: Colors.blueGrey),
        ),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a detail page landing, and leaving, rebuilds no image and lays out none of Home', (tester) async {
      final navigator = await pumpHome(tester);
      await pushAndPop(
        tester,
        navigator,
        KDetailRoute<void>(
          builder: (context) => const Scaffold(key: ValueKey('page'), backgroundColor: Colors.blueGrey),
        ),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Home settles on its first content, not on every hub', () {
    setUp(KinoraLaunchReveal.debugReset);
    tearDown(KinoraLaunchReveal.debugReset);

    MediaItem movie(String id) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
    );
    List<MediaHub> hubs() => [
      MediaHub(id: 'hub_0', title: 'Row 0', type: 'movie', serverId: 'server_1', items: [movie('h0')], size: 1),
    ];

    testWidgets('on-deck loaded and hubs still loading: the launch hold and profile flight settle', (tester) async {
      ProfileEntryFlight.debugReset();
      final client = await _pumpDiscoverShell(
        tester,
        isTv: false,
        size: const Size(390, 844),
        continueWatching: [movie('a'), movie('b')],
        hubs: hubs,
        holdHubs: true,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final discover = tester.element(find.byType(DiscoverScreen)).read<DiscoverProvider>();
      expect(discover.isLoading, isFalse);
      expect(discover.areHubsLoading, isTrue);
      expect(KinoraLaunchReveal.debugHolds, 0, reason: 'the cover is released on the hero, not on the last hub');
      expect(find.byType(HubSection), findsOneWidget, reason: 'Continue Watching is up, hubs under the skeleton');

      client.hubsGate!.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(discover.areHubsLoading, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no on-deck content: the hold waits for the hubs', (tester) async {
      final client = await _pumpDiscoverShell(
        tester,
        isTv: false,
        size: const Size(390, 844),
        hubs: hubs,
        holdHubs: true,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final discover = tester.element(find.byType(DiscoverScreen)).read<DiscoverProvider>();
      expect(discover.isLoading, isFalse);
      expect(discover.areHubsLoading, isTrue);
      expect(KinoraLaunchReveal.debugHolds, 1);

      client.hubsGate!.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(KinoraLaunchReveal.debugHolds, 0);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Kinora phone hero stops scheduling idle progress frames when Home tab is hidden', (tester) async {
    final items = [
      testMediaItem(
        id: 'cw_1',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'First',
        serverId: 'server_1',
        serverName: 'Server',
      ),
      testMediaItem(
        id: 'cw_2',
        backend: MediaBackend.plex,
        kind: MediaKind.movie,
        title: 'Second',
        serverId: 'server_1',
        serverName: 'Server',
      ),
    ];
    await _pumpDiscoverShell(tester, isTv: false, size: const Size(390, 844), continueWatching: items);

    final hero = tester.widget<KinoraHomeHero>(find.byType(KinoraHomeHero));
    // Active tab: progress advances over 600ms.
    final before = hero.indicatorProgress.value;
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      hero.indicatorProgress.value,
      greaterThan(before),
      reason: 'visible Home tab advances the hero progress bar',
    );

    // Hidden tab: progress must freeze (0 idle frames requested).
    final discoverState = tester.state(find.byType(DiscoverScreen)) as TabVisibilityAware;
    discoverState.onTabHidden();
    final frozen = hero.indicatorProgress.value;
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      hero.indicatorProgress.value,
      frozen,
      reason: 'hidden Home tab does not advance hero progress or request frames',
    );
  });

  testWidgets('Kinora phone hero: scrolling away and back holds the page timer with the indicator fill', (
    tester,
  ) async {
    MediaItem movie(String id) => testMediaItem(
      id: id,
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Title $id',
      serverId: 'server_1',
      serverName: 'Server',
    );
    await _pumpDiscoverShell(
      tester,
      isTv: false,
      size: const Size(390, 844),
      continueWatching: [movie('a'), movie('b')],
      hubs: () => [
        for (var i = 0; i < 8; i++)
          MediaHub(id: 'hub_$i', title: 'Row $i', type: 'movie', serverId: 'server_1', items: [movie('h$i')], size: 1),
      ],
    );
    // Let the load settle and the clock start from zero.
    await tester.pump(const Duration(milliseconds: 100));
    final hero = tester.widget<KinoraHomeHero>(find.byType(KinoraHomeHero));
    final scroll = hero.scrollController;

    await tester.pump(const Duration(seconds: 3));
    final filled = hero.indicatorProgress.value;
    expect(filled, inInclusiveRange(0.3, 0.6));

    // Scrolled past the hero: both stand still.
    scroll.jumpTo(2000);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 3));
    final held = hero.indicatorProgress.value;

    // Back in sight a little before the page timer's own seven seconds are up:
    // the page must not change until the indicator has filled again.
    scroll.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 2));
    expect(hero.pageIndex.value, 0, reason: 'the indicator is at ${hero.indicatorProgress.value}, not full');
    expect(hero.indicatorProgress.value, greaterThan(held));

    // Once it fills, the page turns.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(hero.pageIndex.value, 1);
    await tester.pumpWidget(const SizedBox());
  });
}

class _GatedDiscover {
  _GatedDiscover({
    required this.client,
    required this.manager,
    required this.sidebarItem,
    required this.otherSidebarItem,
    this.rootNavigator,
  });

  final _GatedHubsFakeClient client;
  final MultiServerManager manager;

  /// Also where the screen's sidebar handoff lands.
  final FocusNode sidebarItem;
  final FocusNode otherSidebarItem;

  /// Set with `underRootCover`; popping it uncovers the screen.
  final GlobalKey<NavigatorState>? rootNavigator;

  /// Replace the empty-items hub with a populated one for the next pass.
  void stockItems() {
    client.hubs
      ..clear()
      ..add(
        MediaHub(
          id: 'hub_1',
          title: 'Recommended',
          type: 'movie',
          items: [testMediaItem(id: 'movie_1', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie 1')],
          size: 1,
        ),
      );
  }

  /// Stock items and run a full pass.
  Future<void> landItems(WidgetTester tester) async {
    stockItems();
    // skipOffstage: a covering root route leaves the screen offstage.
    (tester.state(find.byType(DiscoverScreen, skipOffstage: false)) as FullRefreshable).fullRefresh();
    await tester.pump();
    client.release();
    await tester.pump();
    await tester.pump();
  }
}

/// Mounts a TV [DiscoverScreen] beside a sidebar stand-in and completes its
/// first load with a hub that has no items, so the rail has nothing to render
/// and the screen's "focus the rail when ready" request stays armed.
///
/// [underRootCover] mounts it the way the profile session does — behind a
/// [CoveredRouteFocusBoundary] and a nested navigator — and pushes a route on
/// the root navigator before that first load lands, as when a profile chosen
/// in the root picker remounts the session beneath it.
///
/// [serverOnline] false registers the server as unreachable, so the first pass
/// fails with no servers and the screen shows its error state instead.
Future<_GatedDiscover> _pumpGatedDiscover(
  WidgetTester tester, {
  bool underRootCover = false,
  bool serverOnline = true,
}) async {
  await SettingsService.getInstance();
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1280, 720);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  final client = _GatedHubsFakeClient(
    hubs: [MediaHub(id: 'hub_1', title: 'Recommended', type: 'movie', items: const [], size: 0)],
  );
  final multiServer = testMultiServer(clients: [client], offline: serverOnline ? const [] : [client]);
  final multiServerProvider = multiServer.provider;
  final hiddenLibrariesProvider = HiddenLibrariesProvider();
  final librariesProvider = LibrariesProvider();
  final watchTogetherProvider = WatchTogetherProvider();
  final companionRemoteProvider = CompanionRemoteProvider();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final connectionRegistry = _FakeConnectionRegistry(db);
  final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
  final storage = await StorageService.getInstance();
  final plexHome = PlexHomeService(
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
    plexHomeUserFetcher: (_) async => const [],
  );
  final activeProfileProvider = ActiveProfileProvider(
    registry: _FakeProfileRegistry(db),
    plexHome: plexHome,
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
  );
  final discoverProvider = DiscoverProvider(
    multiServerProvider,
    hiddenLibrariesProvider,
    librariesProvider,
    profileId: null,
    isProfileBinding: () => false,
  );
  final sidebarItem = FocusNode(debugLabel: 'sidebar_item');
  final otherSidebarItem = FocusNode(debugLabel: 'other_sidebar_item');
  final cover = FocusNode(debugLabel: 'root_cover');
  final rootNavigator = underRootCover ? GlobalKey<NavigatorState>() : null;
  addTearDown(() async {
    sidebarItem.dispose();
    otherSidebarItem.dispose();
    cover.dispose();
    discoverProvider.dispose();
    activeProfileProvider.dispose();
    companionRemoteProvider.dispose();
    watchTogetherProvider.dispose();
    librariesProvider.dispose();
    hiddenLibrariesProvider.dispose();
    // multiServerProvider + its manager are torn down by testMultiServer.
    await plexHome.dispose();
    await db.close();
  });

  final shell = Row(
    children: [
      Column(
        children: [
          Focus(focusNode: sidebarItem, child: const SizedBox(width: 80, height: 360)),
          Focus(focusNode: otherSidebarItem, child: const SizedBox(width: 80, height: 360)),
        ],
      ),
      MainScreenFocusScope(
        focusSidebar: sidebarItem.requestFocus,
        sideNavigationWidth: SideNavigationRailState.expandedWidth,
        reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
        foregroundLeft: 80,
        foregroundWidth: 1200,
        viewportWidth: 1280,
        child: const SizedBox(width: 1200, height: 720, child: DiscoverScreen()),
      ),
    ],
  );
  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
          ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
          ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
          ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
          ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
          ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
        ],
        child: InputModeTracker(
          child: MaterialApp(
            navigatorKey: rootNavigator,
            theme: monoTheme(MonoPalette.dark),
            home: rootNavigator == null
                ? shell
                : CoveredRouteFocusBoundary(
                    child: Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => shell)),
                  ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (rootNavigator != null) {
    rootNavigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => Focus(focusNode: cover, autofocus: true, child: const SizedBox.expand()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  client.release();
  await tester.pump();
  await tester.pump();
  expect(
    find.byType(TvBrowseRail, skipOffstage: false),
    findsNothing,
    reason: 'an empty-items hub gives the rail nothing to show',
  );
  return _GatedDiscover(
    client: client,
    manager: multiServer.manager,
    sidebarItem: sidebarItem,
    otherSidebarItem: otherSidebarItem,
    rootNavigator: rootNavigator,
  );
}

/// Mounts [DiscoverScreen] in the smallest graph both layout branches need, so
/// one test can compare the TV and non-TV chrome without rebuilding it twice.
/// Takes ownership of [watchTogether].
/// How often a [_FakeMediaServerClient] was asked for Continue Watching.
int _continueWatchingFetches = 0;

Future<_FakeMediaServerClient> _pumpDiscoverShell(
  WidgetTester tester, {
  required bool isTv,
  WatchTogetherProvider? watchTogether,
  Size size = const Size(1280, 720),
  List<MediaItem> continueWatching = const [],
  List<MediaHub> Function()? hubs,
  bool holdFirstLoad = false,
  bool holdHubs = false,
  bool kinoraPageTransitions = false,
  double dpr = 1.0,
}) async {
  TvDetectionService.debugSetAppleTVOverride(isTv);
  await SettingsService.getInstance();
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  debugKinoraPhoneLayoutOverride = size.shortestSide < 600 ? null : false;
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  final client = _FakeMediaServerClient(hubs: const [], continueWatching: continueWatching, freshHubs: hubs);
  if (holdFirstLoad) client.gate = Completer<void>();
  if (holdHubs) client.hubsGate = Completer<void>();
  final manager = MultiServerManager()..debugRegisterClientForTesting(client);
  final multiServerProvider = testMultiServerProvider(manager);
  final hiddenLibrariesProvider = HiddenLibrariesProvider();
  final librariesProvider = LibrariesProvider();
  final watchTogetherProvider = watchTogether ?? WatchTogetherProvider();
  final companionRemoteProvider = CompanionRemoteProvider();

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final storage = await StorageService.getInstance();
  final connectionRegistry = _FakeConnectionRegistry(db);
  final profileConnectionRegistry = _FakeProfileConnectionRegistry(db);
  final plexHome = PlexHomeService(
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
    plexHomeUserFetcher: (_) async => const [],
  );
  final activeProfileProvider = ActiveProfileProvider(
    registry: _FakeProfileRegistry(db),
    plexHome: plexHome,
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
  );
  final discoverProvider = DiscoverProvider(
    multiServerProvider,
    hiddenLibrariesProvider,
    librariesProvider,
    profileId: null,
    isProfileBinding: () => activeProfileProvider.isBinding,
  );

  addTearDown(() async {
    discoverProvider.dispose();
    activeProfileProvider.dispose();
    companionRemoteProvider.dispose();
    watchTogetherProvider.dispose();
    librariesProvider.dispose();
    hiddenLibrariesProvider.dispose();
    multiServerProvider.dispose();
    await plexHome.dispose();
    await db.close();
  });

  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
          ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
          ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogetherProvider),
          ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemoteProvider),
          ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfileProvider),
          ChangeNotifierProvider<DiscoverProvider>.value(value: discoverProvider),
        ],
        child: InputModeTracker(
          child: MaterialApp(
            theme: kinoraPageTransitions
                ? monoTheme(MonoPalette.dark).copyWith(
                    pageTransitionsTheme: const PageTransitionsTheme(
                      builders: {TargetPlatform.android: KinoraPageTransitionsBuilder()},
                    ),
                  )
                : monoTheme(MonoPalette.dark),
            home: MainScreenFocusScope(
              focusSidebar: () {},
              sideNavigationWidth: SideNavigationRailState.expandedWidth,
              reservedSideNavigationWidth: SideNavigationRailState.tvCollapsedWidth,
              foregroundLeft: 0,
              foregroundWidth: size.width,
              viewportWidth: size.width,
              child: const DiscoverScreen(),
            ),
          ),
        ),
      ),
    ),
  );

  // Bounded pumps only: the hero runs periodic auto-scroll timers, so
  // pumpAndSettle would never settle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return client;
}

class _FakeMediaServerClient implements MediaServerClient {
  final List<MediaHub> hubs;
  List<MediaItem> continueWatching;

  _FakeMediaServerClient({required this.hubs, this.continueWatching = const [], this.freshHubs});

  /// The server's hubs as parsed from one answer: new objects every time.
  List<MediaHub> Function()? freshHubs;

  /// While set, every fetch waits for it: a refresh genuinely in flight.
  Completer<void>? gate;

  /// While set, only the hubs fetch waits for it (Continue Watching answers).
  Completer<void>? hubsGate;

  @override
  ServerId get serverId => ServerId('server_1');

  @override
  String? get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  @override
  Future<List<MediaItem>> fetchContinueWatching({int? count = 20, Set<String> excludedLibraryIds = const {}}) async {
    _continueWatchingFetches++;
    await gate?.future;
    // As parsed from a server's answer: new objects every time.
    return [for (final item in continueWatching) item.copyWith()];
  }

  @override
  Future<List<MediaHub>> fetchGlobalHubs({
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    HubFetchDiagnostics? diagnostics,
  }) async {
    await gate?.future;
    await hubsGate?.future;
    return freshHubs?.call() ?? hubs;
  }

  @override
  String externalImageUrl(String url, {int? width, int? height, bool cover = true}) => '$url?w=$width&h=$height';

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) =>
      path == null ? '' : 'https://img.test$path?w=$width&h=$height';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hub client that holds each fetch open until [release], so a test can act
/// while a Discover load pass is genuinely in flight.
class _GatedHubsFakeClient implements MediaServerClient {
  _GatedHubsFakeClient({required this.hubs});

  final List<MediaHub> hubs;
  int hubCalls = 0;
  final _gates = <Completer<List<MediaHub>>>[];

  void release() {
    for (final gate in _gates.where((g) => !g.isCompleted)) {
      gate.complete(hubs);
    }
  }

  @override
  ServerId get serverId => ServerId('server_1');

  @override
  String? get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  @override
  Future<List<MediaItem>> fetchContinueWatching({int? count = 20, Set<String> excludedLibraryIds = const {}}) async =>
      const [];

  @override
  Future<List<MediaLibrary>> fetchLibraries() async => const [];

  @override
  Future<List<MediaHub>> fetchGlobalHubs({
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    HubFetchDiagnostics? diagnostics,
  }) {
    hubCalls++;
    final gate = Completer<List<MediaHub>>();
    _gates.add(gate);
    return gate.future;
  }

  /// Reached by `MultiServerManager.dispose()` via `_closeClientGracefully`.
  /// Releases any gate still open so teardown cannot leave a fetch hanging.
  @override
  void close() => release();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProfileRegistry extends ProfileRegistry {
  _FakeProfileRegistry(super.db);

  @override
  Stream<List<Profile>> watchProfiles() => Stream.value(const []);

  @override
  Future<List<Profile>> list() async => const [];
}

class _FakeConnectionRegistry extends ConnectionRegistry {
  _FakeConnectionRegistry(super.db);

  @override
  Stream<List<Connection>> watchConnections() => Stream.value(const []);

  @override
  Future<List<Connection>> list() async => const [];
}

class _FakeProfileConnectionRegistry extends ProfileConnectionRegistry {
  _FakeProfileConnectionRegistry(super.db);

  @override
  Stream<List<ProfileConnection>> watchAll() => Stream.value(const []);
}

/// A joined room with [participantCount] people, for chrome that only reads
/// the session summary.
class _InSessionWatchTogether extends WatchTogetherProvider {
  _InSessionWatchTogether({required this.participantCount});

  @override
  final int participantCount;

  @override
  bool get isInSession => true;
}
