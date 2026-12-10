import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/profile/profile_edit_view.dart';
import 'package:plezy/media/media_browser_dialect.dart';
import 'package:plezy/models/plex/plex_home_user.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/screens/profile/pin_entry_dialog.dart';
import 'package:plezy/screens/profile/profile_detail_screen.dart';
import 'package:plezy/screens/profile/profile_switch_screen.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';
import 'mem_registries.dart';

/// Kinora phone "Editar perfil" page and its entry from the profile picker.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('edit mode in the startup picker (requireSelection) opens the edit screen', (tester) async {
    final owner = Profile.local(id: 'owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
    final h = await _Harness.create(tester, locals: [owner]);
    await h.pump(tester, const ProfileSwitchScreen(requireSelection: true));

    await tester.tap(find.text(t.profiles.editProfiles));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Owner'));
    await _bounded(tester);

    expect(find.byType(KProfileEditView), findsOneWidget);
    expect(find.text(t.profiles.edit.title), findsOneWidget);
    expect(find.text(t.profiles.edit.changeAvatar), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('a Plex Home profile has a read-only name, no PIN switch and a sign-out button', (tester) async {
    final home = Profile.virtualPlexHome(
      connectionId: 'plex-account',
      homeUser: PlexHomeUser(
        id: 7,
        uuid: 'uuid-kid',
        title: 'Kid',
        thumb: '',
        hasPassword: false,
        restricted: false,
        updatedAt: null,
        admin: false,
        guest: false,
        protected: true,
      ),
    );
    final h = await _Harness.create(tester);
    await h.pump(tester, ProfileDetailScreen(profile: home));
    await _bounded(tester);

    final name = tester.widget<TextField>(find.byKey(const ValueKey('profile-edit-name')));
    expect(name.readOnly, isTrue);
    expect(name.controller!.text, 'Kid');
    expect(find.text(t.profiles.edit.managedByPlex), findsOneWidget);
    expect(find.text(t.profiles.edit.pinPlexOn), findsOneWidget);

    // The switch is inert: tapping its row opens no PIN dialog.
    await tester.tap(find.text(t.profiles.edit.pinLock));
    await _bounded(tester);
    expect(find.byType(PinEntryDialog), findsNothing);

    await tester.ensureVisible(find.text(t.profiles.edit.signOutPlex));
    expect(find.text(t.profiles.edit.signOutPlex), findsOneWidget);
    expect(find.text(t.profiles.edit.deleteProfile), findsNothing);
    expect(find.text(t.profiles.edit.plexFootnote), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('the PIN switch runs the set-PIN flow on and removes the PIN off; Change PIN needs it on', (
    tester,
  ) async {
    final owner = Profile.local(id: 'owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
    final h = await _Harness.create(tester, locals: [owner]);
    await h.pump(tester, ProfileDetailScreen(profile: owner));
    await _bounded(tester);

    expect(find.text(t.profiles.edit.pinLockOff), findsOneWidget);

    // Off: "Change PIN" is disabled.
    await tester.tap(find.text(t.profiles.edit.changePin));
    await _bounded(tester);
    expect(find.byType(PinEntryDialog), findsNothing);

    // On: set + confirm.
    await tester.tap(find.text(t.profiles.edit.pinLock));
    await _bounded(tester);
    await _enterPin(tester, '1234');
    await _enterPin(tester, '1234');
    expect(await _pinHash(h, 'owner'), isNotNull);
    expect(find.text(t.profiles.edit.pinLockOn), findsOneWidget);

    // Change PIN is live now.
    await tester.tap(find.text(t.profiles.edit.changePin));
    await _bounded(tester);
    expect(find.byType(PinEntryDialog), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(PinEntryDialog), matching: find.text(t.common.cancel)));
    await _bounded(tester);

    // Off again removes it.
    await tester.tap(find.text(t.profiles.edit.pinLock));
    await _bounded(tester);
    expect(await _pinHash(h, 'owner'), isNull);
    expect(find.text(t.profiles.edit.pinLockOff), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('"Listo" saves the new name; "Cancelar" leaves it alone', (tester) async {
    final owner = Profile.local(id: 'owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
    final h = await _Harness.create(tester, locals: [owner]);
    await h.pump(tester, ProfileDetailScreen(profile: owner));
    await _bounded(tester);

    await tester.enterText(find.byKey(const ValueKey('profile-edit-name')), 'Casa');
    await tester.tap(find.text(t.common.cancel));
    await _bounded(tester);
    expect((await h.registry.list()).single.displayName, 'Owner');

    await h.pump(tester, ProfileDetailScreen(profile: owner));
    await _bounded(tester);
    await tester.enterText(find.byKey(const ValueKey('profile-edit-name')), 'Casa');
    await tester.tap(find.byKey(const ValueKey('profile-edit-done')));
    await _bounded(tester);
    expect((await h.registry.list()).single.displayName, 'Casa');
    await h.dispose(tester);
  });

  testWidgets('servers: kind badge, "<product> · <user>", Default pill, menu makes default / removes', (tester) async {
    final owner = Profile.local(id: 'owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
    final jelly = JellyfinConnection(
      id: 'jf',
      baseUrl: 'https://jf.example.com',
      serverName: 'Casa JF',
      serverMachineId: 'machine-jf',
      userId: 'u1',
      userName: 'ana',
      accessToken: 'tok',
      deviceId: 'dev',
      dialect: MediaBrowserDialect.jellyfin,
      createdAt: DateTime(2026, 1, 1),
    );
    final other = JellyfinConnection(
      id: 'jf2',
      baseUrl: 'https://jf2.example.com',
      serverName: 'Oficina',
      serverMachineId: 'machine-jf2',
      userId: 'u2',
      userName: 'beto',
      accessToken: 'tok2',
      deviceId: 'dev',
      dialect: MediaBrowserDialect.jellyfin,
      createdAt: DateTime(2026, 1, 2),
    );
    final h = await _Harness.create(
      tester,
      locals: [owner],
      connections: [jelly, other],
      links: [
        const ProfileConnection(profileId: 'owner', connectionId: 'jf', userIdentifier: 'u1', isDefault: true),
        const ProfileConnection(profileId: 'owner', connectionId: 'jf2', userIdentifier: 'u2'),
      ],
    );
    await h.pump(tester, ProfileDetailScreen(profile: owner));
    await _bounded(tester);

    expect(find.text('Casa JF'), findsOneWidget);
    expect(find.text('Jellyfin · ana'), findsOneWidget);
    expect(find.text('Jellyfin · beto'), findsOneWidget);
    expect(find.text(t.profiles.edit.defaultBadge), findsOneWidget, reason: 'only the default carries the pill');
    expect(find.text(t.profiles.edit.addServer), findsOneWidget);

    await tester.ensureVisible(find.text('Oficina'));
    await tester.pump();
    await tester.tap(find.text('Oficina'));
    await _bounded(tester);
    expect(find.text(t.profiles.edit.useAsDefault), findsOneWidget);
    expect(find.text(t.profiles.edit.remove), findsOneWidget);
    await tester.tap(find.text(t.profiles.edit.useAsDefault));
    await _bounded(tester);
    final links = await h.links.listForProfile('owner');
    expect(links.singleWhere((l) => l.connectionId == 'jf2').isDefault, isTrue);
    await h.dispose(tester);
  });
}

Future<void> _bounded(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Types [pin] into the open PIN dialog (it submits at four digits).
Future<void> _enterPin(WidgetTester tester, String pin) async {
  await tester.enterText(find.descendant(of: find.byType(PinEntryDialog), matching: find.byType(TextField)), pin);
  await _bounded(tester);
}

Future<String?> _pinHash(_Harness h, String id) async =>
    (await h.registry.list()).singleWhere((p) => p.id == id).pinHash;

class _NoTimerPlexHome extends PlexHomeService {
  _NoTimerPlexHome({required super.connections, required super.profileConnections, required super.storage});

  @override
  Future<void> start() async {}
}

class _Harness {
  _Harness(this.registry, this.connections, this.links, this.plexHome, this.active, this.storage);

  final MemProfileRegistry registry;
  final ConnectionRegistry connections;
  final MemProfileConnectionRegistry links;
  final PlexHomeService plexHome;
  final ActiveProfileProvider active;
  final StorageService storage;

  static Future<_Harness> create(
    WidgetTester tester, {
    List<Profile> locals = const [],
    List<Connection> connections = const [],
    List<ProfileConnection> links = const [],
  }) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final registry = MemProfileRegistry(db, locals);
    final connectionRegistry = MemConnectionRegistry(db, connections);
    final linkRegistry = MemProfileConnectionRegistry(db, links);
    final storage = await StorageService.getInstance();
    final plexHome = _NoTimerPlexHome(
      connections: connectionRegistry,
      profileConnections: linkRegistry,
      storage: storage,
    );
    final active = ActiveProfileProvider(
      registry: registry,
      plexHome: plexHome,
      connections: connectionRegistry,
      profileConnections: linkRegistry,
      storage: storage,
    );
    addTearDown(() async {
      active.dispose();
      await plexHome.dispose();
      await db.close();
    });
    await active.initialize();
    return _Harness(registry, connectionRegistry, linkRegistry, plexHome, active, storage);
  }

  /// Phone: the Android theme platform makes the Kinora look apply.
  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            Provider<StorageService>.value(value: storage),
            Provider<ProfileRegistry>.value(value: registry),
            Provider<ProfileConnectionRegistry>.value(value: links),
            Provider<ConnectionRegistry>.value(value: connections),
            Provider<PlexHomeService>.value(value: plexHome),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: active),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark).copyWith(platform: TargetPlatform.android),
            home: Builder(
              builder: (context) => home is ProfileSwitchScreen
                  ? home
                  : Scaffold(
                      body: Center(
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => home)),
                          child: const Text('open'),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    if (home is ProfileSwitchScreen) {
      await tester.pumpAndSettle();
    } else {
      await tester.tap(find.text('open'));
    }
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }
}
