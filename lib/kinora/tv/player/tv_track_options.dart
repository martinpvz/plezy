import 'dart:async';

import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../services/playback_subtitle_resolver.dart';
import '../../../services/track_selection_service.dart';
import '../../../utils/subtitle_forced_semantics.dart';
import '../../../utils/track_label_builder.dart';
import '../../../widgets/video_controls/helpers/track_filter_helper.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';

/// One audio or subtitle choice of the TV player: what it is and the callback
/// that applies it. The track panel and the quick row are both built on these.
class KTvTrackOption {
  const KTvTrackOption(
    this.label,
    this.selected,
    this.onSelect, {
    this.languageCodes = const [],
    this.titles = const [],
    this.isDefault = false,
    this.forced = false,
    this.channels,
    this.isOff = false,
    this.local = false,
  });

  final TrackLabel label;
  final bool selected;

  /// Completes when the pick is in place; only a server switch takes any time.
  final FutureOr<void> Function() onSelect;

  /// Candidates for the track's language, most reliable first.
  final List<String?> languageCodes;
  final List<String?> titles;
  final bool isDefault;
  final bool forced;
  final int? channels;

  /// The subtitle group's "Off" row.
  final bool isOff;

  /// Applied on the running player, without asking the server.
  final bool local;
}

/// Every audio track that can be picked, from the source catalog when only the
/// server can switch them, else from the player.
List<KTvTrackOption> ktvAudioOptions(
  Player player,
  TrackControlsState state,
  Tracks? tracks,
  TrackSelection selection,
) {
  final playerAudio = TrackFilterHelper.extractAndFilterTracks<AudioTrack>(tracks, (t) => t?.audio ?? []);
  final hasExternalSourceAudio = state.sourceAudioTracks.any((track) => track.isExternal);
  final useSource =
      (state.isTranscoding || hasExternalSourceAudio) &&
      state.sourceAudioTracks.length > 1 &&
      state.onSwitchAudioStreamId != null;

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
        KTvTrackOption(
          track.label,
          track.id == selectedId,
          () => state.onSwitchAudioStreamId!(track.id),
          languageCodes: [track.languageCode, track.language],
          titles: [track.title, track.displayTitle],
          isDefault: track.isDefault,
          channels: track.channels,
        ),
    ];
  }

  // A transcode's only rendition often loses its tags; the source row has them.
  final sole = playerAudio.length == 1 && state.sourceAudioTracks.length == 1 ? state.sourceAudioTracks.first : null;
  final selectedId = selection.audio?.id ?? '';
  return [
    for (var i = 0; i < playerAudio.length; i++)
      KTvTrackOption(
        state.isTranscoding && sole != null
            ? sole.label
            : TrackLabelBuilder.audioLabel(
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
        languageCodes: [playerAudio[i].language, sole?.languageCode, sole?.language],
        titles: [playerAudio[i].title, sole?.title, sole?.displayTitle],
        isDefault: playerAudio[i].isDefault,
        channels: playerAudio[i].channelsCount,
        local: true,
      ),
  ];
}

/// "Off" and every subtitle that can be picked; empty without subtitle controls.
List<KTvTrackOption> ktvSubtitleOptions(
  Player player,
  TrackControlsState state,
  Tracks? tracks,
  TrackSelection selection,
) {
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
      KTvTrackOption(off, choice.isOff, () => state.onSwitchSubtitle!(offChoice), isOff: true),
      for (var i = 0; i < state.sourceSubtitleTracks.length; i++)
        KTvTrackOption(
          state.sourceSubtitleTracks[i].labelForIndex(i),
          !choice.isOff && state.sourceSubtitleTracks[i].id == choice.sourceStreamId,
          () => state.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(state.sourceSubtitleTracks[i].id)),
          languageCodes: [state.sourceSubtitleTracks[i].languageCode, state.sourceSubtitleTracks[i].language],
          titles: [state.sourceSubtitleTracks[i].title, state.sourceSubtitleTracks[i].displayTitle],
          forced: state.sourceSubtitleTracks[i].effectiveForced,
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
    KTvTrackOption(
      off,
      isOff,
      () {
        player.selectSubtitleTrack(SubtitleTrack.off);
        state.onSubtitleTrackChanged?.call(SubtitleTrack.off);
      },
      isOff: true,
      local: true,
    ),
    for (var i = 0; i < subtitleTracks.length; i++)
      KTvTrackOption(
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
        languageCodes: [subtitleTracks[i].language],
        titles: [subtitleTracks[i].title],
        isDefault: subtitleTracks[i].isDefault,
        forced: subtitleTracks[i].effectiveForced,
        local: true,
      ),
    for (var i = 0; i < unloaded.length; i++)
      KTvTrackOption(
        unloaded[i].labelForIndex(subtitleTracks.length + i),
        false,
        () => state.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(unloaded[i].id)),
        languageCodes: [unloaded[i].languageCode, unloaded[i].language],
        titles: [unloaded[i].title, unloaded[i].displayTitle],
        forced: unloaded[i].effectiveForced,
      ),
  ];
}
