import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../widgets/app_menu.dart';
import 'pressable.dart';
import 'sheet_menu.dart';
import 'tokens.dart';

/// One profile of the [KProfileMenuSheet] avatar strip.
class KProfileChoice {
  const KProfileChoice({required this.id, required this.name, required this.avatar, this.active = false});

  final String id;
  final String name;

  /// 64 px avatar (a `ProfileAvatar`, which draws the PIN lock badge itself).
  final Widget avatar;
  final bool active;
}

/// Kinora phone profile menu (mockup "Perfil"): "Who's watching?" with a
/// Manage button, a scrolling strip of every profile, then the shell
/// destinations, the tools, and sign out.
///
/// Values passed to [onSelected] are the ones the popup menu used
/// (`profile:<id>`, `manage_profiles`, `settings`, `watch_together`,
/// `companion_remote`, `logout` and the shell entries' own values), so a
/// single handler serves both presentations.
class KProfileMenuSheet extends StatelessWidget {
  const KProfileMenuSheet({super.key, required this.profiles, required this.onSelected, this.shellEntries = const []});

  final List<KProfileChoice> profiles;

  /// Library / Explore / Downloads entries from `kinoraShellMenuEntries`.
  final List<AppMenuItem<String>> shellEntries;
  final ValueChanged<String> onSelected;

  static const double avatarSize = 64;
  static const double _ringGap = 3;
  static const double _ringWidth = 2;
  static const double _ring = avatarSize + 2 * (_ringGap + _ringWidth);

  static const _hPad = EdgeInsets.symmetric(horizontal: 16);

  /// The tile names scale with the system font up to this factor (the strip
  /// below is sized from the same scaler, so a large font never overflows).
  static const double _maxNameScale = 1.3;
  static const double _nameSize = 12.5;
  static const double _nameLineHeight = 1.2;

  static TextScaler _nameScaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _maxNameScale);

  @override
  Widget build(BuildContext context) {
    return KSheetMenuBody(
      padding: const EdgeInsets.fromLTRB(0, 22, 0, 20),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  t.profiles.whoIsWatching,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: KColors.text,
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey('kprofile-manage'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected('manage_profiles'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    t.kinoraMenu.manage,
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 15, color: KColors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: _ring + 8 + (_nameScaler(context).scale(_nameSize) * _nameLineHeight).ceilToDouble() + 2,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: profiles.length,
            itemExtent: 80 + 4.0,
            itemBuilder: (context, i) =>
                _ProfileTile(choice: profiles[i], onTap: () => onSelected('profile:${profiles[i].id}')),
          ),
        ),
        if (shellEntries.isNotEmpty)
          Padding(
            padding: _hPad,
            child: KSheetGroup(
              key: const ValueKey('kprofile-shell-group'),
              children: [
                for (final e in shellEntries)
                  KSheetRow(
                    key: ValueKey('kprofile-row-${e.value}'),
                    icon: e.icon,
                    label: e.label ?? '',
                    chevron: true,
                    onTap: () => onSelected(e.value),
                  ),
              ],
            ),
          ),
        Padding(
          padding: _hPad,
          child: KSheetGroup(
            key: const ValueKey('kprofile-tools-group'),
            children: [
              KSheetRow(
                key: const ValueKey('kprofile-row-watch_together'),
                icon: Symbols.group_rounded,
                label: t.watchTogether.title,
                chevron: true,
                onTap: () => onSelected('watch_together'),
              ),
              KSheetRow(
                key: const ValueKey('kprofile-row-companion_remote'),
                icon: Symbols.phone_android_rounded,
                label: t.companionRemote.title,
                chevron: true,
                onTap: () => onSelected('companion_remote'),
              ),
              KSheetRow(
                key: const ValueKey('kprofile-row-settings'),
                icon: Symbols.settings_rounded,
                label: t.common.settings,
                chevron: true,
                onTap: () => onSelected('settings'),
              ),
            ],
          ),
        ),
        Padding(
          padding: _hPad,
          child: KSheetGroup(
            key: const ValueKey('kprofile-logout-group'),
            children: [
              KSheetRow(
                key: const ValueKey('kprofile-row-logout'),
                label: t.common.logout,
                destructive: true,
                centered: true,
                onTap: () => onSelected('logout'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({required this.choice, required this.onTap});

  final KProfileChoice choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = choice.active;
    return Align(
      alignment: Alignment.topCenter,
      child: Pressable(
        onTap: onTap,
        child: Semantics(
          button: true,
          selected: active,
          label: choice.name,
          excludeSemantics: true,
          child: SizedBox(
            width: 76,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: ValueKey(active ? 'kprofile-active-ring' : 'kprofile-ring-${choice.id}'),
                  width: KProfileMenuSheet._ring,
                  height: KProfileMenuSheet._ring,
                  padding: const EdgeInsets.all(KProfileMenuSheet._ringGap),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: active ? KColors.text : const Color(0x00FFFFFF),
                      width: KProfileMenuSheet._ringWidth,
                    ),
                  ),
                  child: choice.avatar,
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 72),
                  child: Text(
                    choice.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    textScaler: KProfileMenuSheet._nameScaler(context),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: KProfileMenuSheet._nameSize,
                      height: KProfileMenuSheet._nameLineHeight,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? KColors.text : KColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
