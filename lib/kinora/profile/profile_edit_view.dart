import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../connection/connection.dart';
import '../../connection/connection_registry.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_backend.dart';
import '../../models/plex/plex_home_user.dart';
import '../../profiles/plex_home_service.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../profiles/profile_connection.dart';
import '../../profiles/profile_connection_registry.dart';
import '../../profiles/profile_merge.dart';
import '../../widgets/app_icon.dart';
import '../pressable.dart';
import '../settings/avatar_ring.dart';
import '../settings/settings_style.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';
import 'profile_style.dart';

/// Kinora phone "Editar perfil" page. Purely presentational: every action is a
/// callback into `ProfileDetailScreen`, which owns the logic (rename, PIN,
/// connections, delete) that the TV and desktop pages share.
class KProfileEditView extends StatelessWidget {
  const KProfileEditView({
    super.key,
    required this.profile,
    required this.avatarUrl,
    required this.nameController,
    required this.onCancel,
    required this.onDone,
    required this.onChangeAvatar,
    required this.onPinChanged,
    required this.onChangePin,
    required this.onAddServer,
    required this.onSetDefault,
    required this.onRemoveConnection,
    required this.onShowLink,
    required this.onDelete,
    required this.onSignOutPlex,
  });

  final Profile profile;
  final String? avatarUrl;
  final TextEditingController nameController;
  final VoidCallback onCancel;
  final VoidCallback onDone;
  final VoidCallback onChangeAvatar;

  /// The PIN switch (local profiles): true runs the set-PIN flow, false removes the PIN.
  final ValueChanged<bool> onPinChanged;
  final VoidCallback onChangePin;
  final VoidCallback onAddServer;
  final ValueChanged<ProfileConnection> onSetDefault;
  final void Function(ProfileConnection link, Connection connection) onRemoveConnection;
  final VoidCallback onShowLink;
  final VoidCallback onDelete;
  final VoidCallback onSignOutPlex;

  static const double _ringSize = 112;
  static const double _photoSize = 92;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final gutters = kinoraSettingsGutters(context);
    final isLocal = profile.isLocal;
    final pinOn = profile.isPinProtected;

    return Scaffold(
      backgroundColor: KColors.bg,
      body: KProfileBackground(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(10 + gutters.left, top + 8, 16 + gutters.right, 4),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    SizedBox(
                      width: 88,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: KTextButton(label: t.common.cancel, onTap: onCancel),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        t.profiles.edit.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KText.section.copyWith(fontSize: 17),
                      ),
                    ),
                    SizedBox(
                      width: 88,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: KWhiteButton(
                          key: const ValueKey('profile-edit-done'),
                          label: t.profiles.edit.done,
                          onTap: onDone,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(gutters.left, 0, gutters.right, bottom + 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    _AvatarBlock(profile: profile, avatarUrl: avatarUrl, onTap: onChangeAvatar),
                    KSettingsHeader(t.profiles.edit.nameSection),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: KSettings.groupMarginH),
                      child: _NameField(
                        controller: nameController,
                        readOnly: !isLocal,
                        hint: isLocal ? null : t.profiles.edit.managedByPlex,
                        onSubmitted: onDone,
                      ),
                    ),
                    KSettingsHeader(t.profiles.edit.securitySection),
                    KSettingsGroupBox(
                      children: [
                        KSettingsRow(
                          icon: Symbols.lock_rounded,
                          title: Text(t.profiles.edit.pinLock),
                          subtitle: Text(
                            isLocal
                                ? (pinOn ? t.profiles.edit.pinLockOn : t.profiles.edit.pinLockOff)
                                : (pinOn ? t.profiles.edit.pinPlexOn : t.profiles.edit.pinPlexOff),
                          ),
                          enabled: isLocal,
                          trailing: KSettingsSwitch(value: pinOn, onChanged: isLocal ? onPinChanged : null),
                          onTap: isLocal ? () => onPinChanged(!pinOn) : null,
                        ),
                        KSettingsRow(
                          icon: Symbols.password_rounded,
                          title: Text(t.profiles.edit.changePin),
                          trailing: const SettingsChevron(),
                          enabled: isLocal && pinOn,
                          onTap: onChangePin,
                        ),
                      ],
                    ),
                    KSettingsHeader(t.profiles.edit.serversSection),
                    KProfileServersGroup(
                      profile: profile,
                      onAdd: onAddServer,
                      onSetDefault: onSetDefault,
                      onRemove: onRemoveConnection,
                    ),
                    const SizedBox(height: 22),
                    KSettingsGroupBox(
                      children: [
                        KSettingsRow(
                          icon: Symbols.link_rounded,
                          title: Text(t.profiles.edit.directLink),
                          trailing: const SettingsChevron(),
                          onTap: onShowLink,
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    if (isLocal || profile.parentConnectionId != null)
                      Center(
                        child: KTextButton(
                          key: const ValueKey('profile-edit-destructive'),
                          label: isLocal ? t.profiles.edit.deleteProfile : t.profiles.edit.signOutPlex,
                          color: KSettings.destructive,
                          onTap: isLocal ? onDelete : onSignOutPlex,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 2, 32, 0),
                      child: Text(
                        isLocal ? t.profiles.edit.deleteFootnote : t.profiles.edit.plexFootnote,
                        textAlign: TextAlign.center,
                        style: KSettings.subtitle.copyWith(color: KSettings.footer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 112 glass ring around the 92 photo, a white pencil badge at its
/// bottom-right and "Cambiar avatar" below. Ring, badge and label all open the picker.
class _AvatarBlock extends StatelessWidget {
  const _AvatarBlock({required this.profile, required this.avatarUrl, required this.onTap});

  final Profile profile;
  final String? avatarUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: t.profiles.edit.changeAvatar,
      child: Pressable(
        key: const ValueKey('profile-edit-avatar'),
        onTap: onTap,
        child: Column(
          children: [
            SizedBox.square(
              dimension: KProfileEditView._ringSize,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  KAvatarRing(
                    size: KProfileEditView._ringSize,
                    inset: 10,
                    child: ProfileAvatar(
                      profile: profile,
                      size: KProfileEditView._photoSize,
                      avatarUrl: avatarUrl,
                      showLockBadge: false,
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFFFFF),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 2))],
                      ),
                      child: const Center(
                        child: AppIcon(Symbols.edit_rounded, size: 17, fill: 1, color: Color(0xFF000000)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              t.profiles.edit.changeAvatar,
              style: KText.body.copyWith(fontSize: 15, fontWeight: FontWeight.w500, color: KColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Capsule text field (radius 16, white 8 %). With a [hint] it is read-only
/// and shows the hint at its trailing edge (Plex Home: "Lo administra Plex").
class _NameField extends StatelessWidget {
  const _NameField({required this.controller, required this.readOnly, required this.onSubmitted, this.hint});

  final TextEditingController controller;
  final bool readOnly;
  final String? hint;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(color: Color(0x14FFFFFF), borderRadius: BorderRadius.all(Radius.circular(16))),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('profile-edit-name'),
              controller: controller,
              readOnly: readOnly,
              enableInteractiveSelection: !readOnly,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => onSubmitted(),
              cursorColor: KColors.text,
              style: KText.body.copyWith(fontSize: 16, color: readOnly ? KColors.textSecondary : KColors.text),
              decoration: const InputDecoration.collapsed(hintText: null),
            ),
          ),
          if (hint != null) ...[
            const SizedBox(width: 10),
            Text(hint!, style: KSettings.valueText.copyWith(fontSize: 14)),
          ],
        ],
      ),
    );
  }
}

/// The "servers of this profile" group: one row per connection, a menu on tap
/// ("Usar por defecto", "Quitar") and a last "Agregar servidor" row.
///
/// Streams are created once (see `_ConnectionsList` in `ProfileDetailScreen`,
/// which has the same wiring): building them inside `build` would resubscribe
/// on every keystroke of the name field.
class KProfileServersGroup extends StatefulWidget {
  const KProfileServersGroup({
    super.key,
    required this.profile,
    required this.onAdd,
    required this.onSetDefault,
    required this.onRemove,
  });

  final Profile profile;
  final VoidCallback onAdd;
  final ValueChanged<ProfileConnection> onSetDefault;
  final void Function(ProfileConnection link, Connection connection) onRemove;

  @override
  State<KProfileServersGroup> createState() => _KProfileServersGroupState();
}

class _KProfileServersGroupState extends State<KProfileServersGroup> {
  Stream<List<ProfileConnection>>? _links;
  Stream<Map<String, List<PlexHomeUser>>>? _home;
  Map<String, List<PlexHomeUser>>? _homeInitial;
  Stream<List<Connection>>? _connections;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _links ??= context.read<ProfileConnectionRegistry>().watchForProfile(widget.profile.id);
    final plexHome = context.read<PlexHomeService>();
    _home ??= plexHome.stream;
    _homeInitial ??= plexHome.current;
    _connections ??= context.read<ConnectionRegistry>().watchConnections();
  }

  Future<void> _menu(ProfileConnection link, Connection connection) async {
    final action = await showKSheet<String>(
      context,
      builder: (sheetContext) => KSheetMenuBody(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
            child: Text(
              connection.displayLabel,
              style: KText.title.copyWith(fontSize: 18),
              textAlign: TextAlign.center,
            ),
          ),
          KSheetGroup(
            children: [
              if (!link.isDefault)
                KSheetRow(
                  icon: Symbols.star_rounded,
                  label: t.profiles.edit.useAsDefault,
                  onTap: () => Navigator.of(sheetContext).pop('default'),
                ),
              KSheetRow(
                icon: Symbols.delete_rounded,
                label: t.profiles.edit.remove,
                destructive: true,
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'default':
        widget.onSetDefault(link);
      case 'remove':
        widget.onRemove(link, connection);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    return StreamBuilder<List<ProfileConnection>>(
      stream: _links,
      builder: (context, linkSnap) {
        final links = linkSnap.data ?? const <ProfileConnection>[];
        return StreamBuilder<Map<String, List<PlexHomeUser>>>(
          stream: _home,
          initialData: _homeInitial,
          builder: (context, homeSnap) {
            final homeCache = homeSnap.data ?? const <String, List<PlexHomeUser>>{};
            return StreamBuilder<List<Connection>>(
              stream: _connections,
              builder: (context, connSnap) {
                final byId = {for (final c in connSnap.data ?? const <Connection>[]) c.id: c};
                // A Plex Home profile owns its parent account implicitly (no
                // join row, and it can only leave by signing out of Plex).
                final parent = profile.isPlexHome ? byId[profile.parentConnectionId] : null;
                final visible = visibleProfileConnections(profile, links);
                final rows = <Widget>[
                  if (parent != null)
                    KSettingsRow(
                      key: ValueKey('profile-server-${parent.id}'),
                      leading: _KindBadge(parent.backend),
                      title: Text(parent.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${_product(parent)} · ${profile.displayName}'),
                    ),
                  for (final link in visible)
                    if (byId[link.connectionId] case final connection?)
                      KSettingsRow(
                        key: ValueKey('profile-server-${connection.id}'),
                        leading: _KindBadge(connection.backend),
                        title: Text(connection.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${_product(connection)} · ${_userLabel(connection, link, homeCache)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: link.isDefault ? const _DefaultPill() : null,
                        onTap: () => unawaited(_menu(link, connection)),
                      ),
                  KSettingsRow(
                    key: const ValueKey('profile-add-server'),
                    icon: Symbols.add_rounded,
                    title: Text(t.profiles.edit.addServer),
                    onTap: widget.onAdd,
                  ),
                ];
                final hasConnections = parent != null || visible.any((l) => byId.containsKey(l.connectionId));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KSettingsGroupBox(children: rows),
                    if (!hasConnections && linkSnap.connectionState != ConnectionState.waiting)
                      KSettingsFooter(t.profiles.noConnectionsHint),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  static String _product(Connection c) => switch (c.backend) {
    MediaBackend.plex => 'Plex',
    MediaBackend.jellyfin => 'Jellyfin',
    MediaBackend.emby => 'Emby',
  };

  /// The user this profile is on that server: the Plex Home user it borrows
  /// (falling back to the account label while the Home cache is cold) or the
  /// MediaBrowser user name.
  static String _userLabel(Connection connection, ProfileConnection link, Map<String, List<PlexHomeUser>> homeCache) {
    switch (connection) {
      case PlexAccountConnection(:final accountLabel):
        final user = homeCache[connection.id]?.where((u) => u.uuid == link.userIdentifier).firstOrNull;
        return user?.displayName ?? accountLabel;
      case JellyfinConnection(:final userName):
        return userName;
    }
  }
}

/// Rounded square with the server's initial: Plex amber, Jellyfin purple, Emby green.
class _KindBadge extends StatelessWidget {
  const _KindBadge(this.backend);

  final MediaBackend backend;

  @override
  Widget build(BuildContext context) {
    final (color, letter, ink) = switch (backend) {
      MediaBackend.plex => (const Color(0xFFE5A00D), 'P', const Color(0xFF1A1200)),
      MediaBackend.jellyfin => (const Color(0xFFAA5CC3), 'J', const Color(0xFFFFFFFF)),
      MediaBackend.emby => (const Color(0xFF52B54B), 'E', const Color(0xFFFFFFFF)),
    };
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(8))),
      child: Text(
        letter,
        style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w800, color: ink, height: 1),
      ),
    );
  }
}

class _DefaultPill extends StatelessWidget {
  const _DefaultPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: const BoxDecoration(
        color: Color(0x1FFFFFFF),
        borderRadius: BorderRadius.all(Radius.circular(KRadii.capsule)),
      ),
      child: Text(
        t.profiles.edit.defaultBadge,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: KColors.textSecondary,
          height: 1.1,
        ),
      ),
    );
  }
}
