import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar_migration.dart';
import 'package:plezy/profiles/profile_avatar_store.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 8, 8), ui.Paint()..color = const Color(0xFFFF0000));
  final image = await recorder.endRecording().toImage(8, 8);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory dir;
  late ProfileAvatarStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('plezy_avatar_owner_test_');
    dir = Directory('${root.path}/profile_avatars');
    store = ProfileAvatarStore(directory: dir);
  });
  tearDown(() => root.delete(recursive: true));

  List<String> filesOnDisk() => dir.existsSync() ? [for (final f in dir.listSync()) f.uri.pathSegments.last] : [];

  testWidgets('profile B does not see profile A\'s import', (tester) async {
    await tester.runAsync(() async {
      final a = await store.importCustom(await _png(), profileId: 'profile-a');
      final b = await store.importCustom(await _png(), profileId: 'profile-b');
      expect(await store.listCustom(profileId: 'profile-a'), [a]);
      expect(await store.listCustom(profileId: 'profile-b'), [b]);
      expect(await store.listCustom(profileId: 'profile-c'), isEmpty);
    });
  });

  testWidgets('an import that is deleted (cancelled) leaves no file', (tester) async {
    await tester.runAsync(() async {
      final key = await store.importCustom(await _png(), profileId: 'profile-a');
      expect(filesOnDisk(), hasLength(1));
      await store.delete(key.substring('file:'.length));
      expect(filesOnDisk(), isEmpty);
      expect(await store.listCustom(profileId: 'profile-a'), isEmpty);
    });
  });

  testWidgets('deleteAllFor removes only that profile\'s imports', (tester) async {
    await tester.runAsync(() async {
      await store.importCustom(await _png(), profileId: 'profile-a');
      await store.importCustom(await _png(), profileId: 'profile-a');
      final b = await store.importCustom(await _png(), profileId: 'profile-b');
      await store.deleteAllFor('profile-a');
      expect(await store.listCustom(profileId: 'profile-a'), isEmpty);
      expect(await store.listCustom(profileId: 'profile-b'), [b]);
      expect(filesOnDisk(), hasLength(1));
    });
  });

  group('legacy (ownerless) photos', () {
    late AppDatabase db;
    late ProfileRegistry registry;
    late StorageService storage;

    setUp(() async {
      resetSharedPreferencesForTest();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      registry = ProfileRegistry(db);
      storage = await StorageService.getInstance();
    });
    tearDown(() => db.close());

    Future<void> addProfile(String id, {String? avatarKey}) =>
        registry.upsert(Profile.local(id: id, displayName: id, avatarKey: avatarKey, createdAt: DateTime(2026, 1, 1)));

    Future<void> legacyFile(String name) async {
      await dir.create(recursive: true);
      await File('${dir.path}/$name').writeAsBytes([1, 2, 3]);
    }

    testWidgets('each user gets its own copy and the original goes; unused photos are dropped', (tester) async {
      await tester.runAsync(() async {
        await legacyFile('shared.png');
        await legacyFile('solo.png');
        await legacyFile('unused.png');
        await addProfile('a', avatarKey: 'file:shared.png');
        await addProfile('b', avatarKey: 'file:shared.png');
        await addProfile('c', avatarKey: 'file:solo.png');
        await addProfile('d', avatarKey: 'kinora:zorro');
        // A Plex Home profile (preference-backed) using one as well.
        await storage.setProfileAvatarKey('plexhome', 'file:solo.png');

        final done = await adoptLegacyAvatarPhotos(registry: registry, storage: storage, store: store);
        expect(done, 3);

        final byId = {for (final p in await registry.list()) p.id: p.avatarKey};
        expect(byId['d'], 'kinora:zorro', reason: 'catalog avatars are untouched');
        for (final id in ['a', 'b', 'c']) {
          final key = byId[id]!;
          expect(key, isNot(anyOf('file:shared.png', 'file:solo.png')));
          expect(ProfileAvatarStore.isOwnedBy(key.substring('file:'.length), id), isTrue);
          expect(await store.listCustom(profileId: id), [key], reason: 'only its own photo is listed');
        }
        expect(byId['a'], isNot(byId['b']), reason: 'profiles sharing a photo no longer share a file');
        final plexKey = storage.getProfileAvatarKey('plexhome')!;
        expect(ProfileAvatarStore.isOwnedBy(plexKey.substring('file:'.length), 'plexhome'), isTrue);

        // Four owned copies (a, b, c, plexhome); every ownerless file is gone.
        expect(filesOnDisk(), hasLength(4));
        expect(await store.legacyFileNames(), isEmpty);
        expect(await store.listCustom(profileId: 'd'), isEmpty);
      });
    });

    testWidgets('is idempotent and keeps the original when a rebind fails', (tester) async {
      await tester.runAsync(() async {
        await legacyFile('x.png');
        var fail = true;
        Future<void> rebind(String id, String key) async {
          if (fail) throw StateError('db busy');
        }

        expect(await migrateLegacyProfileAvatars(store: store, avatarKeys: {'a': 'file:x.png'}, rebind: rebind), 0);
        expect(await store.legacyFileNames(), ['x.png'], reason: 'kept for the next launch');

        fail = false;
        expect(await migrateLegacyProfileAvatars(store: store, avatarKeys: {'a': 'file:x.png'}, rebind: rebind), 1);
        expect(await store.legacyFileNames(), isEmpty);
        // A third run has nothing left to do.
        expect(await migrateLegacyProfileAvatars(store: store, avatarKeys: {}, rebind: rebind), 0);
      });
    });
  });
}
