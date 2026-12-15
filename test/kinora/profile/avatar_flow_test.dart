import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/profile/avatar_confirm_screen.dart';
import 'package:plezy/kinora/profile/avatar_picker_screen.dart';
import 'package:plezy/kinora/profile/profile_style.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/media/media_browser_dialect.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/avatar_catalog.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar_store.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

/// Records `setAvatar` and serves just what the avatar screens read.
class _FakeProvider extends ChangeNotifier implements ActiveProfileProvider {
  _FakeProvider(this.list, {this.conns = const {}, this.links = const {}});

  List<Profile> list;
  final Map<String, Connection> conns;
  final Map<String, List<ProfileConnection>> links;
  final List<(String, String?)> calls = [];

  @override
  List<Profile> get profiles => list;

  @override
  Map<String, Connection> get connectionsById => conns;

  @override
  Map<String, List<ProfileConnection>> get connectionsByProfile => links;

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  Future<void> setAvatar(String profileId, String? avatarKey) async {
    calls.add((profileId, avatarKey));
    list = [for (final p in list) p.id == profileId ? p.copyWith(avatarKey: avatarKey) : p];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStore extends ProfileAvatarStore {
  _FakeStore(this.keys);

  final List<String> keys;
  final List<(Uint8List, ui.Rect?)> imports = [];
  final List<String> deleted = [];

  @override
  Future<String> importCustom(Uint8List bytes, {required String profileId, ui.Rect? crop}) async {
    imports.add((bytes, crop));
    final key = 'file:new${imports.length}.png';
    keys.insert(0, key);
    return key;
  }

  @override
  Future<List<String>> listCustom({required String profileId}) async => List.of(keys);

  @override
  Future<void> delete(String fileName) async {
    deleted.add(fileName);
    keys.remove('file:$fileName');
  }
}

JellyfinConnection _jellyfin() => JellyfinConnection(
  id: 'jf',
  baseUrl: 'https://jf.example.com',
  serverName: 'Casa',
  serverMachineId: 'machine',
  userId: 'u1',
  userName: 'ana',
  accessToken: 'tok',
  deviceId: 'dev',
  dialect: MediaBrowserDialect.jellyfin,
  createdAt: DateTime(2026, 1, 1),
);

Profile _profile(String id, String name, {String? avatarKey}) =>
    Profile.local(id: id, displayName: name, avatarKey: avatarKey, createdAt: DateTime(2026, 1, 1));

Future<void> _bounded(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

/// A host page whose button pushes [screen]; the push result lands in [result].
Future<void> _pumpHost(
  WidgetTester tester,
  _FakeProvider provider,
  Widget screen, {
  void Function(Object?)? result,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<ActiveProfileProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: monoTheme(MonoPalette.dark).copyWith(platform: TargetPlatform.android),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  final r = await Navigator.of(context).push<Object>(MaterialPageRoute(builder: (_) => screen));
                  result?.call(r);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _bounded(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    ProfileAvatarStore.debugSetDirectoryPath(null);
  });

  group('avatar picker', () {
    testWidgets('on a tablet the Save button sits in the 680 column; on a phone it spans the width', (tester) async {
      addTearDown(() => debugKinoraPhoneLayoutOverride = null);
      debugKinoraPhoneLayoutOverride = true;
      final owner = _profile('p1', 'Owner');
      await _pumpHost(tester, _FakeProvider([owner]), AvatarPickerScreen(profile: owner, store: _FakeStore([])));
      final save = find.byKey(const ValueKey('avatar-picker-save'));
      expect(tester.getSize(save).width, 450 - 40);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump();
      expect(tester.getSize(save).width, KTablet.contentMaxWidth - 40);
      expect(tester.getCenter(save).dx, closeTo(640, 0.01));
    });

    testWidgets('selecting a catalog avatar enables Save; Save + confirm applies it and closes the picker', (
      tester,
    ) async {
      final owner = _profile('p1', 'Owner');
      final provider = _FakeProvider([owner]);
      Object? popped = 'pending';
      await _pumpHost(
        tester,
        provider,
        AvatarPickerScreen(profile: owner, store: _FakeStore([])),
        result: (r) => popped = r,
      );

      // Every catalog row and its title is there, lazily built.
      expect(find.text(t.profiles.avatarPicker.title), findsOneWidget);
      expect(find.text(t.profiles.avatarPicker.mine), findsOneWidget);
      expect(find.text(KAvatarCatalog.rows.first.title), findsOneWidget);

      // Nothing changed: Save is inert.
      expect(tester.widget<KWhiteButton>(find.byKey(const ValueKey('avatar-picker-save'))).onTap, isNull);

      final zorro = find.byKey(const ValueKey('avatar-tile-kinora:zorro'));
      await tester.ensureVisible(zorro);
      await tester.tap(zorro);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('avatar-selected-ring')), findsOneWidget);
      expect(find.text('Owner · ${KAvatarCatalog.nameFor('zorro')}'), findsOneWidget);
      expect(tester.widget<KWhiteButton>(find.byKey(const ValueKey('avatar-picker-save'))).onTap, isNotNull);

      await tester.tap(find.byKey(const ValueKey('avatar-picker-save')));
      await _bounded(tester);
      expect(find.text(t.profiles.avatarPicker.confirmTitle), findsOneWidget);
      expect(find.text(t.profiles.avatarPicker.confirmSubtitle), findsOneWidget);
      expect(provider.calls, isEmpty, reason: 'nothing is saved before the confirmation');

      await tester.tap(find.byKey(const ValueKey('avatar-confirm-apply')));
      await _bounded(tester);
      expect(provider.calls, [('p1', 'kinora:zorro')]);
      expect(find.byType(AvatarPickerScreen), findsNothing);
      expect(popped, true);
    });

    testWidgets('"Ahora no" leaves the avatar alone and returns to the picker', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = _FakeProvider([owner]);
      await _pumpHost(tester, provider, AvatarPickerScreen(profile: owner, store: _FakeStore([])));
      final panda = find.byKey(const ValueKey('avatar-tile-kinora:panda'));
      await tester.ensureVisible(panda);
      await tester.tap(panda);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('avatar-picker-save')));
      await _bounded(tester);
      await tester.tap(find.text(t.profiles.avatarPicker.notNow));
      await _bounded(tester);
      expect(provider.calls, isEmpty);
      expect(find.byType(AvatarPickerScreen), findsOneWidget);
    });

    testWidgets('"Mis avatares": + picks, crops, imports with the crop and selects the new photo', (tester) async {
      final owner = _profile('p1', 'Owner');
      final store = _FakeStore(['file:old.png']);
      final picked = Uint8List.fromList([1, 2, 3]);
      const crop = Rect.fromLTRB(0.1, 0.2, 0.5, 0.6);
      var cropAsked = 0;
      await _pumpHost(
        tester,
        _FakeProvider([owner]),
        AvatarPickerScreen(
          profile: owner,
          store: store,
          pickImage: () async => picked,
          crop: (context, bytes) async {
            cropAsked++;
            expect(bytes, picked);
            return crop;
          },
        ),
      );

      // The user's existing photo is listed.
      expect(find.byKey(const ValueKey('avatar-tile-file:old.png')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('avatar-add-photo')));
      await _bounded(tester);
      expect(cropAsked, 1);
      expect(store.imports.single.$1, picked);
      expect(store.imports.single.$2, crop);
      // Newest first, and already the draft.
      expect(find.byKey(const ValueKey('avatar-tile-file:new1.png')), findsOneWidget);
      expect(find.text('Owner · ${t.profiles.avatarPicker.customName}'), findsOneWidget);
      expect(tester.widget<KWhiteButton>(find.byKey(const ValueKey('avatar-picker-save'))).onTap, isNotNull);
      final newest = tester.getTopLeft(find.byKey(const ValueKey('avatar-tile-file:new1.png'))).dx;
      final older = tester.getTopLeft(find.byKey(const ValueKey('avatar-tile-file:old.png'))).dx;
      expect(newest, lessThan(older));
    });

    testWidgets('an import that is then abandoned without saving is deleted', (tester) async {
      final owner = _profile('p1', 'Owner');
      final store = _FakeStore(['file:old.png']);
      await _pumpHost(
        tester,
        _FakeProvider([owner]),
        AvatarPickerScreen(
          profile: owner,
          store: store,
          pickImage: () async => Uint8List.fromList([1]),
          crop: (_, _) async => const Rect.fromLTRB(0, 0, 1, 1),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('avatar-add-photo')));
      await _bounded(tester);
      expect(store.keys, contains('file:new1.png'));

      await tester.binding.handlePopRoute();
      await _bounded(tester);

      expect(find.byType(AvatarPickerScreen), findsNothing);
      expect(store.deleted, ['new1.png'], reason: 'only this visit\'s import goes');
      expect(store.keys, ['file:old.png']);
    });

    testWidgets('an import that is saved is kept', (tester) async {
      final owner = _profile('p1', 'Owner');
      final store = _FakeStore([]);
      await _pumpHost(
        tester,
        _FakeProvider([owner]),
        AvatarPickerScreen(
          profile: owner,
          store: store,
          pickImage: () async => Uint8List.fromList([1]),
          crop: (_, _) async => const Rect.fromLTRB(0, 0, 1, 1),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('avatar-add-photo')));
      await _bounded(tester);
      await tester.tap(find.byKey(const ValueKey('avatar-picker-save')));
      await _bounded(tester);
      await tester.tap(find.byKey(const ValueKey('avatar-confirm-apply')));
      await _bounded(tester);

      expect(find.byType(AvatarPickerScreen), findsNothing);
      expect(store.deleted, isEmpty);
      expect(store.keys, ['file:new1.png']);
    });

    testWidgets('cancelling the crop (or the picker) imports nothing', (tester) async {
      final owner = _profile('p1', 'Owner');
      final store = _FakeStore([]);
      await _pumpHost(
        tester,
        _FakeProvider([owner]),
        AvatarPickerScreen(
          profile: owner,
          store: store,
          pickImage: () async => Uint8List.fromList([1]),
          crop: (_, _) async => null,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('avatar-add-photo')));
      await _bounded(tester);
      expect(store.imports, isEmpty);
    });

    testWidgets('deleting an imported avatar resets every profile that uses it', (tester) async {
      final owner = _profile('p1', 'Owner', avatarKey: 'file:a.png');
      final kids = _profile('p2', 'Kids', avatarKey: 'file:a.png');
      final guest = _profile('p3', 'Guest', avatarKey: 'kinora:panda');
      final provider = _FakeProvider([owner, kids, guest]);
      final store = _FakeStore(['file:a.png']);
      await _pumpHost(tester, provider, AvatarPickerScreen(profile: owner, store: store));

      await tester.longPress(find.byKey(const ValueKey('avatar-tile-file:a.png')));
      await _bounded(tester);
      await tester.tap(find.text(t.profiles.avatarPicker.delete));
      await _bounded(tester);

      // The confirmation says who is affected.
      expect(find.text(t.profiles.avatarPicker.deleteTitle), findsOneWidget);
      expect(find.textContaining('Owner, Kids'), findsOneWidget);
      await tester.tap(find.text(t.profiles.avatarPicker.delete).last);
      await _bounded(tester);

      expect(provider.calls, [('p1', null), ('p2', null)]);
      expect(store.deleted, ['a.png']);
      expect(find.byKey(const ValueKey('avatar-tile-file:a.png')), findsNothing);
      // The one that was current is now "no override": nothing left to save.
      expect(tester.widget<KWhiteButton>(find.byKey(const ValueKey('avatar-picker-save'))).onTap, isNull);
    });

    testWidgets('an unused imported avatar is deleted after a plain confirmation', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = _FakeProvider([owner]);
      final store = _FakeStore(['file:a.png']);
      await _pumpHost(tester, provider, AvatarPickerScreen(profile: owner, store: store));
      await tester.longPress(find.byKey(const ValueKey('avatar-tile-file:a.png')));
      await _bounded(tester);
      await tester.tap(find.text(t.profiles.avatarPicker.delete));
      await _bounded(tester);
      expect(find.text(t.profiles.avatarPicker.deleteMessage), findsOneWidget);
      await tester.tap(find.text(t.profiles.avatarPicker.delete).last);
      await _bounded(tester);
      expect(provider.calls, isEmpty);
      expect(store.deleted, ['a.png']);
    });
  });

  group('also change it on Jellyfin', () {
    _FakeProvider withJellyfin(Profile p) => _FakeProvider(
      [p],
      conns: {'jf': _jellyfin()},
      links: {
        p.id: [ProfileConnection(profileId: p.id, connectionId: 'jf', userIdentifier: 'u1', isDefault: true)],
      },
    );

    testWidgets('off by default: the switch starts off and saving uploads nothing', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = withJellyfin(owner);
      var uploads = 0;
      await _pumpHost(
        tester,
        provider,
        AvatarConfirmScreen(
          profile: owner,
          fromKey: null,
          toKey: 'kinora:zorro',
          bytesFor: (key) async => Uint8List.fromList([1]),
          uploader: (c, png) async => uploads++,
        ),
      );
      expect(tester.widget<KSettingsSwitch>(find.byType(KSettingsSwitch)).value, isFalse);
      await tester.tap(find.byKey(const ValueKey('avatar-confirm-apply')));
      await _bounded(tester);
      expect(provider.calls, [('p1', 'kinora:zorro')]);
      expect(uploads, 0);
    });

    testWidgets('the switch is off again each time the screen opens, even after being turned on', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = withJellyfin(owner);
      Widget screen() => AvatarConfirmScreen(profile: owner, fromKey: null, toKey: 'kinora:zorro');
      await _pumpHost(tester, provider, screen());
      await tester.tap(find.text(t.profiles.avatarPicker.alsoJellyfin));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<KSettingsSwitch>(find.byType(KSettingsSwitch)).value, isTrue);
      await tester.tap(find.text(t.profiles.avatarPicker.notNow));
      await _bounded(tester);
      await tester.tap(find.text('open'));
      await _bounded(tester);
      expect(tester.widget<KSettingsSwitch>(find.byType(KSettingsSwitch)).value, isFalse);
    });

    testWidgets('switched on: the avatar is saved, then uploaded to the profile\'s Jellyfin server', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = withJellyfin(owner);
      final uploads = <(String, Uint8List)>[];
      Object? popped;
      await _pumpHost(
        tester,
        provider,
        AvatarConfirmScreen(
          profile: owner,
          fromKey: null,
          toKey: 'kinora:zorro',
          bytesFor: (key) async => Uint8List.fromList([9, 9, 9]),
          uploader: (c, png) async => uploads.add((c.id, png)),
        ),
        result: (r) => popped = r,
      );
      expect(find.text(t.profiles.avatarPicker.alsoJellyfin), findsOneWidget);
      await tester.tap(find.text(t.profiles.avatarPicker.alsoJellyfin));
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.byKey(const ValueKey('avatar-confirm-apply')));
      await _bounded(tester);

      expect(provider.calls, [('p1', 'kinora:zorro')]);
      expect(uploads.single.$1, 'jf');
      expect(uploads.single.$2, orderedEquals([9, 9, 9]));
      expect(popped, true);
    });

    testWidgets('no Jellyfin connection: no switch and no upload', (tester) async {
      final owner = _profile('p1', 'Owner');
      await _pumpHost(
        tester,
        _FakeProvider([owner]),
        AvatarConfirmScreen(
          profile: owner,
          fromKey: null,
          toKey: 'kinora:zorro',
          uploader: (c, png) async => fail('must not upload'),
        ),
      );
      expect(find.text(t.profiles.avatarPicker.alsoJellyfin), findsNothing);
    });

    testWidgets('a failed upload keeps the local avatar, does not block, and shows a snackbar', (tester) async {
      final owner = _profile('p1', 'Owner');
      final provider = withJellyfin(owner);
      Object? popped;
      await _pumpHost(
        tester,
        provider,
        AvatarConfirmScreen(
          profile: owner,
          fromKey: null,
          toKey: 'kinora:zorro',
          bytesFor: (key) async => Uint8List.fromList([1]),
          uploader: (c, png) async => throw Exception('401'),
        ),
        result: (r) => popped = r,
      );
      await tester.tap(find.text(t.profiles.avatarPicker.alsoJellyfin));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('avatar-confirm-apply')));
      await _bounded(tester);

      expect(provider.calls, [('p1', 'kinora:zorro')], reason: 'the local avatar is kept');
      expect(popped, true, reason: 'the failure did not hold the screen back');
      expect(find.text(t.profiles.avatarPicker.jellyfinFailed), findsOneWidget);
    });
  });
}
