import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../utils/track_label_builder.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';
import '../../../widgets/video_controls/sheets/subtitle_search_sheet.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';
import '../../tokens.dart';
import 'tv_track_options.dart';

/// Panel width on the 1920 canvas (Reproductor mockup).
const double kTvTrackPanelWidth = KTvPanel.width;

/// The right-hand "Audio y subtítulos" panel of the TV player: an Audio group
/// and a Subtitles group, the active row filled white with a check.
///
/// Picks go through the same player / [TrackControlsState] callbacks the
/// phone and desktop track sheet uses ([TrackSheet]); only the surface is new.
/// A flat panel (no blur) so it stays cheap over the video.
class KTvTrackPanel extends StatefulWidget {
  const KTvTrackPanel({
    super.key,
    required this.player,
    required this.state,
    required this.onClose,
    this.onActivity,
    this.startOnSubtitles = false,
  });

  final Player player;
  final TrackControlsState state;

  /// Left or Back: close the panel.
  final VoidCallback onClose;

  /// Any key while the panel is open, to keep the OSD up.
  final VoidCallback? onActivity;

  /// Opened from the subtitles button: the D-pad starts on the subtitle in use, not on the audio.
  final bool startOnSubtitles;

  @override
  State<KTvTrackPanel> createState() => _KTvTrackPanelState();
}

class _KTvTrackPanelState extends State<KTvTrackPanel> {
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event.isActionable) widget.onActivity?.call();
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (event.isActionable) widget.onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  Widget _group(
    String? title,
    List<KTvTrackOption> options, {
    required int firstIndex,
    required int autofocusIndex,
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 12),
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: KTv.textSmall,
                  fontWeight: FontWeight.w600,
                  color: Color(0x8CFFFFFF),
                ),
              ),
            ),
          KTvListGroup(
            children: [
              for (var i = 0; i < options.length; i++)
                KTvListRow(
                  key: ValueKey('ktv-track-${firstIndex + i}'),
                  autofocus: firstIndex + i == autofocusIndex,
                  selected: options[i].selected,
                  semanticLabel: options[i].label.joined,
                  onSelect: () => options[i].onSelect(),
                  onKeyEvent: _onKey,
                  fontSize: KTv.textBody,
                  child: _label(options[i], icon),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Nothing to pick yet (e.g. live TV before its tracks load): a focusable
  /// row so focus lands inside the panel and Left / Back still close it.
  Widget _emptyState() {
    return KTvListGroup(
      children: [
        KTvListRow(
          key: const ValueKey('ktv-track-empty'),
          autofocus: true,
          label: t.videoControls.noTracksAvailable,
          fontSize: KTv.textBody,
          semanticLabel: t.videoControls.noTracksAvailable,
          onKeyEvent: _onKey,
        ),
      ],
    );
  }

  Widget _label(KTvTrackOption opt, IconData? icon) {
    return Builder(
      builder: (context) {
        final fg = DefaultTextStyle.of(context).style.color ?? KColors.text;
        return Row(
          children: [
            if (icon != null) ...[AppIcon(icon, size: 28, color: fg), const SizedBox(width: 16)],
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: opt.label.primary,
                  style: TextStyle(fontFamily: 'Inter', fontSize: KTv.textBody, fontWeight: FontWeight.w600, color: fg),
                  children: [
                    if (opt.label.secondary != null)
                      TextSpan(
                        text: '   ${opt.label.secondary}',
                        style: TextStyle(
                          fontSize: KTv.textSmall,
                          fontWeight: FontWeight.w500,
                          color: fg.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (opt.selected) AppIcon(Symbols.check_rounded, size: 28, weight: 700, color: fg),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final state = widget.state;
    return StreamBuilder<Tracks>(
      stream: player.streams.tracks,
      initialData: player.state.tracks,
      builder: (context, tracksSnapshot) {
        final tracks = tracksSnapshot.data;
        return StreamBuilder<TrackSelection>(
          stream: player.streams.track,
          initialData: player.state.track,
          builder: (context, selSnapshot) {
            final selection = selSnapshot.data ?? player.state.track;
            // A lone audio is listed too: the audio icon opens here, and with only subtitles in it, it looks like the
            // subtitles one.
            final audio = ktvAudioOptions(player, state, tracks, selection);
            final subs = ktvSubtitleOptions(player, state, tracks, selection);
            final all = [...audio, ...subs];
            // Within the list that was asked for: "Off" is always marked when there are no subtitles, an audio may not be.
            final onSubtitles = subs.isNotEmpty && (widget.startOnSubtitles || audio.isEmpty);
            final selected = (onSubtitles ? subs : audio).indexWhere((o) => o.selected);
            final auto = (onSubtitles ? audio.length : 0) + (selected < 0 ? 0 : selected);
            final search = state.canSearchSubtitles
                ? KTvTrackOption(TrackLabel(t.videoControls.searchSubtitles), false, _openSearch)
                : null;
            return SizedBox(
              width: kTvTrackPanelWidth,
              height: double.infinity,
              child: KTvSidePanelSurface(
                child: KTvPanelScaffold(
                  title: t.videoControls.tracksButton,
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (audio.isNotEmpty)
                        _group(t.videoControls.audioLabel, audio, firstIndex: 0, autofocusIndex: auto),
                      if (subs.isNotEmpty)
                        _group(t.videoControls.subtitlesLabel, subs, firstIndex: audio.length, autofocusIndex: auto),
                      if (search != null)
                        _group(
                          null,
                          [search],
                          firstIndex: all.length,
                          autofocusIndex: all.isEmpty ? 0 : -1,
                          icon: Symbols.search_rounded,
                        ),
                      if (all.isEmpty && search == null) _emptyState(),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openSearch() {
    final state = widget.state;
    state.onCancelAutoHide?.call();
    OverlaySheetController.of(context)
        .show(
          builder: (_) => SubtitleSearchSheet(
            ratingKey: state.ratingKey,
            serverId: state.serverId!,
            mediaTitle: state.mediaTitle,
            onSubtitleDownloaded: state.onSubtitleDownloaded,
          ),
        )
        .whenComplete(() => state.onStartAutoHide?.call());
  }
}
