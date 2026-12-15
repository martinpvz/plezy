import '../services/storage_service.dart';
import '../utils/app_logger.dart';
import 'avatar_catalog.dart';
import 'profile_avatar_store.dart';
import 'profile_registry.dart';

/// Gives every pre-ownership imported photo (a file with no owner prefix) to
/// the profiles using it, then removes it.
///
/// [avatarKeys] is every known profile id -> its stored avatar key (local
/// profiles and Plex Home ones, whether or not currently loaded); [rebind]
/// persists a profile's new key. For each ownerless file:
///  * each profile whose key is `file:<name>` gets its own copy (so profiles
///    sharing one photo no longer share a file) and is rebound to it;
///  * nobody uses it: it is deleted. Attaching it to whichever profile opens
///    the picker first would hand one person's photo to another, which is the
///    leak this change removes.
///
/// The original is only deleted after every copy and rebind succeeded, so a
/// crash or failure leaves it for the next launch (idempotent). Returns the
/// number of legacy files fully processed.
Future<int> migrateLegacyProfileAvatars({
  required ProfileAvatarStore store,
  required Map<String, String?> avatarKeys,
  required Future<void> Function(String profileId, String newKey) rebind,
}) async {
  var done = 0;
  for (final name in await store.legacyFileNames()) {
    final legacyKey = ProfileAvatarKey.file(name);
    var ok = true;
    for (final entry in avatarKeys.entries) {
      if (entry.value != legacyKey) continue;
      try {
        await rebind(entry.key, await store.copyForOwner(name, entry.key));
      } catch (e) {
        appLogger.w('ProfileAvatarMigration: could not give a photo to its profile (${e.runtimeType})');
        ok = false;
      }
    }
    if (!ok) continue;
    try {
      await store.delete(name);
      done++;
    } catch (e) {
      appLogger.w('ProfileAvatarMigration: could not remove a legacy photo (${e.runtimeType})');
    }
  }
  return done;
}

/// Runs [migrateLegacyProfileAvatars] over every stored avatar key: local
/// profiles (database) and per-device Plex Home overrides (preferences). Reads
/// both sources before touching any file, and does nothing if a read fails, so
/// an unreadable profile can never make its photo look unused.
Future<int> adoptLegacyAvatarPhotos({
  required ProfileRegistry registry,
  required StorageService storage,
  ProfileAvatarStore? store,
}) async {
  final s = store ?? ProfileAvatarStore();
  if ((await s.legacyFileNames()).isEmpty) return 0;
  final local = {for (final p in await registry.list()) p.id: p.avatarKey};
  final device = storage.getAllProfileAvatarKeys();
  return migrateLegacyProfileAvatars(
    store: s,
    avatarKeys: {...device, ...local},
    rebind: (id, key) => local.containsKey(id) ? registry.setAvatarKey(id, key) : storage.setProfileAvatarKey(id, key),
  );
}
