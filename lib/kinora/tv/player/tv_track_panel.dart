import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../services/playback_subtitle_resolver.dart';
import '../../../services/track_selection_service.dart';
import '../../../utils/track_label_builder.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/video_controls/helpers/track_filter_helper.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';
import '../../../widgets/video_controls/sheets/subtitle_search_sheet.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';
import '../../tokens.dart';

/// Panel width on the 1920 canvas (Reproductor mockup).
const double kTvTrackPanelWidth = KTvPanel.width;

/// One selectable row of the panel.
class _Opt {
  const _Opt(this.label, this.selected, this.onSelect, {this.icon});

  final TrackLabel label;
  final bool selected;
  final VoidCallback onSelect;
  final IconData? icon;
}

/// The right-hand "Audio y subtítulos" panel of the TV player: an Audio group
/// and a Subtitles group, the active row filled white with a check.
///
/// Picks go through the same player / [TrackControlsState] callbacks the
/// phone and desktop track sheet uses ([TrackSheet]); only the surface is new.
/// A flat panel (no blur) so it stays cheap over the video.
class KTvTrackPanel extends StatefulWidget {
  const KTvTrackPanel({super.key, required this.player, required this.state, required this.onClose, this.onActivity});

  final Player player;
  final TrackControlsState state;

  /// Left or Back: close the panel.
  final VoidCallback onClose;

  /// Any key while the panel is open, to keep the OSD up.
  final VoidCallback? onActivity;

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

  Widget _group(String? title, List<_Opt> options, {required int firstIndex, required int autofocusIndex}) {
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
                  onSelect: options[i].onSelect,
                  onKeyEvent: _onKey,
                  fontSize: KTv.textBody,
                  child: _label(options[i]),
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

  Widget _label(_Opt opt) {
    return Builder(
      builder: (context) {
        final fg = DefaultTextStyle.of(context).style.color ?? KColors.text;
        return Row(
          children: [
            if (opt.icon != null) ...[AppIcon(opt.icon, size: 28, color: fg), const SizedBox(width: 16)],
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
            final audio = _audioOptions(tracks, selection);
            final subs = _subtitleOptions(tracks, selection);
            final all = [...audio, ...subs];
            final selected = all.indexWhere((o) => o.selected);
            final auto = selected < 0 ? 0 : selected;
            final search = state.canSearchSubtitles
                ? _Opt(TrackLabel(t.videoControls.searchSubtitles), false, _openSearch, icon: Symbols.search_rounded)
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
                        _group(null, [search], firstIndex: all.length, autofocusIndex: all.isEmpty ? 0 : -1),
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

  List<_Opt> _audioOptions(Tracks? tracks, TrackSelection selection) {
    final state = widget.state;
    final player = widget.player;
    final playerAudio = TrackFilterHelper.extractAndFilterTracks<AudioTrack>(tracks, (t) => t?.audio ?? []);
    final hasExternalSourceAudio = state.sourceAudioTracks.any((track) => track.isExternal);
    final useSource =
        (state.isTranscoding || hasExternalSourceAudio) &&
        state.sourceAudioTracks.length > 1 &&
        state.onSwitchAudioStreamId != null;
    final showSubs = state.hasSubtitleControls(tracks);
    final show = useSource || playerAudio.length > 1 || (!showSubs && playerAudio.isNotEmpty);
    if (!show) return const [];

    if (useSource) {
      final source = state.sourceAudioTracks;
      int? selectedId = state.selectedAudioStreamId;
      if (selectedId == null || !source.any((track) => track.id == selectedId)) {
        selectedId = null;
        if (state.isTranscoding) {
          for (final track in source) {
            if (track.selected) selectedId = track.id;
          }
        } else {
          selectedId = playingSourceAudioTrack(
            selectedMpvTrack: selection.audio,
            mpvTracks: tracks?.audio ?? const <AudioTrack>[],
            sourceTracks: source,
          )?.id;
        }
      }
      return [
        for (final track in source)
          _Opt(track.label, track.id == selectedId, () => state.onSwitchAudioStreamId!(track.id)),
      ];
    }

    final selectedId = selection.audio?.id ?? '';
    return [
      for (var i = 0; i < playerAudio.length; i++)
        _Opt(
          TrackLabelBuilder.audioLabel(
            title: playerAudio[i].title,
            language: playerAudio[i].language,
            codec: playerAudio[i].codec,
            codecProfile: playerAudio[i].codecProfile,
            channels: playerAudio[i].channelsCount,
            index: i,
          ),
          playerAudio[i].id == selectedId,
          () {
            player.selectAudioTrack(playerAudio[i]);
            state.onAudioTrackChanged?.call(playerAudio[i]);
          },
        ),
    ];
  }

  List<_Opt> _subtitleOptions(Tracks? tracks, TrackSelection selection) {
    final state = widget.state;
    final player = widget.player;
    if (!state.hasSubtitleControls(tracks)) return const [];
    final off = TrackLabel(t.common.off);

    if (state.canUseSourceSubtitles) {
      const offChoice = PlaybackSourceSubtitleChoice.off();
      var choice = state.selectedSubtitleChoice ?? offChoice;
      if (!choice.isOff) {
        if (!state.sourceSubtitleTracks.any((track) => track.id == choice.sourceStreamId)) {
          choice = offChoice;
        } else if (!state.burnsSelectedSubtitle) {
          final engine = selection.subtitle;
          if (engine == null || engine.id == SubtitleTrack.off.id) choice = offChoice;
        }
      }
      return [
        _Opt(off, choice.isOff, () => state.onSwitchSubtitle!(offChoice)),
        for (var i = 0; i < state.sourceSubtitleTracks.length; i++)
          _Opt(
            state.sourceSubtitleTracks[i].labelForIndex(i),
            !choice.isOff && state.sourceSubtitleTracks[i].id == choice.sourceStreamId,
            () => state.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(state.sourceSubtitleTracks[i].id)),
          ),
      ];
    }

    final subtitleTracks = TrackFilterHelper.extractAndFilterTracks<SubtitleTrack>(tracks, (t) => t?.subtitle ?? []);
    final selected = selection.subtitle;
    final isOff = selected == null || selected.id == SubtitleTrack.off.id;
    final attached = <int>{};
    for (final sidecar in state.sourceSubtitleSidecars) {
      final id = sidecar.sourceStreamId;
      final uri = sidecar.track.uri;
      if (id == null || uri == null) continue;
      if (subtitleTracks.any((track) => track.isExternal && track.uri == uri)) attached.add(id);
    }
    final selectedSourceId = state.selectedSubtitleChoice?.sourceStreamId;
    final unloaded = state.directPlaySourceSidecars
        .where((track) => !attached.contains(track.id) && track.id != selectedSourceId)
        .toList(growable: false);

    return [
      _Opt(off, isOff, () {
        player.selectSubtitleTrack(SubtitleTrack.off);
        state.onSubtitleTrackChanged?.call(SubtitleTrack.off);
      }),
      for (var i = 0; i < subtitleTracks.length; i++)
        _Opt(
          TrackLabelBuilder.subtitleLabel(
            title: subtitleTracks[i].title,
            language: subtitleTracks[i].language,
            codec: subtitleTracks[i].codec,
            forced: subtitleTracks[i].isForced,
            index: i,
          ),
          !isOff && subtitleTracks[i].id == selected.id,
          () {
            player.selectSubtitleTrack(subtitleTracks[i]);
            state.onSubtitleTrackChanged?.call(subtitleTracks[i]);
          },
        ),
      for (var i = 0; i < unloaded.length; i++)
        _Opt(
          unloaded[i].labelForIndex(subtitleTracks.length + i),
          false,
          () => state.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(unloaded[i].id)),
        ),
    ];
  }
}
