import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../connection/connection.dart';
import '../../i18n/strings.g.dart';
import '../../kinora/kinora.dart';
import '../../kinora/profile_entry.dart';
import '../../kinora/settings/avatar_ring.dart';
import '../../kinora/settings/settings_style.dart';
import '../../kinora/splash/kinora_logo.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/app_icon.dart';

/// A profile action offered by the phone picker's edit mode.
class ProfilePickerAction {
  const ProfilePickerAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.destructive = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

/// "Who's watching?" (docs/design/Perfiles.dc.html): blurred backdrop, logo,
/// title and server line, avatars in glass rings, an add tile and a glass
/// "Edit profiles" button. Tapping an avatar springs it up slightly while the
/// switch runs; the caller pops the picker once the profile is bound.
class PhoneProfilePicker extends StatefulWidget {
  const PhoneProfilePicker({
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
    this.entryFlightFor,
  });

  final ActiveProfileProvider provider;
  final bool loading;

  /// The profile being switched to, while the switch runs.
  final String? switchingId;
  final bool canGoBack;
  final VoidCallback onBack;
  final ValueChanged<Profile> onSelect;
  final VoidCallback? onAdd;

  /// Edit-mode actions for a profile (manage, link, delete, sign out).
  final List<ProfilePickerAction> Function(Profile profile) actionsFor;
  final Widget emptyState;

  /// Whether picking [Profile] should run the profile entry flight (the avatar
  /// flies to the middle of the screen and on into Home's header). Null: never.
  /// The caller owns what happens next: see [ProfileEntryFlight].
  final bool Function(Profile profile)? entryFlightFor;

  @override
  State<PhoneProfilePicker> createState() => _PhoneProfilePickerState();
}

class _PhoneProfilePickerState extends State<PhoneProfilePicker> with SingleTickerProviderStateMixin {
  bool _editing = false;
  final Map<String, GlobalKey> _ringKeys = {};
  ProfileEntryFlight? _flight;

  /// 0 = picker as is, 1 = everything but the chosen avatar faded out.
  late final AnimationController _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  late final Animation<double> _exitCurve = CurvedAnimation(parent: _exit, curve: Curves.easeOut);
  late final Animation<double> _exitOpacity = ReverseAnimation(_exitCurve);

  @override
  void dispose() {
    _detachFlight();
    _exit.dispose();
    super.dispose();
  }

  void _detachFlight() {
    _flight?.pickerFaded.removeListener(_syncFlight);
    _flight?.tileHidden.removeListener(_syncFlight);
    _flight = null;
  }

  void _syncFlight() {
    final f = _flight;
    if (f == null) return;
    if (f.pickerFaded.value) {
      _exit.forward();
    } else {
      _exit.reverse();
    }
    if (f.finished && !f.tileHidden.value) {
      _detachFlight();
    }
    if (mounted) setState(() {});
  }

  void _choose(Profile profile) {
    if (_editing) {
      unawaited(_openActions(profile));
      return;
    }
    if (_flight == null && widget.entryFlightFor?.call(profile) == true) _beginFlight(profile);
    widget.onSelect(profile);
  }

  void _beginFlight(Profile profile) {
    final box = _ringKeys[profile.id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final flight = ProfileEntryFlight.begin(
      context,
      profile: profile,
      avatarUrl: widget.provider.avatarUrlFor(profile.id),
      fromCentre: box.localToGlobal(box.size.center(Offset.zero)),
    );
    if (flight == null) return;
    _flight = flight;
    flight.pickerFaded.addListener(_syncFlight);
    flight.tileHidden.addListener(_syncFlight);
    _exit.forward();
    setState(() {});
  }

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
    final picked = await showModalBottomSheet<ProfilePickerAction>(
      context: context,
      backgroundColor: const Color(0x00000000),
      barrierColor: const Color(0x99000000),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
                child: Text(profile.displayName, style: KText.title, textAlign: TextAlign.center),
              ),
              KSettingsGroupBox(
                children: [
                  for (final a in actions)
                    KSettingsRow(
                      icon: a.icon,
                      title: Text(a.label),
                      destructive: a.destructive,
                      onTap: () => Navigator.of(sheetContext).pop(a),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    picked?.onSelected();
  }

  @override
  Widget build(BuildContext context) {
    final profiles = widget.provider.profiles;
    final top = MediaQuery.paddingOf(context).top;
    final firstWithAvatar = profiles.where((p) => widget.provider.avatarUrlFor(p.id) != null).firstOrNull;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        children: [
          if (firstWithAvatar != null)
            Positioned.fill(
              child: RepaintBoundary(
                child: _Backdrop(profile: firstWithAvatar, url: widget.provider.avatarUrlFor(firstWithAvatar.id)),
              ),
            ),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x1A000000), Color(0x99000000), Color(0xFF000000)],
                    stops: [0, 0.45, 0.7],
                  ),
                ),
              ),
            ),
          ),
          if (profiles.isEmpty)
            Positioned.fill(
              child: widget.loading
                  ? const Center(child: CircularProgressIndicator(color: KColors.text))
                  : widget.emptyState,
            )
          else
            Positioned.fill(
              // Glass in the scrolling column stays flat (no backdrop reads).
              child: FlatGlassScope(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(24, top + 70, 24, MediaQuery.viewPaddingOf(context).bottom + 40),
                  child: Column(
                    children: [
                      _Exit(
                        fade: _exitOpacity,
                        drift: _exitCurve,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
                          ),
                          child: KinoraLogo(height: 38, semanticLabel: 'Kinora'),
                        ),
                      ),
                      const SizedBox(height: 40),
                      _Exit(
                        fade: _exitOpacity,
                        drift: _exitCurve,
                        child: Column(
                          children: [
                            Text(
                              t.profiles.whoIsWatching,
                              textAlign: TextAlign.center,
                              style: KText.largeTitle.copyWith(fontSize: 30, letterSpacing: -0.5),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _serverLine(),
                              textAlign: TextAlign.center,
                              style: KText.callout.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                                color: const Color(0x99FFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 44),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 26,
                        runSpacing: 26,
                        children: [
                          for (final p in profiles)
                            _Exit(
                              key: ValueKey(p.id),
                              fade: _exitOpacity,
                              drift: _exitCurve,
                              child: KPaintHidden(
                                hidden: _flight != null && _flight!.profile.id == p.id && _flight!.tileHidden.value,
                                child: _AvatarTile(
                                  ringKey: _ringKeys.putIfAbsent(p.id, GlobalKey.new),
                                  profile: p,
                                  avatarUrl: widget.provider.avatarUrlFor(p.id),
                                  editing: _editing,
                                  selected: widget.switchingId == p.id,
                                  dimmed: widget.switchingId != null && widget.switchingId != p.id,
                                  onTap: widget.switchingId != null ? null : () => _choose(p),
                                  onLongPress: widget.switchingId != null ? null : () => _openActions(p),
                                ),
                              ),
                            ),
                          if (widget.onAdd != null && !_editing)
                            _Exit(
                              fade: _exitOpacity,
                              drift: _exitCurve,
                              child: _AddTile(onTap: widget.switchingId != null ? null : widget.onAdd!),
                            ),
                        ],
                      ),
                      const SizedBox(height: 48),
                      _Exit(
                        fade: _exitOpacity,
                        drift: _exitCurve,
                        child: widget.switchingId == null
                            ? Pressable(
                                onTap: () => setState(() => _editing = !_editing),
                                child: GlassCapsule(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(horizontal: 18),
                                  child: Text(
                                    _editing ? t.profiles.doneEditing : t.profiles.editProfiles,
                                    style: KText.button.copyWith(fontSize: 14),
                                  ),
                                ),
                              )
                            : const SizedBox(
                                height: 38,
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: KColors.textSecondary),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.canGoBack)
            Positioned(
              left: 18,
              top: top + 10,
              child: _Exit(
                fade: _exitOpacity,
                drift: _exitCurve,
                child: KGlassBackButton(onPressed: widget.onBack),
              ),
            ),
        ],
      ),
    );
  }
}

/// Soft colour glow from a profile picture behind the title.
///
/// No blur filter: the picture is decoded at 12×12 px and stretched (bilinear
/// sampling does the blurring for free), then a radial scrim fades it into
/// the black page. Costs two draws per frame instead of a large Gaussian pass
/// while the avatars below animate.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.profile, required this.url});
  final Profile profile;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final override = url;
    final thumb = override != null && override.isNotEmpty ? override : profile.avatarThumbUrl;
    if (thumb == null || thumb.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            key: const ValueKey('profile-picker-backdrop'),
            image: MediaImageHelper.serverArtworkProvider(imageUrl: thumb, memWidth: 12, memHeight: 12),
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            opacity: const AlwaysStoppedAnimation(0.55),
            excludeFromSemantics: true,
            gaplessPlayback: true,
            errorBuilder: (context, _, _) => const SizedBox.shrink(),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.55),
                radius: 0.9,
                colors: [Color(0x00000000), Color(0x8C000000), KColors.bg],
                stops: [0.15, 0.55, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar in a glass ring. Springs up when selected; a lock badge marks a
/// PIN-protected profile; edit mode shows a pencil over it.
class _AvatarTile extends StatefulWidget {
  const _AvatarTile({
    required this.ringKey,
    required this.profile,
    required this.avatarUrl,
    required this.editing,
    required this.selected,
    required this.dimmed,
    required this.onTap,
    required this.onLongPress,
  });

  final GlobalKey ringKey;
  final Profile profile;
  final String? avatarUrl;
  final bool editing;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<_AvatarTile> createState() => _AvatarTileState();
}

class _AvatarTileState extends State<_AvatarTile> with SingleTickerProviderStateMixin {
  late final AnimationController _scale = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void didUpdateWidget(_AvatarTile old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _to(widget.selected ? 1.08 : 1, KMotion.bouncy);
  }

  void _to(double v, SpringDescription spring) {
    if (KMotion.reduced(context)) {
      _scale.value = 1;
      return;
    }
    KMotion.animateTo(_scale, v, spring: spring, velocity: _scale.velocity);
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      label: p.displayName,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _to(0.95, KMotion.snappy) : null,
        onTapCancel: () => _to(widget.selected ? 1.08 : 1, KMotion.snappy),
        onTapUp: enabled ? (_) => _to(1, KMotion.snappy) : null,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedOpacity(
          opacity: widget.dimmed ? 0.4 : 1,
          duration: KMotion.normal,
          child: SizedBox(
            width: 96,
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: _scale,
                  builder: (context, child) => Transform.scale(scale: _scale.value, child: child),
                  child: SizedBox.square(
                    key: widget.ringKey,
                    dimension: 96,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        KAvatarRing(
                          size: 96,
                          inset: 9,
                          child: ProfileAvatar(profile: p, size: 78, avatarUrl: widget.avatarUrl, showLockBadge: false),
                        ),
                        if (widget.editing)
                          const Positioned.fill(
                            child: Padding(
                              padding: EdgeInsets.all(9),
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: Color(0x80000000), shape: BoxShape.circle),
                                child: Center(
                                  child: AppIcon(Symbols.edit_rounded, size: 26, fill: 1, color: KColors.text),
                                ),
                              ),
                            ),
                          ),
                        if (p.isPinProtected) const Positioned(right: 2, bottom: 2, child: _LockBadge()),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  p.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: KText.body.copyWith(
                    fontSize: 15,
                    fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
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

class _LockBadge extends StatelessWidget {
  const _LockBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: const Color(0xE628282C),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x33FFFFFF), width: 1),
        boxShadow: const [BoxShadow(color: Color(0x52000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      alignment: Alignment.center,
      child: AppIcon(
        Symbols.lock_rounded,
        size: 13,
        fill: 1,
        color: KColors.text,
        semanticLabel: t.profiles.pinProtectionLabel,
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: t.profiles.addProfile,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: 96,
          child: Column(
            children: [
              const KAvatarRing(
                size: 96,
                child: Center(child: AppIcon(Symbols.add_rounded, size: 36, weight: 300, color: Color(0xD9FFFFFF))),
              ),
              const SizedBox(height: 10),
              ExcludeSemantics(
                child: Text(
                  t.profiles.addProfile,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KText.body.copyWith(fontSize: 15, color: KColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A picker element that fades out and drifts down ~10 px when the profile
/// entry flight starts (transform and opacity only).
class _Exit extends StatelessWidget {
  const _Exit({super.key, required this.fade, required this.drift, required this.child});

  final Animation<double> fade;
  final Animation<double> drift;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: fade,
      child: AnimatedBuilder(
        animation: drift,
        child: child,
        builder: (context, child) => Transform.translate(offset: Offset(0, 10 * drift.value), child: child),
      ),
    );
  }
}
