import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../connection/connection.dart';
import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../profiles/profile.dart';
import '../../../profiles/profile_avatar.dart';
import '../../../screens/profile/profile_picker_phone.dart' show ProfilePickerAction;
import '../../../widgets/app_icon.dart';
import '../../splash/kinora_logo.dart';
import '../../tokens.dart';
import '../tv_baked_gradient.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_menu.dart';
import '../tv_tokens.dart';
import '../../loader.dart';

/// The soft light behind the avatars.
const RadialGradient kTvProfilePickerGlow = RadialGradient(
  center: Alignment(0, -0.2),
  radius: 0.9,
  colors: [Color(0xFF1A1C22), Color(0xFF000000)],
  stops: [0, 0.7],
);

/// "Who's watching?" on TV (Perfiles mockup): big avatar tiles with a white
/// ring and a 1.1x pop when focused, a lock badge on PIN-protected profiles,
/// an add tile and a "Manage profiles" capsule. The data and the actions are
/// the phone picker's (the screen passes the same callbacks), so switching,
/// PINs and the edit actions stay Plezy's.
class KTvProfilePicker extends StatefulWidget {
  const KTvProfilePicker({
    super.key,
    required this.provider,
    required this.loading,
    required this.switchingId,
    required this.canGoBack,
    required this.onBack,
    required this.onSelect,
    required this.onAdd,
    required this.actionsFor,
    required this.emptyState,
  });

  final ActiveProfileProvider provider;
  final bool loading;
  final String? switchingId;
  final bool canGoBack;
  final VoidCallback onBack;
  final ValueChanged<Profile> onSelect;
  final VoidCallback? onAdd;
  final List<ProfilePickerAction> Function(Profile profile) actionsFor;
  final Widget emptyState;

  @override
  State<KTvProfilePicker> createState() => _KTvProfilePickerState();
}

class _KTvProfilePickerState extends State<KTvProfilePicker> {
  final Map<String, FocusNode> _tileNodes = {};
  final _addNode = FocusNode(debugLabel: 'KTvProfiles.add');
  final _manageNode = FocusNode(debugLabel: 'KTvProfiles.manage');
  FocusNode? _lastTile;
  bool _editing = false;

  @override
  void dispose() {
    for (final node in _tileNodes.values) {
      node.dispose();
    }
    _addNode.dispose();
    _manageNode.dispose();
    super.dispose();
  }

  FocusNode _nodeFor(Profile p) => _tileNodes.putIfAbsent(p.id, () => FocusNode(debugLabel: 'KTvProfiles.${p.id}'));

  String _serverLine() {
    final conns = widget.provider.connectionsById.values;
    for (final c in conns) {
      if (c is PlexAccountConnection && c.servers.isNotEmpty) {
        final owned = c.servers.where((s) => s.owned);
        return t.profiles.profilesOnServer(name: (owned.isNotEmpty ? owned.first : c.servers.first).name);
      }
    }
    for (final c in conns) {
      if (c is JellyfinConnection) return t.profiles.profilesOnServer(name: c.serverName);
    }
    return t.profiles.profilesOnDevice;
  }

  Future<void> _openActions(Profile profile) async {
    final actions = widget.actionsFor(profile);
    if (actions.isEmpty) return;
    final picked = await showKTvMenu<ProfilePickerAction>(
      context,
      title: profile.displayName,
      entries: [for (final a in actions) KTvMenuEntry(value: a, label: a.label, icon: a.icon)],
    );
    picked?.onSelected();
  }

  KeyEventResult _onTileKey(List<FocusNode> order, int index, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index > 0) order[index - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index < order.length - 1) order[index + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (widget.switchingId == null) _manageNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final profiles = widget.provider.profiles;
    final switching = widget.switchingId != null;
    final order = <FocusNode>[for (final p in profiles) _nodeFor(p), if (widget.onAdd != null && !_editing) _addNode];
    final initial = profiles.indexWhere((p) => p.id == widget.provider.activeId);
    return Scaffold(
      backgroundColor: KColors.bg,
      body: KTvCanvas(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // One small bitmap: a live full-screen radial is shaded again on
            // every frame the page repaints (spinner, focus).
            const Positioned.fill(child: KTvBakedGradient(gradient: kTvProfilePickerGlow)),
            const Positioned(
              top: KTv.barTop,
              left: KTv.padH,
              child: KinoraLogo(height: 44, semanticLabel: 'Kinora'),
            ),
            if (profiles.isEmpty)
              Positioned.fill(child: widget.loading ? const Center(child: KLoader(size: 40)) : widget.emptyState)
            else ...[
              Positioned(
                top: 190,
                left: 0,
                right: 0,
                child: Column(
                  children: [
                    Text(
                      t.profiles.whoIsWatching,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 72,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                        color: KColors.text,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _serverLine(),
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 26, color: Color(0xB3FFFFFF)),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 380,
                left: 0,
                right: 0,
                // A horizontal scroll view gives its child unbounded width, so a
                // bare Center hugged the left edge: keep the row at least as
                // wide as the screen so it centers (and scrolls when wider).
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: KTv.padH, vertical: 40),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth - 2 * KTv.padH),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < profiles.length; i++) ...[
                              if (i > 0) const SizedBox(width: 56),
                              _Tile(
                                key: ValueKey(profiles[i].id),
                                node: order[i],
                                autofocus: initial < 0 ? i == 0 : i == initial,
                                label: profiles[i].displayName,
                                avatar: ProfileAvatar(
                                  profile: profiles[i],
                                  size: 200,
                                  avatarUrl: widget.provider.avatarUrlFor(profiles[i].id),
                                  showLockBadge: false,
                                ),
                                locked: profiles[i].isPinProtected,
                                editing: _editing,
                                selected: widget.switchingId == profiles[i].id,
                                dimmed: switching && widget.switchingId != profiles[i].id,
                                onFocus: () => _lastTile = order[i],
                                onKey: (event) => _onTileKey(order, i, event),
                                onSelect: switching
                                    ? null
                                    : () => _editing ? _openActions(profiles[i]) : widget.onSelect(profiles[i]),
                              ),
                            ],
                            if (widget.onAdd != null && !_editing) ...[
                              if (profiles.isNotEmpty) const SizedBox(width: 56),
                              _Tile(
                                node: _addNode,
                                label: t.profiles.addProfile,
                                avatar: const ColoredBox(
                                  color: Color(0xFF2A2A2E),
                                  child: Center(
                                    child: AppIcon(Symbols.add_rounded, size: 88, weight: 300, color: Colors.white),
                                  ),
                                ),
                                onFocus: () => _lastTile = _addNode,
                                onKey: (event) => _onTileKey(order, order.length - 1, event),
                                onSelect: switching ? null : widget.onAdd,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 880,
                child: Center(
                  child: switching
                      ? const SizedBox(
                          height: KTv.buttonHeight,
                          child: Center(child: KLoader(size: 32, color: KColors.textSecondary)),
                        )
                      : KTvButton(
                          focusNode: _manageNode,
                          icon: Symbols.edit_rounded,
                          label: _editing ? t.profiles.doneEditing : t.profiles.editProfiles,
                          onSelect: () => setState(() => _editing = !_editing),
                          onKeyEvent: (_, event) {
                            if (!event.isActionable) return KeyEventResult.ignored;
                            final key = event.logicalKey;
                            if (key == LogicalKeyboardKey.arrowUp) {
                              // The tile focus came from may have left the tree (the add tile while
                              // editing, a deleted profile): then the first one.
                              final last = _lastTile;
                              final target = last != null && (last.context?.mounted ?? false)
                                  ? last
                                  : (order.isEmpty ? null : order.first);
                              target?.requestFocus();
                              return KeyEventResult.handled;
                            }
                            if (key.isDpadDirection) return KeyEventResult.handled;
                            return KeyEventResult.ignored;
                          },
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One 232 px tile: the avatar in a ring that turns white when focused, the
/// name below, a lock badge when PIN-protected.
class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.node,
    required this.label,
    required this.avatar,
    required this.onFocus,
    required this.onKey,
    required this.onSelect,
    this.autofocus = false,
    this.locked = false,
    this.editing = false,
    this.selected = false,
    this.dimmed = false,
  });

  final FocusNode node;
  final String label;
  final Widget avatar;
  final VoidCallback onFocus;
  final KeyEventResult Function(KeyEvent event) onKey;
  final VoidCallback? onSelect;
  final bool autofocus;
  final bool locked;
  final bool editing;
  final bool selected;
  final bool dimmed;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final focused = _focused || widget.selected;
    return Opacity(
      opacity: widget.dimmed ? 0.4 : 1,
      child: KTvFocusable(
        focusNode: widget.node,
        autofocus: widget.autofocus,
        scale: 1.1,
        ring: false,
        // The tile is taller than round: its shadow would be a dark pill behind the name.
        shadow: false,
        scrollIntoView: true,
        borderRadius: const BorderRadius.all(Radius.circular(116)),
        semanticLabel: widget.label,
        onSelect: widget.onSelect,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          if (focused) widget.onFocus();
        },
        onKeyEvent: (_, event) => widget.onKey(event),
        child: SizedBox(
          width: 232,
          child: Column(
            children: [
              Container(
                width: 232,
                height: 232,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 4),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: ClipOval(child: widget.avatar)),
                    if (widget.editing)
                      const Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: Color(0x80000000), shape: BoxShape.circle),
                          child: Center(child: AppIcon(Symbols.edit_rounded, size: 64, fill: 1, color: Colors.white)),
                        ),
                      ),
                    if (widget.locked)
                      Positioned(
                        right: -14,
                        bottom: -14,
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: const Color(0xF228282C),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.black, width: 3),
                          ),
                          alignment: Alignment.center,
                          child: AppIcon(
                            Symbols.lock_rounded,
                            size: 30,
                            color: Colors.white,
                            semanticLabel: t.profiles.pinProtectionLabel,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 30,
                  fontWeight: focused ? FontWeight.w700 : FontWeight.w400,
                  color: focused ? Colors.white : const Color(0xB3FFFFFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No profiles to choose from: the message at the canvas's sizes, and a way to
/// make one.
class KTvProfilesEmpty extends StatelessWidget {
  const KTvProfilesEmpty({super.key, required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 1000,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Symbols.person_off_rounded, size: 96, color: Color(0x99FFFFFF)),
            const SizedBox(height: 28),
            Text(
              t.messages.noProfilesAvailable,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 40,
                fontWeight: FontWeight.w800,
                color: KColors.text,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              t.messages.contactAdminForProfiles,
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 28, color: Color(0xB3FFFFFF)),
            ),
            const SizedBox(height: 48),
            KTvButton(autofocus: true, icon: Symbols.add_rounded, label: t.profiles.addProfile, onSelect: onAdd),
          ],
        ),
      ),
    );
  }
}
