import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../screens/profile/profile_switch_screen.dart';
import '../tokens.dart';
import 'avatar_ring.dart';
import 'settings_style.dart';

/// Active-profile card at the top of the phone Settings page: avatar in a
/// glass ring, name, profile kind, and "Change" opening the profile picker.
class KSettingsProfileCard extends StatelessWidget {
  const KSettingsProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = context.select<ActiveProfileProvider, Profile?>((p) => p.active);
    if (profile == null) return const SizedBox.shrink();
    final avatarUrl = context.select<ActiveProfileProvider, String?>((p) => p.avatarUrlFor(profile.id));
    final kind = profile.isPlexHome ? t.profiles.plexHomeAccount : t.profiles.kinoraLocalProfile;
    return KSettingsGroupBox(
      children: [
        KSettingsRow(
          leading: KAvatarRing(
            size: 62,
            inset: 7,
            child: ProfileAvatar(profile: profile, size: 48, avatarUrl: avatarUrl),
          ),
          title: Text(
            profile.displayName,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: KColors.text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(kind, style: const TextStyle(fontSize: 14, color: KColors.textTertiary)),
          value: Text(t.addServer.change),
          trailing: const SettingsChevron(),
          onTap: () => Navigator.of(
            context,
            rootNavigator: true,
          ).push(MaterialPageRoute<void>(builder: (_) => const ProfileSwitchScreen())),
        ),
      ],
    );
  }
}
