import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/loader.dart';
import 'package:plezy/kinora/onboarding/plex_link_code.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/splash/kinora_logo.dart';
import 'package:plezy/kinora/splash/launch_loading.dart';
import 'package:plezy/kinora/tv/onboarding/tv_connect_view.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/screens/auth_screen.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';

/// The sign-in on a TV, through the real screen and at a TV's real size
/// (1920 x 1080 at density 2: 960 dp wide), so nothing drawn outside the TV
/// canvas passes for its design size.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  testWidgets('once the code is approved the wait is the launch picture, at its launch size', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final connections = ConnectionRegistry(db);
    final profileConnections = ProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = PlexHomeService(
      connections: connections,
      profileConnections: profileConnections,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    addTearDown(plexHome.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            Provider<ConnectionRegistry>.value(value: connections),
            Provider<ProfileConnectionRegistry>.value(value: profileConnections),
            Provider<PlexHomeService>.value(value: plexHome),
          ],
          child: const MaterialApp(home: AuthScreen(initializeServices: false)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(KTvConnectView), findsOneWidget);

    // The code is approved on the phone.
    unawaited(tester.widget<KPlexLinkCode>(find.byType(KPlexLinkCode)).onTokenReceived('token'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    final loading = find.byType(KinoraLaunchLoading);
    expect(loading, findsOneWidget);
    expect(find.text(t.auth.waitingForAuth), findsNothing);
    expect(find.descendant(of: loading, matching: find.byType(Text)), findsNothing);
    final logo = tester.getRect(find.descendant(of: loading, matching: find.byType(KinoraLogo)));
    expect(logo.height, moreOrLessEquals(kLaunchLogoHeight, epsilon: 0.5));
    expect(logo.center, const Offset(480, 270));
    expect(tester.getSize(find.descendant(of: loading, matching: find.byType(KLoader))).height, lessThanOrEqualTo(24));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
