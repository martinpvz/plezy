import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/onboarding/plex_link_code.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_browser_dialect.dart';
import 'package:plezy/profiles/active_profile_binder.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/screens/profile/add_local_profile_screen.dart';
import 'package:plezy/screens/profile/borrow_connection_screen.dart';
import 'package:plezy/screens/settings/add_connection_screen.dart';
import 'package:plezy/screens/settings/add_jellyfin_screen.dart';
import 'package:plezy/screens/settings/add_plex_account_screen.dart';
import 'package:plezy/screens/settings/edit_jellyfin_connection_screen.dart';
import 'package:plezy/services/credential_vault.dart';
import 'package:plezy/services/jellyfin_auth_service.dart';
import 'package:plezy/services/jellyfin_lan_discovery_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';

/// The add-profile and add-server screens on a TV, through the real screens at
/// a TV's real size (1920 x 1080 at density 2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    CredentialVault.resetKeyForTesting();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  for (final locale in [AppLocale.en, AppLocale.es]) {
    group(locale.languageCode, () {
      setUpAll(() async => LocaleSettings.setLocale(locale));
      setUp(() => LocaleSettings.setLocaleSync(locale));

      testWidgets('new profile: name, PIN, Continue and Cancel', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(tester, const AddLocalProfileScreen());
        _expectTvLook();
        expect(_focused, 'AddLocalProfile:Name');

        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:SetPin');
        await _press(tester, LogicalKeyboardKey.select);
        for (var round = 0; round < 2; round++) {
          await _settle(tester);
          for (final digit in [
            LogicalKeyboardKey.digit1,
            LogicalKeyboardKey.digit2,
            LogicalKeyboardKey.digit3,
            LogicalKeyboardKey.digit4,
          ]) {
            await _press(tester, digit);
          }
        }
        await _settle(tester);
        expect(find.text(t.profiles.pinSet), findsOneWidget);
        expect(_focused, 'AddLocalProfile:SetPin');
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(_focused, 'AddLocalProfile:RemovePin');
        await _press(tester, LogicalKeyboardKey.select);
        expect(find.text(t.profiles.pinSet), findsNothing);
        expect(_focused, 'AddLocalProfile:SetPin');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:Continue');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:Cancel');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(_focused, 'AddLocalProfile:Cancel');
        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expect(_focused, 'KTvForm.back');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:Name');
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(_focused, 'KTvForm.back');

        // Select opens the keyboard; type the name.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:Name');
        await _press(tester, LogicalKeyboardKey.select);
        await tester.enterText(find.byType(TextField), 'Kids');
        await tester.pump();
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Kids');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddLocalProfile:Continue');
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect((await app.profiles.list()).single.displayName, 'Kids');
        expect(find.byType(AddConnectionScreen), findsOneWidget);
        _expectTvLook();
        await app.close(tester);
      });

      testWidgets('add connection: every way, in order', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(tester, AddConnectionScreen(targetProfile: _profile('Kids')));
        _expectTvLook();
        for (var i = 0; i < 3; i++) {
          expect(_focused, 'KTvAddConnection.$i');
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(_focused, 'KTvAddConnection.3');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'KTvAddConnection.3');
        await _press(tester, LogicalKeyboardKey.arrowUp);
        await _press(tester, LogicalKeyboardKey.arrowUp);
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect(find.byType(AddJellyfinScreen), findsOneWidget);
        _expectTvLook();
        await app.close(tester);
      });

      testWidgets('add Plex account: the link card', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(tester, const AddPlexAccountScreen());
        _expectTvLook();
        expect(tester.widget<KPlexLinkCode>(find.byType(KPlexLinkCode)).tv, isTrue);
        expect(_focused, 'KTvAddPlex.newCode');
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(_focused, 'KTvForm.back');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'KTvAddPlex.newCode');
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect(_focused, 'KTvAddPlex.newCode');
        await app.close(tester);
      });

      testWidgets('add Jellyfin: find the server, then sign in', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(
          tester,
          AddJellyfinScreen(
            targetProfile: _profile('Kids'),
            authServiceFactory: _auth,
            localDiscoveryFactory: () async => [
              DiscoveredJellyfinServer(
                address: 'http://10.0.0.2:8096',
                id: 'lan',
                name: 'Den',
                dialect: MediaBrowserDialect.jellyfin,
              ),
            ],
          ),
        );
        _expectTvLook();
        expect(_focused, 'AddJellyfin:Url');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddJellyfin:Discovered:lan');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddJellyfin:FindServer');

        // An empty address is refused.
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect(find.text(t.addServer.enterMediaBrowserUrlError(product: 'Jellyfin')), findsOneWidget);

        await _press(tester, LogicalKeyboardKey.arrowUp);
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        // A TV starts Quick Connect by itself.
        expect(find.text('123456'), findsOneWidget);
        expect(_focused, 'AddJellyfin:CancelQuickConnect');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddJellyfin:CancelQuickConnect');
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect(_focused, 'AddJellyfin:QuickConnect');
        for (final node in ['AddJellyfin:SignIn', 'AddJellyfin:Password', 'AddJellyfin:Username']) {
          await _press(tester, LogicalKeyboardKey.arrowUp);
          expect(_focused, node);
        }
        for (final node in ['AddJellyfin:Password', 'AddJellyfin:SignIn', 'AddJellyfin:QuickConnect']) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
          expect(_focused, node);
        }
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'AddJellyfin:QuickConnect');
        for (var i = 0; i < 4; i++) {
          await _press(tester, LogicalKeyboardKey.arrowUp);
        }
        expect(_focused, 'AddJellyfin:ChangeServer');

        // The user name is required.
        await tester.tap(find.text(t.addServer.signIn));
        await _settle(tester);
        expect(find.text(t.addServer.required), findsOneWidget);

        // With a name it asks the server, which here says no.
        tester.widgetList<TextField>(find.byType(TextField)).elementAt(1).controller!.text = 'papa';
        await tester.tap(find.text(t.addServer.signIn));
        await _settle(tester);
        expect(_requests, contains('/Users/AuthenticateByName'));

        await tester.tap(find.text(t.addServer.change));
        await _settle(tester);
        expect(_focused, 'AddJellyfin:Url');
        await app.close(tester);
      });

      testWidgets('edit connection: addresses and Save', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(tester, EditJellyfinConnectionScreen(connection: _jellyfin()));
        _expectTvLook();
        expect(find.byKey(const Key('tv_virtual_keyboard_panel')), findsNothing);
        expect(_focused, 'EditJellyfin:Urls');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'EditJellyfin:Save');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'EditJellyfin:Save');
        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expect(_focused, 'KTvForm.back');
        await _press(tester, LogicalKeyboardKey.arrowRight);
        // A later visit opens the in-app keyboard; Back closes it onto the field.
        if (_focused == 'TvVirtualKeyboard') await _press(tester, LogicalKeyboardKey.gameButtonB);
        expect(_focused, 'EditJellyfin:Urls');
        tester.widget<TextField>(find.byType(TextField)).controller!.clear();
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect(find.text(t.addServer.required), findsOneWidget);
        await app.close(tester);
      });

      testWidgets('borrow: the rows, and borrowing one', (tester) async {
        final app = await _Harness.create(tester);
        final source = _profile('Papa');
        await app.profiles.upsert(source);
        await app.profiles.upsert(_profile('Kids'));
        await app.connections.upsert(_jellyfin());
        await app.profileConnections.upsert(
          const ProfileConnection(profileId: 'Papa', connectionId: 'jf/user', userToken: 'x', userIdentifier: 'user'),
        );
        await app.pump(tester, BorrowConnectionScreen(targetProfile: _profile('Kids'), popOnSuccess: true));
        _expectTvLook();
        expect(_focused, 'KTvBorrow.0');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_focused, 'KTvBorrow.0');
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(_focused, 'KTvForm.back');
        await _press(tester, LogicalKeyboardKey.arrowDown);
        await _press(tester, LogicalKeyboardKey.select);
        await _settle(tester);
        expect((await app.profileConnections.listForProfile('Kids')).single.connectionId, 'jf/user');
        await app.close(tester);
      });

      testWidgets('borrow: nothing to borrow', (tester) async {
        final app = await _Harness.create(tester);
        await app.pump(tester, BorrowConnectionScreen(targetProfile: _profile('Kids')));
        _expectTvLook();
        expect(find.text(t.profiles.borrowEmpty), findsOneWidget);
        expect(_focused, 'KTvForm.back');
        await app.close(tester);
      });
    });
  }
}

final _requests = <String>[];

String? get _focused => FocusManager.instance.primaryFocus?.debugLabel;

void _expectTvLook() {
  for (final type in [AppBar, SliverAppBar, ListTile, OutlinedButton, FilledButton, TextButton, Card]) {
    expect(find.byType(type), findsNothing, reason: '$type is the old page');
  }
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Profile _profile(String id) => Profile.local(id: id, displayName: id, createdAt: DateTime(2026));

JellyfinConnection _jellyfin() => JellyfinConnection(
  id: 'jf/user',
  baseUrl: 'https://jellyfin.example',
  serverName: 'Casa',
  serverMachineId: 'jf',
  userId: 'user',
  userName: 'Papa',
  accessToken: 'token',
  deviceId: 'device',
  createdAt: DateTime(2026),
);

JellyfinConnectionAuthService _auth() => JellyfinConnectionAuthService(
  clientName: 'Kinora',
  clientVersion: 'test',
  deviceName: 'TV',
  testHttpClientFactory: () => MockClient((request) async {
    _requests.add(request.url.path);
    http.Response json(Object body) =>
        http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    return switch (request.url.path) {
      '/System/Info/Public' => json({'Id': 'srv', 'ServerName': 'Casa', 'Version': '10.9.0'}),
      '/QuickConnect/Enabled' => json(true),
      '/QuickConnect/Initiate' => json({'Code': '123456', 'Secret': 's'}),
      '/QuickConnect/Connect' => json({'Authenticated': false}),
      _ => http.Response('', 404),
    };
  }),
);

class _NoTimerPlexHomeService extends PlexHomeService {
  _NoTimerPlexHomeService({required super.connections, required super.profileConnections, required super.storage});

  @override
  Future<void> start() async {}

  @override
  Future<void> reloadFromStorage() async {}

  @override
  Future<void> hydrate() async {}
}

class _Binder implements ActiveProfileBinder {
  @override
  Future<void> rebindIfActive(String profileId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  _Harness(this.db, this.storage)
    : profiles = ProfileRegistry(db),
      connections = ConnectionRegistry(db),
      profileConnections = ProfileConnectionRegistry(db);

  final AppDatabase db;
  final StorageService storage;
  final ProfileRegistry profiles;
  final ConnectionRegistry connections;
  final ProfileConnectionRegistry profileConnections;
  late final PlexHomeService plexHome = _NoTimerPlexHomeService(
    connections: connections,
    profileConnections: profileConnections,
    storage: storage,
  );

  static Future<_Harness> create(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    return _Harness(db, await StorageService.getInstance());
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            Provider<ProfileRegistry>.value(value: profiles),
            Provider<ConnectionRegistry>.value(value: connections),
            Provider<ProfileConnectionRegistry>.value(value: profileConnections),
            Provider<PlexHomeService>.value(value: plexHome),
            Provider<ActiveProfileBinder>.value(value: _Binder()),
          ],
          child: InputModeTracker(
            child: MaterialApp(debugShowCheckedModeBanner: false, theme: monoTheme(MonoPalette.dark), home: home),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  }
}
