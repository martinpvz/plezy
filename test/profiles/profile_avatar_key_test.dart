import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/models/plex/plex_home_user.dart';
import 'package:plezy/profiles/avatar_catalog.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar.dart';
import 'package:plezy/profiles/profile_avatar_store.dart';
import 'package:plezy/profiles/profile_merge.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/services/credential_vault.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';

Profile _local({String? avatarKey, String? thumb}) => Profile.local(
  id: 'local-1',
  displayName: 'Ana',
  avatarThumbUrl: thumb,
  avatarKey: avatarKey,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  setUp(resetSharedPreferencesForTest);

  group('catalog', () {
    test('has 30 avatars in 4 rows and every key has an asset file', () {
      expect(KAvatarCatalog.rows, hasLength(4));
      expect(KAvatarCatalog.keys, hasLength(30));
      for (final key in KAvatarCatalog.keys) {
        expect(File(KAvatarCatalog.assetPathFor(key)!).existsSync(), isTrue, reason: key);
        expect(KAvatarCatalog.nameFor(key), isNot(key == 'robot' ? '' : key.toUpperCase()));
      }
      expect(KAvatarCatalog.assetPathFor('nope'), isNull);
    });

    test('key parsing rejects malformed and path-escaping values', () {
      expect(ProfileAvatarKey.parse('kinora:zorro'), isA<CatalogAvatarKey>());
      expect(ProfileAvatarKey.parse('kinora:unknown'), isNull);
      expect(ProfileAvatarKey.parse('file:abc.png'), isA<FileAvatarKey>());
      expect(ProfileAvatarKey.parse('file:../x.png'), isNull);
      expect(ProfileAvatarKey.parse('file:'), isNull);
      expect(ProfileAvatarKey.parse(null), isNull);
      expect(ProfileAvatarKey.parse('zorro'), isNull);
    });
  });

  group('model and database', () {
    late AppDatabase db;
    late ProfileRegistry registry;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      registry = ProfileRegistry(db);
    });
    tearDown(() => db.close());

    test('copyWith and fromRow carry avatarKey', () {
      expect(_local(avatarKey: 'kinora:zorro').copyWith(avatarKey: 'kinora:gato').avatarKey, 'kinora:gato');
      final plex = Profile.fromRow(
        id: 'plex-home-a-b',
        kind: 'plex_home',
        displayName: 'P',
        avatarThumbUrl: null,
        avatarKey: 'kinora:oso',
        json: const {},
        sortOrder: 0,
        createdAt: DateTime(2026),
        lastUsedAt: null,
      );
      expect(plex.avatarKey, 'kinora:oso');
    });

    test('avatarKey round-trips through the registry and setAvatarKey', () async {
      await registry.upsert(_local(avatarKey: 'kinora:zorro'));
      expect((await registry.list()).single.avatarKey, 'kinora:zorro');

      await registry.setAvatarKey('local-1', 'file:abc.png');
      expect((await registry.list()).single.avatarKey, 'file:abc.png');

      await registry.rename('local-1', 'Renamed');
      expect((await registry.list()).single.avatarKey, 'file:abc.png');

      await registry.setAvatarKey('local-1', null);
      expect((await registry.list()).single.avatarKey, isNull);
    });

    test('v26 migration adds a nullable avatarKey column and keeps rows', () async {
      await db.close();
      final tempDir = await Directory.systemTemp.createTemp('plezy_db_v26_migration_test_');
      final file = File('${tempDir.path}/plezy_downloads.db');
      AppDatabase? seeded;
      AppDatabase? reopened;
      try {
        seeded = AppDatabase.forTesting(NativeDatabase(file));
        await ProfileRegistry(seeded).upsert(_local(thumb: 'https://x/y.png'));
        await seeded.customStatement('ALTER TABLE profiles DROP COLUMN avatar_key');
        await seeded.customStatement('PRAGMA user_version = 25');
        await seeded.close();
        seeded = null;

        reopened = AppDatabase.forTesting(NativeDatabase(file));
        final row = await reopened.select(reopened.profiles).getSingle();
        expect(row.id, 'local-1');
        expect(row.avatarThumbUrl, 'https://x/y.png');
        expect(row.avatarKey, isNull);
        await ProfileRegistry(reopened).setAvatarKey('local-1', 'kinora:panda');
        expect((await reopened.select(reopened.profiles).getSingle()).avatarKey, 'kinora:panda');
      } finally {
        await reopened?.close();
        await seeded?.close();
        CredentialVault.resetKeyForTesting();
        await tempDir.delete(recursive: true);
        db = AppDatabase.forTesting(NativeDatabase.memory());
      }
    });
  });

  test('Plex Home re-discovery keeps the stored avatarKey', () async {
    final storage = await StorageService.getInstance();
    final id = plexHomeProfileId(accountConnectionId: 'plex-1', homeUserUuid: '7b4af7a9f26254bd');
    await storage.setProfileAvatarKey(id, 'kinora:robot');

    List<Profile> discover() => mergeLocalWithPlexHome(
      locals: const [],
      plexHomeByConnectionId: {
        'plex-1': [
          PlexHomeUser(
            id: 1,
            uuid: '7b4af7a9f26254bd',
            title: 'Kid',
            thumb: 'https://plex.tv/a.png',
            hasPassword: false,
            restricted: false,
            updatedAt: null,
            admin: false,
            guest: false,
            protected: false,
          ),
        ],
      },
      connectionsById: {
        'plex-1': PlexAccountConnection(
          id: 'plex-1',
          accountToken: 't',
          clientIdentifier: 'c',
          accountLabel: 'Plex',
          createdAt: DateTime(2026, 1, 1),
        ),
      },
      storage: storage,
    );

    expect(discover().single.avatarKey, 'kinora:robot');
    expect(discover().single.avatarKey, 'kinora:robot'); // second discovery
    await storage.setProfileAvatarKey(id, null);
    expect(discover().single.avatarKey, isNull);
  });

  group('profileAvatarImageProvider', () {
    tearDown(() => ProfileAvatarStore.debugSetDirectoryPath(null));

    test('priority: avatarKey > derived url > thumb > null', () {
      final catalog = profileAvatarImageProvider(
        _local(avatarKey: 'kinora:zorro', thumb: 'https://t/x'),
        derivedUrl: 'https://d/x',
        cacheSize: 100,
      );
      expect(catalog, isA<ResizeImage>());
      expect(((catalog! as ResizeImage).imageProvider as AssetImage).assetName, 'assets/kinora/avatars/zorro.webp');

      ProfileAvatarStore.debugSetDirectoryPath('/tmp/av');
      final file = profileAvatarImageProvider(
        _local(avatarKey: 'file:a.png'),
        derivedUrl: 'https://d/x',
        cacheSize: 100,
      );
      expect(((file! as ResizeImage).imageProvider as FileImage).file.path, '/tmp/av/a.png');

      final derived = profileAvatarImageProvider(
        _local(thumb: 'https://t/x'),
        derivedUrl: 'https://d/x',
        cacheSize: 100,
      );
      expect(derived, isNotNull);
      expect(derived, isNot(equals(profileAvatarImageProvider(_local(thumb: 'https://t/x'), cacheSize: 100))));

      expect(profileAvatarImageProvider(_local(), cacheSize: 100), isNull);
      // Malformed key falls through to the derived picture.
      expect(profileAvatarImageProvider(_local(avatarKey: 'kinora:bogus'), cacheSize: 100), isNull);
    });

    test('sizes in the same bucket produce equal providers', () {
      final p = _local(avatarKey: 'kinora:gato');
      ImageProvider? at(int px) => profileAvatarImageProvider(p, cacheSize: px);
      // 78 and 92 and 112 logical px at 3x all land in 512; 78/2x and 112/2x in 256.
      expect(at(234), at(256));
      expect(at(256), at(224));
      expect(at(276), at(336));
      expect(at(114), at(128));
      expect(at(114), isNot(at(256)));
      expect(at(256).hashCode, at(200).hashCode);
      expect(at(4000), at(512));

      final net = _local(thumb: 'https://t/x');
      expect(profileAvatarImageProvider(net, cacheSize: 200), profileAvatarImageProvider(net, cacheSize: 250));
    });
  });

  group('ProfileAvatarStore', () {
    late Directory dir;
    late ProfileAvatarStore store;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('plezy_avatar_store_test_');
      store = ProfileAvatarStore(directory: Directory('${dir.path}/profile_avatars'));
    });
    tearDown(() => dir.delete(recursive: true));

    Future<Uint8List> makePng(int w, int h) async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, w / 2, h.toDouble()), ui.Paint()..color = const Color(0xFFFF0000));
      canvas.drawRect(ui.Rect.fromLTWH(w / 2, 0, w / 2, h.toDouble()), ui.Paint()..color = const Color(0xFF0000FF));
      final image = await recorder.endRecording().toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    }

    test('import crops to a centred square, resizes to 512, lists newest first and deletes', () async {
      await TestWidgetsFlutterBinding.ensureInitialized().runAsync(() async {
        final first = await store.importCustom(await makePng(60, 20), profileId: 'p1');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final second = await store.importCustom(await makePng(20, 40), profileId: 'p1');

        expect(first, startsWith('file:'));
        final name = first.substring('file:'.length);
        final bytes = await File('${dir.path}/profile_avatars/$name').readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final image = (await codec.getNextFrame()).image;
        expect((image.width, image.height), (512, 512));
        // 60x20 source: crop is the middle 20x20, i.e. left half red | right half blue.
        final raw = (await image.toByteData())!;
        int channel(int x, int y, int c) => raw.getUint8((y * 512 + x) * 4 + c); // 0=R 1=G 2=B
        expect(channel(100, 256, 0), greaterThan(200));
        expect(channel(100, 256, 2), lessThan(50));
        expect(channel(400, 256, 0), lessThan(50));
        expect(channel(400, 256, 2), greaterThan(200));
        image.dispose();

        expect(await store.listCustom(profileId: 'p1'), [second, first]);

        await store.delete(first.substring('file:'.length));
        expect(await store.listCustom(profileId: 'p1'), [second]);
      });
    });

    test('import keeps the given normalized crop square instead of the centre', () async {
      await TestWidgetsFlutterBinding.ensureInitialized().runAsync(() async {
        // 60x20, left half red | right half blue. Crop: the rightmost 20x20 (all blue).
        final key = await store.importCustom(
          await makePng(60, 20),
          profileId: 'p1',
          crop: const ui.Rect.fromLTRB(2 / 3, 0, 1, 1),
        );
        final bytes = await File('${dir.path}/profile_avatars/${key.substring('file:'.length)}').readAsBytes();
        final image = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
        expect((image.width, image.height), (512, 512));
        final raw = (await image.toByteData())!;
        int channel(int x, int y, int c) => raw.getUint8((y * 512 + x) * 4 + c);
        for (final x in [20, 256, 490]) {
          expect(channel(x, 256, 0), lessThan(50), reason: 'x=$x is blue');
          expect(channel(x, 256, 2), greaterThan(200), reason: 'x=$x is blue');
        }
        image.dispose();

        // An out-of-range rect is pulled back inside the picture, still square.
        final shifted = await ProfileAvatarStore.encodeSquarePng(
          await makePng(60, 20),
          crop: const ui.Rect.fromLTRB(0.9, -0.5, 1.9, 0.5),
        );
        final shiftedImage = (await (await ui.instantiateImageCodec(shifted)).getNextFrame()).image;
        expect((shiftedImage.width, shiftedImage.height), (512, 512));
        shiftedImage.dispose();
      });
    });

    test('huge pictures are decoded at a bounded size', () async {
      await TestWidgetsFlutterBinding.ensureInitialized().runAsync(() async {
        // 8192 x 64: far past maxDecodeSide on the long edge.
        final key = await store.importCustom(await makePng(8192, 64), profileId: 'p1');
        final bytes = await File('${dir.path}/profile_avatars/${key.substring('file:'.length)}').readAsBytes();
        final image = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
        expect((image.width, image.height), (512, 512));
        image.dispose();
      });
    });

    test('listCustom is empty when nothing was imported, delete ignores bad names', () async {
      expect(await store.listCustom(profileId: 'p1'), isEmpty);
      await store.delete('../escape.png');
    });
  });
}
