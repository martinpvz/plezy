import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/profile/profile_switch_screen.dart';
import '../tokens.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_page_route.dart';
import '../tv/tv_tokens.dart';

/// The names of the servers online now, in order (empty when none).
List<String> kTvOnlineServerNames(MultiServerProvider servers) => [
  for (final id in servers.onlineServerIds)
    if ((servers.getClientForServer(ServerId(id))?.serverName ?? '').isNotEmpty)
      servers.getClientForServer(ServerId(id))!.serverName!,
];

/// The active profile at the top of the TV settings list: avatar (or initial),
/// name, "Servidor: Casa · Cambiar perfil". Select opens the profile switcher.
/// Draws nothing while no profile is active.
class KTvSettingsProfileCard extends StatefulWidget {
  const KTvSettingsProfileCard({super.key, required this.node, required this.onKey});

  final FocusNode node;
  final FocusOnKeyEventCallback onKey;

  @override
  State<KTvSettingsProfileCard> createState() => _KTvSettingsProfileCardState();
}

class _KTvSettingsProfileCardState extends State<KTvSettingsProfileCard> {
  bool _focused = false;

  void _open() {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(kinoraTvAwareRoute<void>(builder: (_) => const ProfileSwitchScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.select<ActiveProfileProvider, Profile?>((p) => p.active);
    if (profile == null) return const SizedBox.shrink();
    final avatarUrl = context.select<ActiveProfileProvider, String?>((p) => p.avatarUrlFor(profile.id));
    final servers = context.select<MultiServerProvider, String>((s) => kTvOnlineServerNames(s).join(', '));
    final fg = _focused ? const Color(0xFF000000) : KColors.text;
    final sub = _focused ? const Color(0x99000000) : const Color(0x99FFFFFF);
    final line = [if (servers.isNotEmpty) t.tvSettings.serverName(name: servers), t.tvSettings.switchProfile];
    return KTvFocusable(
      focusNode: widget.node,
      ring: false,
      shadow: false,
      scrollIntoView: false,
      scale: 1.03,
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      semanticLabel: '${profile.displayName}. ${t.tvSettings.switchProfile}',
      onSelect: _open,
      onKeyEvent: widget.onKey,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused && mounted) {
          Scrollable.ensureVisible(context, alignment: 0, duration: const Duration(milliseconds: 120));
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x12FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(22)),
        ),
        child: Row(
          children: [
            ProfileAvatar(profile: profile, size: 64, avatarUrl: avatarUrl),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: KTv.textBody,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    line.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, color: sub),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
