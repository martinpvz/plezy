import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../profiles/avatar_catalog.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';

/// Cache bucket every picker surface decodes at (tiles, preview, confirm), so
/// one decoded bitmap serves them all. 76 px tiles at 3x are 228 px, the 112 px
/// preview's 92 px photo is 276 px: both land in the 256 bucket's neighbourhood
/// and 256 is plenty sharp for them.
const int kAvatarPickerCacheSize = 256;

/// A round avatar for [avatarKey] (a catalog asset or an imported file), or,
/// for a null/unresolvable key, [profile]'s own picture (server photo or
/// initials) exactly as the rest of the app draws it.
class AvatarKeyCircle extends StatelessWidget {
  const AvatarKeyCircle({
    super.key,
    required this.avatarKey,
    required this.size,
    required this.profile,
    this.avatarUrl,
  });

  final String? avatarKey;
  final double size;

  /// Whose initials / server picture to fall back to.
  final Profile profile;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final provider = avatarKeyImageProvider(avatarKey, cacheSize: kAvatarPickerCacheSize);
    if (provider == null) {
      return ProfileAvatar(
        profile: profile.copyWith(avatarKey: null),
        size: size,
        avatarUrl: avatarUrl,
        showLockBadge: false,
      );
    }
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: Image(
          image: provider,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
          errorBuilder: (context, _, _) => ProfileAvatar(
            profile: profile.copyWith(avatarKey: null),
            size: size,
            avatarUrl: avatarUrl,
            showLockBadge: false,
          ),
        ),
      ),
    );
  }
}

/// Display name of an avatar key: the catalog name, "Your photo" for an
/// imported file, null for the account picture / initials.
String? avatarKeyName(String? avatarKey) => switch (ProfileAvatarKey.parse(avatarKey)) {
  CatalogAvatarKey(:final key) => KAvatarCatalog.nameFor(key),
  FileAvatarKey() => t.profiles.avatarPicker.customName,
  null => null,
};

/// What the "no override" avatar is called for [profile]: "Plex photo",
/// "Jellyfin photo" when [derivedUrl] is a server picture of that kind, else
/// "Initials".
String accountPhotoLabel(Profile profile, String? derivedUrl) {
  final url = derivedUrl ?? profile.avatarThumbUrl;
  if (url == null || url.isEmpty) return t.profiles.avatarPicker.initials;
  if (profile.isPlexHome) return t.profiles.avatarPicker.plexPhoto;
  // Jellyfin/Emby user pictures come from `/Users/{id}/Images/Primary`.
  if (url.contains('/Users/') && url.contains('/Images/Primary')) return t.profiles.avatarPicker.jellyfinPhoto;
  return t.profiles.avatarPicker.plexPhoto;
}
