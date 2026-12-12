import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/screens/settings/appearance_settings_screen.dart';
import 'package:plezy/screens/settings/general_settings_screen.dart';
import 'package:plezy/screens/settings/playback_settings_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';

/// Rows the Kinora phone cleanup hides: absent on a 390 dp phone, present on
/// a wide layout (tablet / desktop / TV keep everything).
void main() {
  const phone = Size(390, 4000);
  const wide = Size(1000, 4000);

  setUp(() async {
    // Tablet-sized windows get the Kinora phone layout too; these tests pin Plezy's.
    debugKinoraPhoneLayoutOverride = false;
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    PlatformDetector.debugSetIsDesktopOSOverride(true);
  });
  tearDown(() => debugKinoraPhoneLayoutOverride = null);
  tearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));

  // True: the Kinora phone layout on a tablet-sized window (an Android tablet).
  var tabletPhoneLayout = false;
  tearDown(() => tabletPhoneLayout = false);

  void useSize(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    debugKinoraPhoneLayoutOverride = tabletPhoneLayout ? true : (size.shortestSide < 600 ? null : false);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpAppearance(WidgetTester tester, Size size) async {
    useSize(tester, size);
    final supporter = SupporterService.forTesting(availability: SupporterAvailability.hidden);
    addTearDown(supporter.dispose);
    final theme = ThemeProvider(supporter: supporter);
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>.value(
        value: theme,
        child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const AppearanceSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String s) => find.text(s, skipOffstage: false);

  testWidgets('appearance: Theme, grid spacing and season posters are hidden on the phone', (tester) async {
    await pumpAppearance(tester, phone);
    expect(text(t.settings.theme), findsNothing);
    expect(text(t.settings.gridSpacing), findsNothing);
    expect(text(t.settings.showSeasonPostersOnTabs), findsNothing);
    // What stays.
    expect(text(t.settings.viewMode), findsOneWidget);
    expect(text(t.settings.libraryDensity), findsOneWidget);
    expect(text(t.settings.episodePosterMode), findsOneWidget);
  });

  testWidgets('appearance: Theme, grid spacing and season posters stay on wide layouts', (tester) async {
    await pumpAppearance(tester, wide);
    expect(text(t.settings.theme), findsOneWidget);
    expect(text(t.settings.gridSpacing), findsOneWidget);
    expect(text(t.settings.showSeasonPostersOnTabs), findsOneWidget);
  });

  testWidgets('playback: the large skip is hidden on touch platforms, shown on desktop', (tester) async {
    useSize(tester, wide);
    await tester.pumpWidget(MaterialApp(theme: monoTheme(MonoPalette.dark), home: const PlaybackSettingsScreen()));
    await tester.pumpAndSettle();
    expect(text(t.settings.smallSkipDuration), findsOneWidget);
    expect(text(t.settings.largeSkipDuration), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark).copyWith(platform: TargetPlatform.linux),
        home: const PlaybackSettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(text(t.settings.largeSkipDuration), findsOneWidget);
  });

  group('general', () {
    Future<void> pumpGeneral(WidgetTester tester, Size size) async {
      useSize(tester, size);
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final connections = ConnectionRegistry(database);
      final profileConnections = ProfileConnectionRegistry(database);
      final plexHome = PlexHomeService(
        connections: connections,
        profileConnections: profileConnections,
        plexHomeUserFetcher: (_) async => const [],
      );
      final activeProfile = ActiveProfileProvider(
        registry: ProfileRegistry(database),
        plexHome: plexHome,
        connections: connections,
        profileConnections: profileConnections,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        activeProfile.dispose();
        await plexHome.dispose();
        await database.close();
      });
      await tester.pumpWidget(
        ChangeNotifierProvider<ActiveProfileProvider>.value(
          value: activeProfile,
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const GeneralSettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Force TV mode is hidden on the phone', (tester) async {
      await pumpGeneral(tester, phone);
      expect(text(t.settings.forceTvMode), findsNothing);
    });

    testWidgets('Force TV mode shows on an Android tablet-sized window', (tester) async {
      tabletPhoneLayout = true;
      await pumpGeneral(tester, const Size(1280, 800));
      expect(text(t.settings.forceTvMode), findsOneWidget);
    });

    testWidgets('Force TV mode stays on wide layouts', (tester) async {
      await pumpGeneral(tester, wide);
      expect(text(t.settings.forceTvMode), findsOneWidget);
    });

    testWidgets('startup section offers the Kinora tab bar on the phone', (tester) async {
      await pumpGeneral(tester, phone);
      await tester.tap(find.text(t.settings.startupSection));
      await tester.pumpAndSettle();
      expect(find.text(t.navigation.movies), findsOneWidget);
      expect(find.text(t.navigation.shows), findsOneWidget);
      expect(find.text(t.common.search), findsOneWidget);
      expect(find.text(t.navigation.libraries), findsNothing);
      expect(find.text(t.navigation.explore), findsNothing);
      await tester.tap(find.text(t.navigation.shows));
      await tester.pumpAndSettle();
      expect(SettingsService.instance.read(SettingsService.startupSection), NavigationTabId.shows);
    });

    testWidgets('startup section keeps Libraries and Explore on wide layouts', (tester) async {
      await pumpGeneral(tester, wide);
      await tester.tap(find.text(t.settings.startupSection));
      await tester.pumpAndSettle();
      expect(find.text(t.navigation.libraries), findsOneWidget);
      expect(find.text(t.navigation.explore), findsOneWidget);
      expect(find.text(t.navigation.movies), findsNothing);
    });

    testWidgets('a stored Libraries shows as Home on the phone', (tester) async {
      await SettingsService.instance.write(SettingsService.startupSection, NavigationTabId.libraries);
      await pumpGeneral(tester, phone);
      expect(find.text(t.common.home), findsOneWidget);
      expect(find.text(t.navigation.libraries), findsNothing);
    });
  });
}
