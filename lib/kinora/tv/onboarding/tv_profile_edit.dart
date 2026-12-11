import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../connection/connection.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../focus/focusable_text_field.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../profiles/profile.dart';
import '../../../profiles/profile_avatar.dart';
import '../../../profiles/profile_connection.dart';
import '../../../widgets/app_icon.dart';
import '../../glass.dart';
import '../../profile/profile_edit_view.dart';
import '../../profile/profile_style.dart';
import '../../settings/avatar_ring.dart';
import '../../settings/settings_style.dart';
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart';
import '../tv_focus.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';

/// Kinora TV "Editar perfil" page: two-column 1920x1080 layout with the
/// profile preview and "Cambiar avatar" pill on the left, and the TV settings
/// groups on the right (Name side-panel editor, Security/PIN, Servers, Direct
/// link, Delete/Sign-out).
class KTvProfileEdit extends StatefulWidget {
  const KTvProfileEdit({
    super.key,
    required this.profile,
    required this.avatarUrl,
    required this.onBack,
    required this.onRename,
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
  final VoidCallback onBack;
  final Future<void> Function(String newName) onRename;
  final VoidCallback onChangeAvatar;
  final ValueChanged<bool> onPinChanged;
  final VoidCallback onChangePin;
  final VoidCallback onAddServer;
  final ValueChanged<ProfileConnection> onSetDefault;
  final void Function(ProfileConnection link, Connection connection) onRemoveConnection;
  final VoidCallback onShowLink;
  final VoidCallback onDelete;
  final VoidCallback onSignOutPlex;

  @override
  State<KTvProfileEdit> createState() => _KTvProfileEditState();
}

class _KTvProfileEditState extends State<KTvProfileEdit> {
  final FocusNode _backNode = FocusNode(debugLabel: 'ktv-profile-edit-back');
  final FocusNode _avatarNode = FocusNode(debugLabel: 'ktv-profile-edit-avatar');
  final FocusScopeNode _rightScopeNode = FocusScopeNode(debugLabel: 'ktv-profile-edit-right');

  @override
  void dispose() {
    _backNode.dispose();
    _avatarNode.dispose();
    _rightScopeNode.dispose();
    super.dispose();
  }

  /// Moves focus into the settings column: the row it last rested on, else
  /// its first focusable row. (Requesting focus on the bare scope would leave
  /// the scope itself focused with no row highlighted.)
  void _focusRightPane() {
    final last = _rightScopeNode.focusedChild;
    if (last != null && last.canRequestFocus && last.context != null) {
      last.requestFocus();
      return;
    }
    final first = _rightScopeNode.traversalDescendants.firstOrNull;
    (first ?? _rightScopeNode).requestFocus();
  }

  Future<void> _openRenamePanel() async {
    // The panel owns its controller and focus nodes: they must outlive the
    // route's exit transition, which keeps the panel mounted after the pop.
    final renamed = await showKTvSidePanel<String>(
      context,
      builder: (panelContext) => _RenameSidePanel(
        initialName: widget.profile.displayName,
        onCancel: () => Navigator.of(panelContext).pop(),
        onSave: (value) => Navigator.of(panelContext).pop(value.isEmpty ? null : value),
      ),
    );
    if (!mounted || renamed == null || renamed == widget.profile.displayName) return;
    await widget.onRename(renamed);
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final isLocal = profile.isLocal;
    final pinOn = profile.isPinProtected;

    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KProfileBackground(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) => handleBackKeyAction(event, widget.onBack),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(KTv.padH, KTv.padV, KTv.padH, KTv.padV),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 520,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          KTvBackButton(
                            focusNode: _backNode,
                            label: MaterialLocalizations.of(context).backButtonTooltip,
                            onSelect: widget.onBack,
                            onKeyEvent: (_, event) {
                              if (!event.isActionable) return KeyEventResult.ignored;
                              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                                _avatarNode.requestFocus();
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                _focusRightPane();
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                                  event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                          ),
                          Expanded(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  KAvatarRing(
                                    size: 204,
                                    inset: 12,
                                    child: ProfileAvatar(
                                      profile: profile,
                                      size: 180,
                                      avatarUrl: widget.avatarUrl,
                                      showLockBadge: false,
                                    ),
                                  ),
                                  const SizedBox(height: 28),
                                  Text(
                                    profile.displayName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: KText.largeTitle.copyWith(fontSize: 44, letterSpacing: -0.8),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isLocal ? t.profiles.edit.title : t.profiles.plexHomeAccount,
                                    textAlign: TextAlign.center,
                                    style: KText.callout.copyWith(fontSize: 22, color: KColors.textSecondary),
                                  ),
                                  const SizedBox(height: 36),
                                  _ChangeAvatarButton(
                                    key: const ValueKey('profile-edit-avatar'),
                                    focusNode: _avatarNode,
                                    autofocus: true,
                                    label: t.profiles.edit.changeAvatar,
                                    onSelect: widget.onChangeAvatar,
                                    onUp: () => _backNode.requestFocus(),
                                    onRight: _focusRightPane,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 72),
                    Expanded(
                      child: Focus(
                        canRequestFocus: false,
                        onKeyEvent: (_, event) {
                          if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _avatarNode.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: FocusScope(
                          node: _rightScopeNode,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(top: 12, bottom: 48),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                KSettingsHeader(t.profiles.edit.nameSection),
                                KSettingsGroupBox(
                                  children: [
                                    KSettingsRow(
                                      key: const ValueKey('profile-edit-name'),
                                      icon: Symbols.badge_rounded,
                                      title: Text(profile.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                                      subtitle: isLocal ? null : Text(t.profiles.edit.managedByPlex),
                                      trailing: isLocal ? const SettingsChevron() : null,
                                      enabled: isLocal,
                                      onTap: isLocal ? () => unawaited(_openRenamePanel()) : null,
                                    ),
                                  ],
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
                                      trailing: KSettingsSwitch(
                                        value: pinOn,
                                        onChanged: isLocal ? widget.onPinChanged : null,
                                      ),
                                      onTap: isLocal ? () => widget.onPinChanged(!pinOn) : null,
                                    ),
                                    KSettingsRow(
                                      icon: Symbols.password_rounded,
                                      title: Text(t.profiles.edit.changePin),
                                      trailing: const SettingsChevron(),
                                      enabled: isLocal && pinOn,
                                      onTap: widget.onChangePin,
                                    ),
                                  ],
                                ),
                                KSettingsHeader(t.profiles.edit.serversSection),
                                KProfileServersGroup(
                                  profile: profile,
                                  onAdd: widget.onAddServer,
                                  onSetDefault: widget.onSetDefault,
                                  onRemove: widget.onRemoveConnection,
                                ),
                                const SizedBox(height: 28),
                                KSettingsGroupBox(
                                  children: [
                                    KSettingsRow(
                                      icon: Symbols.link_rounded,
                                      title: Text(t.profiles.edit.directLink),
                                      trailing: const SettingsChevron(),
                                      onTap: widget.onShowLink,
                                    ),
                                  ],
                                ),
                                if (isLocal || profile.parentConnectionId != null) ...[
                                  const SizedBox(height: 28),
                                  KSettingsGroupBox(
                                    children: [
                                      KSettingsRow(
                                        key: const ValueKey('profile-edit-destructive'),
                                        icon: isLocal ? Symbols.delete_rounded : Symbols.logout_rounded,
                                        title: Text(
                                          isLocal ? t.profiles.edit.deleteProfile : t.profiles.edit.signOutPlex,
                                        ),
                                        destructive: true,
                                        onTap: isLocal ? widget.onDelete : widget.onSignOutPlex,
                                      ),
                                    ],
                                  ),
                                ],
                                KSettingsFooter(
                                  isLocal ? t.profiles.edit.deleteFootnote : t.profiles.edit.plexFootnote,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChangeAvatarButton extends StatefulWidget {
  const _ChangeAvatarButton({
    super.key,
    required this.focusNode,
    required this.autofocus,
    required this.label,
    required this.onSelect,
    required this.onUp,
    required this.onRight,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final String label;
  final VoidCallback onSelect;
  final VoidCallback onUp;
  final VoidCallback onRight;

  @override
  State<_ChangeAvatarButton> createState() => _ChangeAvatarButtonState();
}

class _ChangeAvatarButtonState extends State<_ChangeAvatarButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(32)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (!event.isActionable) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft || event.logicalKey == LogicalKeyboardKey.arrowDown) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x26FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(32)),
        ),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  Symbols.edit_rounded,
                  size: 24,
                  fill: 1,
                  color: _focused ? const Color(0xFF000000) : KColors.text,
                ),
                const SizedBox(width: 12),
                Text(
                  widget.label,
                  style: KText.button.copyWith(fontSize: 24, color: _focused ? const Color(0xFF000000) : KColors.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RenameSidePanel extends StatefulWidget {
  const _RenameSidePanel({required this.initialName, required this.onCancel, required this.onSave});

  final String initialName;
  final VoidCallback onCancel;
  final ValueChanged<String> onSave;

  @override
  State<_RenameSidePanel> createState() => _RenameSidePanelState();
}

class _RenameSidePanelState extends State<_RenameSidePanel> {
  late final TextEditingController controller = TextEditingController(text: widget.initialName);
  final FocusNode fieldNode = FocusNode(debugLabel: 'ktv-rename-field');
  final FocusNode cancelNode = FocusNode(debugLabel: 'ktv-rename-cancel');
  final FocusNode saveNode = FocusNode(debugLabel: 'ktv-rename-save');

  @override
  void dispose() {
    controller.dispose();
    fieldNode.dispose();
    cancelNode.dispose();
    saveNode.dispose();
    super.dispose();
  }

  void onCancel() => widget.onCancel();

  void onSave() => widget.onSave(controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return KTvPanelScaffold(
      title: t.profiles.edit.nameSection,
      body: ListenableBuilder(
        listenable: fieldNode,
        builder: (context, _) {
          final focused = fieldNode.hasFocus;
          return Container(
            height: 84,
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 4),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22),
            alignment: Alignment.center,
            child: FocusableTextField(
              controller: controller,
              focusNode: fieldNode,
              autofocus: true,
              textInputAction: TextInputAction.done,
              maxLines: 1,
              tvTextInputPresentation: TvTextInputPresentation.platform,
              onNavigateDown: saveNode.requestFocus,
              onSubmitted: (_) => onSave(),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 28,
                fontWeight: FontWeight.w600,
                color: KColors.text,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          );
        },
      ),
      footer: Row(
        children: [
          Expanded(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) {
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  fieldNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  saveNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: KTvPanelButton(focusNode: cancelNode, primary: false, label: t.common.cancel, onSelect: onCancel),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) {
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  fieldNode.requestFocus();
                  return KeyEventResult.handled;
                }
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  cancelNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: KTvPanelButton(focusNode: saveNode, primary: true, label: t.common.save, onSelect: onSave),
            ),
          ),
        ],
      ),
    );
  }
}
