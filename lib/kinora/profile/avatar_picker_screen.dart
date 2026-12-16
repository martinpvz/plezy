import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/avatar_catalog.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../profiles/profile_avatar_store.dart';
import '../../services/file_picker_service.dart';
import '../../services/jellyfin_user_image.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../settings/avatar_ring.dart';
import '../settings/settings_style.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';
import '../tv/browse/tv_browse_kit.dart';
import '../tv/detail/tv_detail_parts.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_side_panel.dart';
import '../tv/tv_tokens.dart';
import 'avatar_confirm_screen.dart';
import 'avatar_crop_screen.dart';
import 'avatar_widgets.dart';
import 'profile_style.dart';

/// Picks a photo and returns its bytes (null: cancelled).
typedef AvatarImagePicker = Future<Uint8List?> Function();

/// Lets the user frame [bytes]; returns the normalized crop square, or null to cancel.
typedef AvatarCropper = Future<Rect?> Function(BuildContext context, Uint8List bytes);

/// The system image picker (`file_picker`, images only).
Future<Uint8List?> pickAvatarImageBytes() async {
  final result = await FilePickerService.instance.pickFiles(type: FileType.image, withData: true);
  final file = result?.files.firstOrNull;
  if (file == null) return null;
  final bytes = file.bytes;
  if (bytes != null) return bytes;
  final path = file.path;
  return path == null ? null : File(path).readAsBytes();
}

Future<Rect?> _pushCropScreen(BuildContext context, Uint8List bytes) {
  return Navigator.of(context).push<Rect>(
    PageRouteBuilder<Rect>(
      fullscreenDialog: true,
      transitionDuration: KMotion.d(context, KMotion.normal),
      reverseTransitionDuration: KMotion.d(context, KMotion.fast),
      pageBuilder: (_, _, _) => AvatarCropScreen(bytes: bytes),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// "Elige tu avatar": a live preview, the user's own photos, the built-in
/// catalog and the account picture, with a fixed Save button. Save opens the
/// [AvatarConfirmScreen]; the screen pops `true` once the avatar was applied.
class AvatarPickerScreen extends StatefulWidget {
  const AvatarPickerScreen({
    super.key,
    required this.profile,
    this.store,
    this.pickImage = pickAvatarImageBytes,
    this.crop = _pushCropScreen,
    this.uploader = uploadJellyfinUserImage,
  });

  final Profile profile;

  /// Imported photos live here. Defaults to the app's own directory.
  final ProfileAvatarStore? store;
  final AvatarImagePicker pickImage;
  final AvatarCropper crop;

  /// Forwarded to the confirm screen's "also change on Jellyfin".
  final JellyfinAvatarUploader uploader;

  @override
  State<AvatarPickerScreen> createState() => _AvatarPickerScreenState();
}

class _AvatarPickerScreenState extends State<AvatarPickerScreen> {
  static const double _tile = 76;
  static const double _tileGap = 12;
  static const double _rowPad = 20;

  late final ProfileAvatarStore _store = widget.store ?? ProfileAvatarStore();

  /// The avatar the profile has now; Save stays off until [_draft] differs.
  late String? _current = _normalize(widget.profile.avatarKey);
  late String? _draft = _current;
  List<String> _custom = const [];
  bool _precached = false;

  /// Photos imported in this visit that no saved avatar owns yet. Leaving the
  /// picker without saving deletes them; saving keeps them.
  final Set<String> _pendingImports = {};
  bool _saved = false;

  final FocusNode _tvBackNode = FocusNode(debugLabel: 'ktv-avatar-back');
  final FocusNode _tvSaveNode = FocusNode(debugLabel: 'ktv-avatar-save');
  final ScrollController _tvScroll = ScrollController();
  final KTvNav _tvNav = KTvNav();
  final Map<String, KTvRowFocus> _tvRows = {};
  bool _tvInitialFocused = false;

  KTvRowFocus _tvRow(String id) => _tvRows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'ktv-avatar-$id'));

  static String? _normalize(String? key) => ProfileAvatarKey.parse(key) == null ? null : key;

  @override
  void initState() {
    super.initState();
    _tvNav.onTopBoundary = () => _tvBackNode.requestFocus();
    _tvNav.nudge = _tvNudge;
    unawaited(_loadCustom());
  }

  @override
  void dispose() {
    if (!_saved) _discardPendingImports();
    _tvBackNode.dispose();
    _tvSaveNode.dispose();
    _tvScroll.dispose();
    for (final row in _tvRows.values) {
      row.dispose();
    }
    super.dispose();
  }

  /// Delete the files imported in this visit (cancelled or abandoned).
  void _discardPendingImports() {
    final keys = _pendingImports.toList();
    _pendingImports.clear();
    for (final key in keys) {
      final parsed = ProfileAvatarKey.parse(key);
      if (parsed is! FileAvatarKey) continue;
      for (final size in kProfileAvatarCacheWidths) {
        unawaited(avatarKeyImageProvider(key, cacheSize: size)?.evict());
      }
      unawaited(
        _store.delete(parsed.fileName).catchError((Object e) {
          appLogger.w('AvatarPicker: could not discard an unsaved import ($e)');
        }),
      );
    }
  }

  void _tvNudge(int dir) {
    if (!_tvScroll.hasClients) return;
    final pos = _tvScroll.position;
    final target = (pos.pixels + dir * 240).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (target != pos.pixels) _tvScroll.jumpTo(target);
  }

  void _focusTvActiveRow() {
    for (final target in _tvNav.targets) {
      if (target.canFocus && target.requestFocus()) return;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    // Warm the first screenful of every row (their 256 decodes are shared with
    // the preview) once the route has settled, so scrolling never decodes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final row in KAvatarCatalog.rows.take(3)) {
        for (final key in row.keys.take(5)) {
          _precache(ProfileAvatarKey.catalog(key));
        }
      }
    });
  }

  void _precache(String key) {
    final image = avatarKeyImageProvider(key, cacheSize: kAvatarPickerCacheSize);
    if (image != null) unawaited(precacheImage(image, context, onError: (_, _) {}));
  }

  Future<void> _loadCustom() async {
    try {
      final keys = await _store.listCustom(profileId: widget.profile.id);
      if (!mounted) return;
      setState(() => _custom = keys);
      keys.take(6).forEach(_precache);
    } catch (e) {
      appLogger.d('AvatarPicker: could not list custom avatars ($e)');
    }
  }

  void _select(String? key) {
    if (_draft == key) return;
    setState(() => _draft = key);
  }

  /// An import is running (picker, crop or re-encode): a second tap waits.
  bool _importing = false;

  Future<void> _addPhoto() async {
    if (_importing) return;
    _importing = true;
    try {
      await _importPhoto();
    } finally {
      _importing = false;
    }
  }

  Future<void> _importPhoto() async {
    final Uint8List? bytes;
    try {
      bytes = await widget.pickImage();
    } catch (e) {
      appLogger.w('AvatarPicker: image picker failed', error: e);
      if (mounted) showErrorSnackBar(context, t.profiles.avatarPicker.importFailed);
      return;
    }
    if (bytes == null || !mounted) return;
    final crop = await widget.crop(context, bytes);
    if (crop == null || !mounted) return;
    try {
      final key = await _store.importCustom(bytes, profileId: widget.profile.id, crop: crop);
      if (!mounted) {
        // Left the picker while the file was being written: nothing owns it.
        unawaited(_store.delete(key.substring(ProfileAvatarKey.filePrefix.length)).catchError((Object _) {}));
        return;
      }
      _pendingImports.add(key);
      setState(() {
        _custom = [key, ..._custom];
        _draft = key;
      });
      _precache(key);
    } catch (e, st) {
      appLogger.w('AvatarPicker: could not import the photo', error: e, stackTrace: st);
      if (mounted) showErrorSnackBar(context, t.profiles.avatarPicker.importFailed);
    }
  }

  Future<void> _customMenu(String key) async {
    final delete = await showKSheet<bool>(
      context,
      builder: (sheetContext) => KSheetMenuBody(
        children: [
          KSheetGroup(
            children: [
              KSheetRow(
                icon: Symbols.delete_rounded,
                label: t.profiles.avatarPicker.delete,
                destructive: true,
                onTap: () => Navigator.of(sheetContext).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (delete != true || !mounted) return;
    await _deleteCustom(key);
  }

  Future<void> _deleteCustom(String key) async {
    final provider = context.read<ActiveProfileProvider>();
    final users = [
      for (final p in provider.profiles)
        if (p.avatarKey == key) p,
    ];
    final confirmed = await showConfirmDialog(
      context,
      title: t.profiles.avatarPicker.deleteTitle,
      message: users.isEmpty
          ? t.profiles.avatarPicker.deleteMessage
          : t.profiles.avatarPicker.deleteMessageUsed(names: users.map((p) => p.displayName).join(', ')),
      confirmText: t.profiles.avatarPicker.delete,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      for (final p in users) {
        await provider.setAvatar(p.id, null);
      }
      final parsed = ProfileAvatarKey.parse(key);
      if (parsed is FileAvatarKey) await _store.delete(parsed.fileName);
    } catch (e, st) {
      // Still on disk or still in use: leave the row as it is.
      appLogger.w('AvatarPicker: could not delete the avatar', error: e, stackTrace: st);
      if (mounted) showErrorSnackBar(context, t.profiles.avatarPicker.deleteFailed);
      return;
    }
    for (final size in kProfileAvatarCacheWidths) {
      unawaited(avatarKeyImageProvider(key, cacheSize: size)?.evict());
    }
    if (!mounted) return;
    _pendingImports.remove(key);
    setState(() {
      _custom = [
        for (final k in _custom)
          if (k != key) k,
      ];
      if (_current == key) _current = null;
      if (_draft == key) _draft = null;
    });
  }

  Future<void> _save() async {
    final applied = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            AvatarConfirmScreen(profile: widget.profile, fromKey: _current, toKey: _draft, uploader: widget.uploader),
      ),
    );
    if (applied == true) {
      // The avatar is saved: this visit's imports are kept.
      _saved = true;
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Widget _buildTv(BuildContext context, String? derivedUrl, String accountLabel, String draftName) {
    const double tvTile = 124;
    const double tvTileGap = 28;
    final sections =
        <
          ({
            String id,
            String title,
            ValueKey<String>? rowKey,
            List<({String? key, String tileKey, String label, bool isAccount})> items,
          })
        >[
          if (_custom.isNotEmpty)
            (
              id: 'mine',
              title: t.profiles.avatarPicker.mine,
              rowKey: null,
              items: [
                for (final key in _custom)
                  (key: key, tileKey: 'avatar-tile-$key', label: t.profiles.avatarPicker.customName, isAccount: false),
              ],
            ),
          for (final row in KAvatarCatalog.rows)
            (
              id: row.id,
              title: row.title,
              rowKey: ValueKey('avatar-row-${row.id}'),
              items: [
                for (final slug in row.keys)
                  (
                    key: ProfileAvatarKey.catalog(slug),
                    tileKey: 'avatar-tile-${ProfileAvatarKey.catalog(slug)}',
                    label: KAvatarCatalog.nameFor(slug),
                    isAccount: false,
                  ),
              ],
            ),
          (
            id: 'other',
            title: t.profiles.avatarPicker.other,
            rowKey: null,
            items: [(key: null, tileKey: 'avatar-tile-account', label: accountLabel, isAccount: true)],
          ),
        ];

    final targets = <KTvRowFocus>[];
    for (final s in sections) {
      final f = _tvRow(s.id)
        ..count = s.items.length
        ..slot = tvTile + tvTileGap;
      targets.add(f);
    }
    _tvNav.targets = targets;

    if (!_tvInitialFocused) {
      _tvInitialFocused = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusTvActiveRow();
      });
    }

    final changed = _draft != _current;

    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KProfileBackground(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) => handleBackKeyAction(event, () => Navigator.of(context).maybePop()),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 500,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(KTv.padH, KTv.padV, 48, KTv.padV),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          KTvBackButton(
                            focusNode: _tvBackNode,
                            label: MaterialLocalizations.of(context).backButtonTooltip,
                            onSelect: () => Navigator.of(context).maybePop(),
                            onKeyEvent: (_, event) {
                              if (!event.isActionable) return KeyEventResult.ignored;
                              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                                _tvSaveNode.requestFocus();
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                _focusTvActiveRow();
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
                                    child: AvatarKeyCircle(
                                      avatarKey: _draft,
                                      size: 180,
                                      profile: widget.profile,
                                      avatarUrl: derivedUrl,
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Text(
                                    '${widget.profile.displayName} · $draftName',
                                    key: const ValueKey('avatar-picker-preview-name'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: KText.title.copyWith(fontSize: 26, fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 36),
                                  Focus(
                                    canRequestFocus: false,
                                    onKeyEvent: (_, event) {
                                      if (!event.isActionable) return KeyEventResult.ignored;
                                      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                        _tvBackNode.requestFocus();
                                        return KeyEventResult.handled;
                                      }
                                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                                        _focusTvActiveRow();
                                        return KeyEventResult.handled;
                                      }
                                      return KeyEventResult.ignored;
                                    },
                                    child: Opacity(
                                      opacity: changed ? 1.0 : 0.4,
                                      child: SizedBox(
                                        width: 300,
                                        child: KTvPanelButton(
                                          key: const ValueKey('avatar-picker-save'),
                                          focusNode: _tvSaveNode,
                                          label: t.profiles.avatarPicker.save,
                                          primary: changed,
                                          onSelect: changed ? () => unawaited(_save()) : () {},
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: KTv.padV),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(KTv.focusBleed, 0, KTv.padH, 16),
                            child: KTvPageTitle(t.profiles.avatarPicker.title, fontSize: 56, letterSpacing: -1.4),
                          ),
                          Expanded(
                            child: ListView.builder(
                              controller: _tvScroll,
                              clipBehavior: Clip.hardEdge,
                              padding: const EdgeInsets.only(bottom: KTv.padV * 2),
                              addAutomaticKeepAlives: false,
                              itemCount: sections.length,
                              itemBuilder: (context, sIndex) {
                                final section = sections[sIndex];
                                final focus = _tvRow(section.id);
                                return KTvRowHost(
                                  key: section.rowKey,
                                  focus: focus,
                                  nav: _tvNav,
                                  child: Padding(
                                    padding: EdgeInsets.only(top: sIndex == 0 ? 4 : 28),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(KTv.focusBleed, 0, KTv.padH, 4),
                                          child: Text(
                                            section.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: KText.section.copyWith(fontSize: 30, letterSpacing: -0.4),
                                          ),
                                        ),
                                        SizedBox(
                                          height: tvTile + 2 * KTv.focusBleed,
                                          child: ListView.builder(
                                            controller: focus.scroll,
                                            scrollDirection: Axis.horizontal,
                                            clipBehavior: Clip.none,
                                            addAutomaticKeepAlives: false,
                                            addSemanticIndexes: false,
                                            itemExtent: tvTile + tvTileGap,
                                            padding: const EdgeInsets.fromLTRB(
                                              KTv.focusBleed,
                                              KTv.focusBleed,
                                              KTv.padH,
                                              KTv.focusBleed,
                                            ),
                                            itemCount: section.items.length,
                                            itemBuilder: (context, i) {
                                              final entry = section.items[i];
                                              return Padding(
                                                padding: const EdgeInsets.only(right: tvTileGap),
                                                child: _TvAvatarTile(
                                                  key: ValueKey(entry.tileKey),
                                                  index: i,
                                                  size: tvTile,
                                                  selected: _draft == entry.key,
                                                  label: entry.label,
                                                  onSelect: () => _select(entry.key),
                                                  onKeyEvent: i == 0
                                                      ? (_, event) {
                                                          if (event.isActionable &&
                                                              event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                                                            (changed ? _tvSaveNode : _tvBackNode).requestFocus();
                                                            return KeyEventResult.handled;
                                                          }
                                                          return KeyEventResult.ignored;
                                                        }
                                                      : null,
                                                  child: AvatarKeyCircle(
                                                    avatarKey: entry.key,
                                                    size: tvTile,
                                                    profile: widget.profile,
                                                    avatarUrl: entry.isAccount ? derivedUrl : null,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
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
    // Tablets: header and Save sit in the centred 680 column; rows run edge to edge.
    final gutters = kinoraSettingsGutters(context);
    final accountLabel = accountPhotoLabel(widget.profile, derivedUrl);
    final draftName = avatarKeyName(_draft) ?? accountLabel;

    if (kinoraTvLayout(context)) {
      return _buildTv(context, derivedUrl, accountLabel, draftName);
    }

    return Scaffold(
      backgroundColor: KColors.bg,
      body: KProfileBackground(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(18 + gutters.left, top + 10, 18 + gutters.right, 0),
              child: Row(
                children: [
                  const KGlassBackButton(),
                  Expanded(
                    child: Text(
                      t.profiles.avatarPicker.title,
                      textAlign: TextAlign.center,
                      style: KText.section.copyWith(fontSize: 17),
                    ),
                  ),
                  // Balances the back circle so the title stays centred.
                  const SizedBox(width: 42),
                ],
              ),
            ),
            const SizedBox(height: 14),
            KAvatarRing(
              size: 112,
              inset: 10,
              child: AvatarKeyCircle(avatarKey: _draft, size: 92, profile: widget.profile, avatarUrl: derivedUrl),
            ),
            const SizedBox(height: 10),
            Text(
              '${widget.profile.displayName} · $draftName',
              key: const ValueKey('avatar-picker-preview-name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KText.callout.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(240),
                slivers: [
                  SliverToBoxAdapter(
                    child: _Section(title: t.profiles.avatarPicker.mine, child: _mineRow()),
                  ),
                  for (final row in KAvatarCatalog.rows)
                    SliverToBoxAdapter(
                      key: ValueKey('avatar-row-${row.id}'),
                      child: _Section(title: row.title, child: _catalogRow(row)),
                    ),
                  SliverToBoxAdapter(
                    child: _Section(
                      title: t.profiles.avatarPicker.other,
                      child: SizedBox(
                        height: _tile + 28,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: _rowPad),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _Tile(
                              key: const ValueKey('avatar-tile-account'),
                              size: _tile,
                              selected: _draft == null,
                              label: accountLabel,
                              onTap: () => _select(null),
                              child: AvatarKeyCircle(
                                avatarKey: null,
                                size: _tile,
                                profile: widget.profile,
                                avatarUrl: derivedUrl,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20 + gutters.left, 8, 20 + gutters.right, bottom + 14),
              child: SizedBox(
                width: double.infinity,
                child: KWhiteButton(
                  key: const ValueKey('avatar-picker-save'),
                  label: t.profiles.avatarPicker.save,
                  height: 50,
                  fontSize: 17,
                  onTap: _draft == _current ? null : _save,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mineRow() {
    return SizedBox(
      height: _tile + 4,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _rowPad),
        scrollCacheExtent: const ScrollCacheExtent.pixels(160),
        itemExtent: _tile + _tileGap,
        itemCount: _custom.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(right: _tileGap),
              child: Align(
                child: Semantics(
                  button: true,
                  label: t.profiles.avatarPicker.addPhoto,
                  child: Pressable(
                    key: const ValueKey('avatar-add-photo'),
                    onTap: _addPhoto,
                    child: Container(
                      width: _tile,
                      height: _tile,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0x14FFFFFF),
                        border: Border.all(color: const Color(0x33FFFFFF)),
                      ),
                      child: const Center(
                        child: AppIcon(Symbols.add_rounded, size: 30, weight: 300, color: Color(0xD9FFFFFF)),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          final key = _custom[i - 1];
          return Padding(
            padding: const EdgeInsets.only(right: _tileGap),
            child: Align(
              child: _Tile(
                key: ValueKey('avatar-tile-$key'),
                size: _tile,
                selected: _draft == key,
                label: t.profiles.avatarPicker.customName,
                onTap: () => _select(key),
                onLongPress: () => unawaited(_customMenu(key)),
                child: AvatarKeyCircle(avatarKey: key, size: _tile, profile: widget.profile),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _catalogRow(KAvatarRow row) {
    return SizedBox(
      height: _tile + 4,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _rowPad),
        scrollCacheExtent: const ScrollCacheExtent.pixels(160),
        itemExtent: _tile + _tileGap,
        itemCount: row.keys.length,
        itemBuilder: (context, i) {
          final key = ProfileAvatarKey.catalog(row.keys[i]);
          return Padding(
            padding: const EdgeInsets.only(right: _tileGap),
            child: Align(
              child: _Tile(
                key: ValueKey('avatar-tile-$key'),
                size: _tile,
                selected: _draft == key,
                label: KAvatarCatalog.nameFor(row.keys[i]),
                onTap: () => _select(key),
                child: AvatarKeyCircle(avatarKey: key, size: _tile, profile: widget.profile),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(title, style: KText.section.copyWith(fontSize: 17)),
          ),
          child,
        ],
      ),
    );
  }
}

/// One avatar of a row. Selection is transform and opacity only: the photo
/// shrinks to 0.9 and a white 2.5 px ring fades in around it with a 3 px black gap.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.size,
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
  });

  final double size;
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  static const double _scale = 0.9;
  static const double _gap = 3;
  static const double _ring = 2.5;

  @override
  Widget build(BuildContext context) {
    final outset = (size - size * _scale) / 2 - _gap - _ring;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        pressedScale: 0.94,
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: AnimatedScale(
                  scale: selected ? _scale : 1,
                  duration: KMotion.d(context, KMotion.fast),
                  curve: KMotion.easeOut,
                  child: child,
                ),
              ),
              Positioned(
                left: outset,
                top: outset,
                right: outset,
                bottom: outset,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: KMotion.d(context, KMotion.fast),
                    child: DecoratedBox(
                      key: selected ? const ValueKey('avatar-selected-ring') : null,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFFFFFFF), width: _ring),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TvAvatarTile extends StatelessWidget {
  const _TvAvatarTile({
    super.key,
    required this.index,
    required this.size,
    required this.selected,
    required this.label,
    required this.onSelect,
    required this.child,
    this.onKeyEvent,
  });

  final int index;
  final double size;
  final bool selected;
  final String label;
  final VoidCallback onSelect;
  final FocusOnKeyEventCallback? onKeyEvent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      borderRadius: BorderRadius.circular(size / 2),
      semanticLabel: label,
      onSelect: onSelect,
      onKeyEvent: onKeyEvent,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Padding(padding: EdgeInsets.all(selected ? 6 : 0), child: child),
            ),
            if (selected)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('avatar-selected-ring'),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFFFFFFF), width: 3.5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
