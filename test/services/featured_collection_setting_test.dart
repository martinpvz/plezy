import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/featured_collection_choice.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/prefs.dart';

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
  });

  group('SettingsService.featuredCollection', () {
    test('is none by default', () async {
      final settings = await SettingsService.getInstance();
      expect(settings.read(SettingsService.featuredCollection), isNull);
    });

    test('keeps the server, id, title and library across a restart', () async {
      var settings = await SettingsService.getInstance();
      const choice = FeaturedCollectionChoice(
        serverId: 'srv-1',
        collectionId: '4242',
        title: 'Tendencias',
        libraryId: '3',
        libraryTitle: 'Películas',
      );
      await settings.write(SettingsService.featuredCollection, choice);
      expect(settings.read(SettingsService.featuredCollection), choice);

      BaseSharedPreferencesService.resetForTesting();
      SettingsService.resetForTesting();
      settings = await SettingsService.getInstance();
      final stored = settings.read(SettingsService.featuredCollection)!;
      expect(stored.serverId, 'srv-1');
      expect(stored.collectionId, '4242');
      expect(stored.title, 'Tendencias');
      expect(stored.libraryId, '3');
      expect(stored.key, 'srv-1:4242');
    });

    test('can be set back to none', () async {
      final settings = await SettingsService.getInstance();
      await settings.write(
        SettingsService.featuredCollection,
        const FeaturedCollectionChoice(serverId: 's', collectionId: 'c', title: 'T'),
      );
      await settings.write(SettingsService.featuredCollection, null);
      expect(settings.read(SettingsService.featuredCollection), isNull);
    });

    test('an incomplete stored value reads as none', () {
      expect(FeaturedCollectionChoice.fromJson({'serverId': 's'}), isNull);
      expect(FeaturedCollectionChoice.fromJson('nope'), isNull);
      expect(FeaturedCollectionChoice.fromJson({'serverId': '', 'collectionId': 'c', 'title': 't'}), isNull);
    });

    test('stays on this device: not exported', () {
      expect(SettingsService.portablePrefs.contains(SettingsService.featuredCollection), isFalse);
    });
  });
}
