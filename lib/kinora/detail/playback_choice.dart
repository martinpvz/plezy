import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_stream.dart';
import '../../media/media_version.dart';
import '../../models/transcode_quality_preset.dart';
import '../../utils/codec_utils.dart';
import '../../utils/formatters.dart';
import '../../utils/quality_preset_labels.dart';
import '../../utils/resolution_label.dart';
import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../motion/bitmap_scale.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../settings/choice_sheets.dart';
import '../settings/settings_style.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_list.dart';

/// What the detail page will hand the player when Play is pressed: which file
/// (version) and at which quality, picked for this visit only. Shared by the
/// phone / tablet sheet and the TV side panel, which both edit one of these
/// and never start playback themselves.
///
/// Created with the page's defaults (the saved version, the startup quality
/// the player itself would use); [versionChanged] / [qualityChanged] say
/// whether the user moved off them, so an untouched page plays exactly as it
/// always did.
class KPlaybackChoice extends ChangeNotifier {
  KPlaybackChoice({
    required this.itemKey,
    required this.canTranscode,
    this._versions = const [],
    int versionIndex = 0,
    TranscodeQualityPreset defaultPreset = TranscodeQualityPreset.original,
    TranscodeQualityPreset? preset,
    this.durationMs,
  }) : _initialVersionIndex = versionIndex,
       _versionIndex = versionIndex,
       defaultPreset = canTranscode ? defaultPreset : TranscodeQualityPreset.original,
       _preset = canTranscode ? (preset ?? defaultPreset) : TranscodeQualityPreset.original;

  /// The item this choice is for (its `globalKey`).
  final String itemKey;

  /// The backend can transcode and its server is reachable.
  final bool canTranscode;

  /// Runtime for the size estimates; filled in later when the page's first
  /// copy of the item had none.
  int? durationMs;

  /// The quality the player starts at with no explicit pick.
  final TranscodeQualityPreset defaultPreset;

  /// Told when the user picks a quality (never on a late version load), so the
  /// page can carry the pick over to the next episode it describes.
  ValueChanged<TranscodeQualityPreset>? onPresetSelected;

  List<MediaVersion> _versions;
  int _initialVersionIndex;
  int _versionIndex;
  TranscodeQualityPreset _preset;

  List<MediaVersion> get versions => _versions;
  int get versionIndex => _versionIndex;
  TranscodeQualityPreset get preset => _preset;

  MediaVersion? get version => _versionIndex >= 0 && _versionIndex < _versions.length ? _versions[_versionIndex] : null;

  /// Something to choose: several versions, or a quality ladder.
  bool get available => canTranscode || _versions.length > 1;

  bool get versionChanged => _versions.length > 1 && _versionIndex != _initialVersionIndex;
  bool get qualityChanged => canTranscode && _preset != defaultPreset;
  bool get touched => versionChanged || qualityChanged;

  /// Late arrival of the version list (and the saved index) once resolved.
  /// A version the user already picked is kept.
  ///
  /// [resetPick] drops an unsaved pick: the saved version changed elsewhere
  /// (in the player, or "Play version"), so the page follows it.
  void setVersions(List<MediaVersion> versions, int savedIndex, {bool resetPick = false}) {
    if (listEquals(versions, _versions) &&
        savedIndex == _initialVersionIndex &&
        (!resetPick || _versionIndex == _initialVersionIndex)) {
      return;
    }
    final picked = !resetPick && _versionIndex != _initialVersionIndex;
    _versions = versions;
    _initialVersionIndex = savedIndex.clamp(0, versions.isEmpty ? 0 : versions.length - 1);
    if (!picked || _versionIndex >= versions.length) _versionIndex = _initialVersionIndex;
    notifyListeners();
  }

  void selectVersion(int index) {
    if (index < 0 || index >= _versions.length || index == _versionIndex) return;
    _versionIndex = index;
    notifyListeners();
  }

  void selectPreset(TranscodeQualityPreset preset) {
    if (!canTranscode || preset == _preset) return;
    _preset = preset;
    onPresetSelected?.call(preset);
    notifyListeners();
  }

  /// The picked version was written to the saved preference: it is the new
  /// baseline, so a second Play does not write it again.
  void markVersionSaved() {
    if (_initialVersionIndex == _versionIndex) return;
    _initialVersionIndex = _versionIndex;
    notifyListeners();
  }

  /// Text of the round button: the resolution Play will deliver. The chosen
  /// version's own resolution on Original (or when the preset is a ceiling the
  /// file already fits under, so it plays as is), else the preset's.
  String? get label {
    final v = version;
    if (_preset.isOriginal || _preset.coversSource(bitrateKbps: v?.bitrate, heightPx: v?.resolutionHeight)) {
      return kVersionResolutionLabel(v);
    }
    final height = _preset.resolutionHeight;
    return height == null ? null : resolutionDisplayLabel('$height');
  }
}

/// "4K", "1080p", "720p", "SD"... of [version]; null when it reports nothing.
String? kVersionResolutionLabel(MediaVersion? version) {
  if (version == null) return null;
  final raw = version.videoResolution?.trim();
  if (raw != null && raw.isNotEmpty) return resolutionDisplayLabel(raw);
  final fromSize = resolutionLabelFromDimensions(version.width, version.height);
  return fromSize == null ? null : resolutionDisplayLabel(fromSize);
}

MediaStream? _videoStream(MediaVersion version) {
  for (final part in version.parts) {
    for (final stream in part.streams) {
      if (stream.kind == MediaStreamKind.video) return stream;
    }
  }
  return null;
}

int? _versionSizeBytes(MediaVersion? version) {
  if (version == null || version.parts.isEmpty) return null;
  var total = 0;
  for (final p in version.parts) {
    final s = p.sizeBytes;
    if (s == null || s <= 0) return null;
    total += s;
  }
  return total > 0 ? total : null;
}

/// "4K HDR" (the version's name first when it has one).
String kVersionTitle(MediaVersion version) {
  final video = _videoStream(version);
  final res = kVersionResolutionLabel(version);
  final range = video != null && (video.hdr || video.dolbyVision) ? 'HDR' : null;
  final tech = [?res, ?range].join(' ');
  final name = version.name;
  if (name != null && name.isNotEmpty) return tech.isEmpty ? name : '$name · $tech';
  return tech.isEmpty ? version.displayLabel : tech;
}

/// "Dolby Vision · HEVC · 58 GB".
String? kVersionSubtitle(MediaVersion version) {
  final video = _videoStream(version);
  final codec = version.videoCodec;
  final size = _versionSizeBytes(version);
  final parts = [
    if (video != null && video.dolbyVision) 'Dolby Vision',
    if (codec != null && codec.isNotEmpty) CodecUtils.formatVideoCodec(codec),
    if (size != null) ByteFormatter.formatBytes(size),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

// ----------------------------------------------------------------- widgets ---

/// The round button's content on the phone row: the label, or a tune glyph
/// when the file reports no resolution.
class KPlaybackChoiceGlyph extends StatelessWidget {
  const KPlaybackChoiceGlyph({super.key, required this.label, this.color = Colors.white});

  final String? label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (label == null) return AppIcon(Symbols.tune_rounded, size: 22, color: color);
    return Text(
      label!,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w800, height: 1, color: color),
    );
  }
}

Widget _check() => Builder(
  builder: (context) => AppIcon(
    Symbols.check_rounded,
    size: 22,
    weight: 600,
    color: KTvRowFocused.of(context) ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
  ),
);

/// The VERSIÓN and CALIDAD sections, live against [choice]. A version tap
/// keeps the host open; a quality tap calls [onQualityPicked] (which closes it).
class KPlaybackChoiceSections extends StatelessWidget {
  const KPlaybackChoiceSections({super.key, required this.choice, required this.onQualityPicked});

  final KPlaybackChoice choice;
  final VoidCallback onQualityPicked;

  @override
  Widget build(BuildContext context) {
    final tv = kinoraTvLayout(context);
    return ListenableBuilder(
      listenable: choice,
      builder: (context, _) {
        final versions = choice.versions;
        final showVersions = versions.length > 1;
        final selectedVersion = choice.version;
        final children = <Widget>[];
        if (showVersions) {
          if (tv) {
            children.add(
              KSheetGroup(
                label: t.kinoraDetail.versionSection,
                children: [
                  for (final (i, v) in versions.indexed)
                    Semantics(
                      selected: i == choice.versionIndex,
                      child: KSettingsRow(
                        key: ValueKey('kplay-version-$i'),
                        autofocus: i == choice.versionIndex,
                        title: Text(kVersionTitle(v), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: kVersionSubtitle(v) == null ? null : Text(kVersionSubtitle(v)!, maxLines: 1),
                        trailing: i == choice.versionIndex ? _check() : null,
                        tvHeight: 76,
                        onTap: () => choice.selectVersion(i),
                      ),
                    ),
                ],
              ),
            );
          } else {
            children.add(
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KSheetSectionLabel(t.kinoraDetail.versionSection),
                  for (final (i, v) in versions.indexed) ...[
                    if (i > 0) const SizedBox(height: KSheetMenu.tileGap),
                    _VersionTile(
                      key: ValueKey('kplay-version-$i'),
                      title: kVersionTitle(v),
                      subtitle: kVersionSubtitle(v),
                      selected: i == choice.versionIndex,
                      onTap: () => choice.selectVersion(i),
                    ),
                  ],
                ],
              ),
            );
          }
        }
        if (choice.canTranscode) {
          children.add(
            KSheetGroup(
              label: t.kinoraDetail.qualitySection,
              children: [
                for (final p in TranscodeQualityPreset.displayOrder)
                  Semantics(
                    selected: p == choice.preset,
                    child: KSettingsRow(
                      key: ValueKey('kplay-quality-${p.name}'),
                      autofocus: !showVersions && p == choice.preset,
                      title: Text(qualityPresetLabel(p), maxLines: 1, overflow: TextOverflow.ellipsis),
                      value: _sizeText(p, selectedVersion),
                      trailing: p == choice.preset ? _check() : null,
                      tvHeight: 76,
                      onTap: () {
                        choice.selectPreset(p);
                        onQualityPicked();
                      },
                    ),
                  ),
              ],
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: tv ? 24 : KSheetMenu.blockGap), c],
          ],
        );
      },
    );
  }

  Widget? _sizeText(TranscodeQualityPreset p, MediaVersion? version) {
    final size = qualityPresetSizeEstimate(
      preset: p,
      sourceBitrateKbps: version?.bitrate,
      sourceDurationMs: choice.durationMs,
      sourceSizeBytes: _versionSizeBytes(version),
    );
    return size == null ? null : Text(size);
  }
}

/// One selectable version: outlined when it is the chosen one.
class _VersionTile extends StatelessWidget {
  const _VersionTile({super.key, required this.title, required this.subtitle, required this.selected, this.onTap});

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0x1FFFFFFF) : KSheetMenu.tileFill,
            borderRadius: const BorderRadius.all(Radius.circular(KSheetMenu.tileRadius)),
            border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 1.5),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: KColors.text,
                      ),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: KColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
              if (selected) ...[const SizedBox(width: 10), _check()],
            ],
          ),
        ),
      ),
    );
  }
}

/// Phone / tablet: the "Reproducir en…" bottom sheet over [choice].
Future<void> showKPlaybackChoiceSheet(BuildContext context, KPlaybackChoice choice) {
  final height = MediaQuery.sizeOf(context).height;
  return showKSheet<void>(
    context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : double.infinity,
      maxHeight: height * 0.9,
    ),
    builder: (sheetContext) => KSheetMenuBody(
      children: [
        KSheetTitle(t.kinoraDetail.playInTitle, message: t.kinoraDetail.playInSubtitle),
        KPlaybackChoiceSections(
          choice: choice,
          onQualityPicked: () {
            if (ModalRoute.isCurrentOf(sheetContext) ?? false) Navigator.of(sheetContext).pop();
          },
        ),
      ],
    ),
  );
}

/// Desktop: the same choice as an anchored glass popover under the round
/// button ([anchor] is the button's rect in the navigator's coordinates), as
/// in the mockup. A version tap keeps it open; a quality tap closes it.
Future<void> showKPlaybackChoicePopover(BuildContext context, KPlaybackChoice choice, {required Rect anchor}) {
  return Navigator.of(context).push<void>(
    _PlaybackPopoverRoute(
      choice: choice,
      anchor: anchor,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: KMotion.reduced(context),
    ),
  );
}

class _PlaybackPopoverRoute extends PopupRoute<void> {
  _PlaybackPopoverRoute({
    required this.choice,
    required this.anchor,
    required this.barrierLabel,
    this.reducedMotion = false,
  });

  final KPlaybackChoice choice;
  final Rect anchor;

  /// Reduced motion at the time it opened: the route's durations take no context.
  final bool reducedMotion;

  // Made once, on the first build, and let go with the route.
  CurvedAnimation? _curve;
  CurvedAnimation? _fade;

  @override
  void dispose() {
    _curve?.dispose();
    _fade?.dispose();
    super.dispose();
  }

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => reducedMotion ? Duration.zero : KMotion.normal;

  @override
  Duration get reverseTransitionDuration => reducedMotion ? Duration.zero : KMotion.fast;

  static const double width = 300;

  /// About how tall the popover usually is: the least room worth opening below for.
  static const double _typicalHeight = 360;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // Centred under the button, kept inside the window and clear of the sidebar.
    final minLeft = padding.left + 12;
    final left = (anchor.center.dx - width / 2).clamp(minLeft, math.max(minLeft, size.width - width - 12)).toDouble();
    // Below the button when there is room, else above it (and the taller side
    // when neither fits the content): never past the window's edge.
    const gap = 8.0;
    const margin = 12.0;
    final below = size.height - padding.bottom - anchor.bottom - gap - margin;
    final above = anchor.top - padding.top - gap - margin;
    final up = below < _typicalHeight && above > below;
    final maxHeight = math.max(0.0, up ? above : below);
    final curve = _curve ??= CurvedAnimation(parent: animation, curve: KMotion.springOut, reverseCurve: Curves.easeIn);
    final fade = _fade ??= CurvedAnimation(parent: animation, curve: KMotion.easeOut);
    final origin = Alignment((anchor.center.dx - left) / (width / 2) - 1, up ? 1 : -1);
    return Stack(
      children: [
        Positioned(
          left: left,
          top: up ? null : anchor.bottom + gap,
          bottom: up ? size.height - anchor.top + gap : null,
          width: width,
          child: FadeTransition(
            opacity: fade,
            child: _PopoverGrow(
              animation: curve,
              alignment: origin,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: FlatGlassScope(
                  child: GlassSurface(
                    key: const ValueKey('kplay-popover'),
                    borderRadius: const BorderRadius.all(Radius.circular(22)),
                    tint: const Color(0x8C28282E),
                    shadow: false,
                    padding: const EdgeInsets.all(8),
                    child: SingleChildScrollView(
                      child: _PlaybackPopoverBody(
                        choice: choice,
                        onQualityPicked: () {
                          if (isCurrent) Navigator.of(context).pop();
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PopoverGrow extends AnimatedWidget {
  const _PopoverGrow({required Animation<double> animation, required this.alignment, required this.child})
    : super(listenable: animation);

  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final value = (listenable as Animation<double>).value;
    return KBitmapScale(scale: 0.6 + 0.4 * value, alignment: alignment, child: child);
  }
}

class _PlaybackPopoverBody extends StatelessWidget {
  const _PlaybackPopoverBody({required this.choice, required this.onQualityPicked});

  final KPlaybackChoice choice;
  final VoidCallback onQualityPicked;

  static const _label = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: Color(0x99EBEBF5),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: choice,
      builder: (context, _) {
        final versions = choice.versions;
        final showVersions = versions.length > 1;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showVersions) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Text(t.kinoraDetail.versionSection, style: _label),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, v) in versions.indexed)
                      SizedBox(
                        width: versions.length == 2 ? (_PlaybackPopoverRoute.width - 16 - 8 - 6) / 2 : null,
                        child: _PopoverVersion(
                          key: ValueKey('kplay-version-$i'),
                          title: kVersionTitle(v),
                          subtitle: kVersionSubtitle(v),
                          selected: i == choice.versionIndex,
                          onTap: () => choice.selectVersion(i),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (choice.canTranscode) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(12, showVersions ? 10 : 6, 12, 4),
                child: Text(t.kinoraDetail.qualitySection, style: _label),
              ),
              for (final p in TranscodeQualityPreset.displayOrder)
                _PopoverQuality(
                  key: ValueKey('kplay-quality-${p.name}'),
                  title: qualityPresetLabel(p),
                  size: qualityPresetSizeEstimate(
                    preset: p,
                    sourceBitrateKbps: choice.version?.bitrate,
                    sourceDurationMs: choice.durationMs,
                    sourceSizeBytes: _versionSizeBytes(choice.version),
                  ),
                  selected: p == choice.preset,
                  autofocus: !showVersions && p == choice.preset,
                  onTap: () {
                    choice.selectPreset(p);
                    onQualityPicked();
                  },
                ),
            ],
          ],
        );
      },
    );
  }
}

class _PopoverVersion extends StatelessWidget {
  const _PopoverVersion({super.key, required this.title, required this.subtitle, required this.selected, this.onTap});

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            color: selected ? const Color(0x29FFFFFF) : const Color(0x0DFFFFFF),
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            border: Border.all(
              color: selected ? const Color(0xD9FFFFFF) : const Color(0x1FFFFFFF),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: KColors.text,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: Color(0x99EBEBF5)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PopoverQuality extends StatelessWidget {
  const _PopoverQuality({
    super.key,
    required this.title,
    required this.size,
    required this.selected,
    required this.onTap,
    this.autofocus = false,
  });

  final String title;
  final String? size;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          splashFactory: NoSplash.splashFactory,
          hoverColor: const Color(0x14FFFFFF),
          highlightColor: const Color(0x14FFFFFF),
          focusColor: const Color(0x24FFFFFF),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected ? const Color(0x1AFFFFFF) : null,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: KColors.text,
                    ),
                  ),
                ),
                if (size != null)
                  Text(
                    size!,
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: Color(0x99EBEBF5)),
                  ),
                SizedBox(
                  width: 26,
                  child: selected
                      ? const Align(
                          alignment: Alignment.centerRight,
                          child: Icon(Icons.check_rounded, size: 16, color: Colors.white),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
