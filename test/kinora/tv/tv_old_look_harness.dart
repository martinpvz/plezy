import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/main.dart' as app;
import 'package:plezy/media/ids.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';
import 'package:plezy/profiles/active_profile_binder.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/providers/catalog_sources_provider.dart';
import 'package:plezy/providers/companion_remote_provider.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/main_screen.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/io_fakes.dart';
import '../../test_helpers/multi_server_fixtures.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/profile_stack.dart';

/// A 1080p Android TV: 960 x 540 dp, density 2, the Kinora TV look.
Future<void> useTv(WidgetTester tester) async {
  debugKinoraTvLookOverride = true;
  PlatformDetector.debugSetIsDesktopOSOverride(false);
  // Android TV, not tvOS: Apple TV has no Downloads tab.
  await TvDetectionService.getInstance(forceTv: true);
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    tester.view.reset();
  });
}

/// The app's frame round [home]: theme, translations and the root shell.
Widget tvApp(Widget home, {GlobalKey<NavigatorState>? navigatorKey}) => RepaintBoundary(
  key: const ValueKey('tv-screen'),
  child: TranslationProvider(
    child: InputModeTracker(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        theme: monoTheme(MonoPalette.dark),
        builder: (context, child) => app.rootShell(child),
        home: home,
      ),
    ),
  ),
);

/// Every text on the screen can be read from the sofa: at least [KTv.textSmall] on the 1920 canvas, however the page
/// is scaled.
void expectReadable(WidgetTester tester) {
  final small = <String>[];
  for (final element in find.byType(RichText).evaluate()) {
    final box = element.renderObject! as RenderParagraph;
    final text = box.text.toPlainText();
    final style = box.text.style;
    if (text.trim().isEmpty || box.size.isEmpty || (style?.fontFamily ?? '').contains('Symbols')) continue;
    // How many canvas pixels one of its own pixels takes (the canvas and any enlargement are in the transform).
    final shown = tester.getRect(find.byElementPredicate((e) => e == element)).width / box.size.width;
    final scale = shown * KTv.designWidth / (tester.view.physicalSize.width / tester.view.devicePixelRatio);
    final size = (style?.fontSize ?? 14) * scale;
    if (size < KTv.textSmall - 0.01) small.add('"$text": $size');
  }
  expect(small, isEmpty);
}

/// Servers that refused this account.
class RefusingMultiServer extends MultiServerProvider {
  RefusingMultiServer(super.serverManager, super.aggregationService);

  List<({ServerId serverId, String displayName})> signIn = const [];
  List<({ServerId serverId, String displayName})> denied = const [];

  @override
  List<({ServerId serverId, String displayName})> get authErrorServers => signIn;

  @override
  List<({ServerId serverId, String displayName})> get accessDeniedServers => denied;
}

class _IdleBinder implements ActiveProfileBinder {
  @override
  void start({bool allowInitialPinPrompt = true}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The real [MainScreen] in its offline shell (Downloads and Settings).
class TvMainHarness {
  late final AppDatabase db;
  late final DownloadProvider downloads;
  late final DownloadManagerService manager;
  late final MultiServerManager servers;
  late final RefusingMultiServer multiServer;
  late final ProfileStack profiles;
  late final Directory directory;
  final navigatorKey = GlobalKey<NavigatorState>();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final routeObserver = RouteObserver<PageRoute<dynamic>>();
  late final PathProviderPlatform _paths;

  Future<void> setUp() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    DownloadStorageService.resetForTesting();
    directory = await Directory.systemTemp.createTemp('tv_main_');
    _paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProvider(directory);
    await SettingsService.getInstance();
    await DownloadStorageService.instance.initialize(SettingsService.instance);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    PlexApiCache.initialize(db);
    JellyfinApiCache.initialize(db);
    manager = DownloadManagerService(
      database: db,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => null,
    );
    downloads = DownloadProvider.forTesting(downloadManager: manager, database: db);
    await downloads.ensureInitialized();
    servers = MultiServerManager();
    final plain = testMultiServerProvider(servers);
    multiServer = RefusingMultiServer(servers, plain.aggregationService);
    plain.dispose();
    profiles = await ProfileStack.create(db: db);
  }

  Future<void> dispose() async {
    PathProviderPlatform.instance = _paths;
    await profiles.dispose();
    downloads.dispose();
    manager.dispose();
    multiServer.dispose();
    await db.close();
    DownloadStorageService.resetForTesting();
    if (directory.existsSync()) await directory.delete(recursive: true);
  }

  Widget widget() => MultiProvider(
    providers: [
      ChangeNotifierProvider<MultiServerProvider>.value(value: multiServer),
      ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
      ChangeNotifierProvider<ActiveProfileProvider>.value(value: profiles.active),
      Provider<PlexHomeService>.value(value: profiles.plexHome),
      Provider<ConnectionRegistry>.value(value: profiles.connections),
      Provider<ActiveProfileBinder>.value(value: _IdleBinder()),
      ChangeNotifierProvider(create: (_) => CompanionRemoteProvider()),
      ChangeNotifierProvider(create: (_) => CatalogSourcesProvider()),
      ChangeNotifierProvider(create: (_) => LibrariesProvider()),
      ChangeNotifierProvider(create: (_) => HiddenLibrariesProvider()),
    ],
    child: tvApp(
      Builder(
        builder: (context) => ProfileNavigationScope(
          navigatorKey: navigatorKey,
          routeObserver: routeObserver,
          mainScaffoldMessengerKey: messengerKey,
          child: const MainScreen(isOfflineMode: true, initialPromptHandled: true),
        ),
      ),
      navigatorKey: navigatorKey,
    ),
  );

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(widget());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Unmounts and lets the shell's timers run out.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  }
}
