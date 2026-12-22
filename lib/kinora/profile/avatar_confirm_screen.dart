import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../connection/connection.dart';
import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_browser_dialect.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/avatar_catalog.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar_store.dart';
import '../../services/jellyfin_user_image.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../settings/avatar_ring.dart';
import '../settings/settings_style.dart';
import '../tokens.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_side_panel.dart';
import '../tv/tv_tokens.dart';
import 'avatar_widgets.dart';
import 'profile_style.dart';

/// The 512 px PNG an avatar key stands for: the catalog art re-encoded, or the
/// stored imported file as is. Null when it cannot be read.
Future<Uint8List?> avatarPngBytes(String avatarKey) async {
  switch (ProfileAvatarKey.parse(avatarKey)) {
    case CatalogAvatarKey(:final key):
      final data = await rootBundle.load(KAvatarCatalog.assetPathFor(key)!);
      return ProfileAvatarStore.encodeSquarePng(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    case FileAvatarKey(:final fileName):
      if (ProfileAvatarStore.cachedDirectoryPath == null) await ProfileAvatarStore.warmUp();
      final dir = ProfileAvatarStore.cachedDirectoryPath;
      if (dir == null) return null;
      return File(p.join(dir, fileName)).readAsBytes();
    case null:
      return null;
  }
}

/// "¿Cambiar tu avatar?": before and after, an optional "also on Jellyfin"
/// switch, then apply. Pops `true` once the avatar is saved on this device.
class AvatarConfirmScreen extends StatefulWidget {
  const AvatarConfirmScreen({
    super.key,
    required this.profile,
    required this.fromKey,
    required this.toKey,
    this.uploader = uploadJellyfinUserImage,
    this.bytesFor = avatarPngBytes,
  });

  final Profile profile;
  final String? fromKey;
  final String? toKey;
  final JellyfinAvatarUploader uploader;

  /// Image bytes for the Jellyfin upload; a seam for tests.
  final Future<Uint8List?> Function(String avatarKey) bytesFor;

  @override
  State<AvatarConfirmScreen> createState() => _AvatarConfirmScreenState();
}

class _AvatarConfirmScreenState extends State<AvatarConfirmScreen> {
  final FocusNode _tvCancelNode = FocusNode(debugLabel: 'ktv-avatar-confirm-cancel');
  final FocusNode _tvApplyNode = FocusNode(debugLabel: 'ktv-avatar-confirm-apply');

  /// Off every time the screen opens and never persisted: changing the avatar
  /// must not touch a Jellyfin server unless the user turns this on.
  bool _alsoJellyfin = false;
  bool _applying = false;

  @override
  void dispose() {
    _tvCancelNode.dispose();
    _tvApplyNode.dispose();
    super.dispose();
  }

  /// The profile's Jellyfin connections. Emby has the same route but the
  /// switch names Jellyfin, so only Jellyfin servers are offered.
  List<JellyfinConnection> _jellyfin(ActiveProfileProvider provider) {
    final byId = provider.connectionsById;
    return [
      for (final link in provider.connectionsByProfile[widget.profile.id] ?? const [])
        if (byId[link.connectionId] case final JellyfinConnection c when c.dialect == MediaBrowserDialect.jellyfin) c,
    ];
  }

  Future<void> _apply() async {
    if (_applying) return;
    setState(() => _applying = true);
    final provider = context.read<ActiveProfileProvider>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final target = widget.toKey;
    final servers = target != null && _alsoJellyfin ? _jellyfin(provider) : const <JellyfinConnection>[];
    try {
      await provider.setAvatar(widget.profile.id, target);
    } catch (e, st) {
      appLogger.w('AvatarConfirm: could not save the avatar', error: e, stackTrace: st);
      if (mounted) setState(() => _applying = false);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
    // The local avatar is saved and the screen is gone: the upload is best
    // effort and never blocks the user.
    if (servers.isNotEmpty) {
      unawaited(_uploadAll(messenger, servers, target!, widget.uploader, widget.bytesFor));
    }
    // TODO: Plex has no documented API to set a Home user's picture (plex.tv
    // only takes it through its web UI), so nothing is uploaded for Plex.
  }

  static Future<void> _uploadAll(
    ScaffoldMessengerState? messenger,
    List<JellyfinConnection> servers,
    String key,
    JellyfinAvatarUploader uploader,
    Future<Uint8List?> Function(String) bytesFor,
  ) async {
    var failed = false;
    try {
      final bytes = await bytesFor(key);
      if (bytes == null) {
        failed = true;
      } else {
        for (final server in servers) {
          try {
            await uploader(server, bytes);
          } catch (e) {
            // No URL or token in the log: just the failure class.
            appLogger.w('AvatarConfirm: Jellyfin avatar upload failed (${e.runtimeType})');
            failed = true;
          }
        }
      }
    } catch (e) {
      appLogger.w('AvatarConfirm: could not prepare the Jellyfin avatar (${e.runtimeType})');
      failed = true;
    }
    if (failed && messenger != null && messenger.mounted) {
      showSnackBarOn(messenger, t.profiles.avatarPicker.jellyfinFailed, type: SnackBarType.error);
    }
  }

  Widget _buildTv(BuildContext context, String? derivedUrl, String newName, List<JellyfinConnection> servers) {
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KProfileBackground(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) => _applying
                  ? KeyEventResult.handled
                  : handleBackKeyAction(event, () => Navigator.of(context).pop(false)),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KTv.padH, vertical: KTv.padV),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t.profiles.avatarPicker.confirmTitle,
                          textAlign: TextAlign.center,
                          style: KText.largeTitle.copyWith(fontSize: 56, letterSpacing: -1.4),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t.profiles.avatarPicker.confirmSubtitle,
                          textAlign: TextAlign.center,
                          style: KText.callout.copyWith(fontSize: 24, color: KColors.textSecondary),
                        ),
                        const SizedBox(height: 56),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Opacity(
                              opacity: 0.6,
                              child: KAvatarRing(
                                size: 140,
                                inset: 10,
                                child: AvatarKeyCircle(
                                  avatarKey: widget.fromKey,
                                  size: 120,
                                  profile: widget.profile,
                                  avatarUrl: derivedUrl,
                                ),
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 36),
                              child: AppIcon(Symbols.arrow_forward_rounded, size: 44, color: KColors.textSecondary),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                KAvatarRing(
                                  size: 204,
                                  inset: 12,
                                  child: AvatarKeyCircle(
                                    avatarKey: widget.toKey,
                                    size: 180,
                                    profile: widget.profile,
                                    avatarUrl: derivedUrl,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(newName, style: KText.title.copyWith(fontSize: 26, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ],
                        ),
                        if (servers.isNotEmpty) ...[
                          const SizedBox(height: 44),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: KSettingsGroupBox(
                              margin: EdgeInsets.zero,
                              children: [
                                KSettingsRow(
                                  title: Text(t.profiles.avatarPicker.alsoJellyfin),
                                  trailing: KSettingsSwitch(
                                    value: _alsoJellyfin,
                                    onChanged: (v) => setState(() => _alsoJellyfin = v),
                                  ),
                                  onTap: () => setState(() => _alsoJellyfin = !_alsoJellyfin),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 48),
                        SizedBox(
                          width: 640,
                          child: Row(
                            children: [
                              Expanded(
                                child: Focus(
                                  canRequestFocus: false,
                                  onKeyEvent: (_, event) {
                                    if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                      _tvApplyNode.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: KTvPanelButton(
                                    focusNode: _tvCancelNode,
                                    label: t.profiles.avatarPicker.notNow,
                                    primary: false,
                                    onSelect: _applying ? () {} : () => Navigator.of(context).pop(false),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: Focus(
                                  canRequestFocus: false,
                                  onKeyEvent: (_, event) {
                                    if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                      _tvCancelNode.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: KTvPanelButton(
                                    key: const ValueKey('avatar-confirm-apply'),
                                    focusNode: _tvApplyNode,
                                    label: t.profiles.avatarPicker.useThis,
                                    primary: true,
                                    autofocus: true,
                                    onSelect: _applying ? () {} : _apply,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<ActiveProfileProvider>();
    final derivedUrl = provider.avatarUrlFor(widget.profile.id);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final accountLabel = accountPhotoLabel(widget.profile, derivedUrl);
    final newName = avatarKeyName(widget.toKey) ?? accountLabel;
    final servers = widget.toKey == null ? const <JellyfinConnection>[] : _jellyfin(provider);

    if (kinoraTvLayout(context)) {
      return _buildTv(context, derivedUrl, newName, servers);
    }

    return Scaffold(
      backgroundColor: KColors.bg,
      body: KProfileBackground(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, top + 24, 24, bottom + 16),
          child: Column(
            children: [
              const Spacer(),
              Text(
                t.profiles.avatarPicker.confirmTitle,
                textAlign: TextAlign.center,
                style: KText.largeTitle.copyWith(fontSize: 26),
              ),
              const SizedBox(height: 8),
              Text(
                t.profiles.avatarPicker.confirmSubtitle,
                textAlign: TextAlign.center,
                style: KText.callout.copyWith(fontSize: 15, fontWeight: FontWeight.w400),
              ),
              const SizedBox(height: 36),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Opacity(
                    opacity: 0.6,
                    child: KAvatarRing(
                      size: 84,
                      inset: 7,
                      child: AvatarKeyCircle(
                        avatarKey: widget.fromKey,
                        size: 70,
                        profile: widget.profile,
                        avatarUrl: derivedUrl,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18),
                    child: AppIcon(Symbols.arrow_forward_rounded, size: 26, color: KColors.textSecondary),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KAvatarRing(
                        size: 140,
                        inset: 12,
                        child: AvatarKeyCircle(
                          avatarKey: widget.toKey,
                          size: 116,
                          profile: widget.profile,
                          avatarUrl: derivedUrl,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(newName, style: KText.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              if (servers.isNotEmpty) ...[
                KSettingsGroupBox(
                  margin: EdgeInsets.zero,
                  children: [
                    KSettingsRow(
                      title: Text(t.profiles.avatarPicker.alsoJellyfin),
                      trailing: KSettingsSwitch(
                        value: _alsoJellyfin,
                        onChanged: (v) => setState(() => _alsoJellyfin = v),
                      ),
                      onTap: () => setState(() => _alsoJellyfin = !_alsoJellyfin),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
              SizedBox(
                width: double.infinity,
                child: KWhiteButton(
                  key: const ValueKey('avatar-confirm-apply'),
                  label: t.profiles.avatarPicker.useThis,
                  height: 50,
                  fontSize: 17,
                  onTap: _applying ? null : _apply,
                ),
              ),
              const SizedBox(height: 4),
              KTextButton(
                label: t.profiles.avatarPicker.notNow,
                onTap: _applying ? null : () => Navigator.of(context).pop(false),
                color: KColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
