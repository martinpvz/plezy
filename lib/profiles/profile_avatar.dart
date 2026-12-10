import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:material_symbols_icons/symbols.dart';

import '../utils/initials_palette.dart';
import '../utils/media_image_helper.dart';
import '../widgets/app_icon.dart';
import 'avatar_catalog.dart';
import 'profile.dart';
import 'profile_avatar_store.dart';

/// Decode widths shared by every avatar surface. Snapping to a fixed set means
/// the picker, the entry-flight overlay and the header (38/78/92/112 px on
/// phones) resolve to the same [ImageProvider], hence one image cache entry.
const List<int> kProfileAvatarCacheWidths = [128, 256, 512];

int snapProfileAvatarCacheSize(int cacheSize) {
  for (final w in kProfileAvatarCacheWidths) {
    if (cacheSize <= w) return w;
  }
  return kProfileAvatarCacheWidths.last;
}

/// THE image for a profile avatar: avatarKey (catalog asset / imported file) >
/// [derivedUrl] (falling back to [Profile.avatarThumbUrl]) > null (initials).
///
/// Equal inputs in the same size bucket return `==` providers.
ImageProvider? profileAvatarImageProvider(Profile profile, {String? derivedUrl, required int cacheSize}) {
  final width = snapProfileAvatarCacheSize(cacheSize);
  final own = avatarKeyImageProvider(profile.avatarKey, cacheSize: width);
  if (own != null) return own;
  final thumb = derivedUrl != null && derivedUrl.isNotEmpty ? derivedUrl : profile.avatarThumbUrl;
  if (thumb == null || thumb.isEmpty) return null;
  return MediaImageHelper.serverArtworkProvider(imageUrl: thumb, memWidth: width, memHeight: width);
}

/// Image of a persisted avatar key (`kinora:<key>` / `file:<name>`) in the
/// shared size bucket, or null for a null/malformed key or an unknown store
/// directory. The same provider [profileAvatarImageProvider] returns for a
/// profile carrying that key, so the avatar picker's tiles, its preview and
/// the profile surfaces all hit one image cache entry.
ImageProvider? avatarKeyImageProvider(String? avatarKey, {required int cacheSize}) =>
    _avatarKeyProvider(avatarKey, snapProfileAvatarCacheSize(cacheSize));

ImageProvider? _avatarKeyProvider(String? avatarKey, int width) {
  switch (ProfileAvatarKey.parse(avatarKey)) {
    case CatalogAvatarKey(:final key):
      return ResizeImage(AssetImage(KAvatarCatalog.assetPathFor(key)!), width: width, height: width);
    case FileAvatarKey(:final fileName):
      final dir = ProfileAvatarStore.cachedDirectoryPath;
      if (dir != null) return ResizeImage(FileImage(File(p.join(dir, fileName))), width: width, height: width);
      return null;
    case null:
      return null;
  }
}

/// The picture behind the profile picker's colour glow: [profile]'s avatar
/// (override or derived) decoded at [side] px (a handful: the picker stretches
/// it over the screen and lets bilinear sampling blur it). Deliberately not
/// bucketed, so the glow costs a few hundred bytes instead of a 128 px bitmap.
ImageProvider? profileAvatarGlowProvider(Profile profile, {String? derivedUrl, int side = 12}) {
  final own = _avatarKeyProvider(profile.avatarKey, side);
  if (own != null) return own;
  final thumb = derivedUrl != null && derivedUrl.isNotEmpty ? derivedUrl : profile.avatarThumbUrl;
  if (thumb == null || thumb.isEmpty) return null;
  return MediaImageHelper.serverArtworkProvider(imageUrl: thumb, memWidth: side, memHeight: side);
}

/// Warm the image cache for [profile]'s avatar at [cacheSize] (snapped).
Future<void> precacheProfileAvatar(BuildContext context, Profile profile, {String? derivedUrl, int cacheSize = 256}) {
  final provider = profileAvatarImageProvider(profile, derivedUrl: derivedUrl, cacheSize: cacheSize);
  if (provider == null) return Future.value();
  return precacheImage(provider, context, onError: (_, _) {});
}

class ProfileAvatar extends StatelessWidget {
  final Profile? profile;
  final double size;
  final bool showLockBadge;

  /// The derived picture for this profile (see [resolveProfileAvatarUrls]).
  ///
  /// Falls back to [Profile.avatarThumbUrl] when null.
  final String? avatarUrl;

  const ProfileAvatar({super.key, required this.profile, this.size = 40, this.showLockBadge = true, this.avatarUrl});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = profile;
    final lockBadgeSize = size * 0.34;
    final memCacheSize = (size * MediaQuery.devicePixelRatioOf(context)).round();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: SizedBox(width: size, height: size, child: _buildContent(theme, p, memCacheSize)),
          ),
          if (showLockBadge && p != null && p.isPinProtected)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: lockBadgeSize,
                height: lockBadgeSize,
                alignment: .center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: theme.colorScheme.surface, width: 1),
                ),
                child: AppIcon(
                  Symbols.lock_rounded,
                  fill: 1,
                  size: lockBadgeSize * 0.7,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeData theme, Profile? p, int memCacheSize) {
    if (p == null) {
      return Container(color: theme.colorScheme.surfaceContainerHighest);
    }
    final provider = profileAvatarImageProvider(p, derivedUrl: avatarUrl, cacheSize: memCacheSize);
    if (provider != null) {
      return Image(
        image: provider,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _initialFallback(theme, p),
        // Already decoded (cache hit): paint it straight away. Otherwise the
        // initials hold the spot and the photo fades in over them when its
        // first frame lands, instead of popping in.
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          return Stack(
            fit: StackFit.expand,
            children: [
              _initialFallback(theme, p),
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
                child: child,
              ),
            ],
          );
        },
      );
    }
    return _initialFallback(theme, p);
  }

  Widget _initialFallback(ThemeData theme, Profile p) {
    return Container(
      color: colorForName(p.displayName, theme),
      alignment: .center,
      child: Text(
        initialOf(p.displayName),
        style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: .w600, height: 1.0),
      ),
    );
  }
}
