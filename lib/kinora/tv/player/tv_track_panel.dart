import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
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
import '../../motion.dart';
import '../../tokens.dart';

/// Panel width on the 1920 canvas (Reproductor mockup).
const double kTvTrackPanelWidth = 680;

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
  final List<FocusNode> _nodes = [];
  int _count = 0;
  bool _focusedInitial = false;

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeAt(int i) {
    while (_nodes.length <= i) {
      _nodes.add(FocusNode(debugLabel: 'KTvTrackRow${_nodes.length}'));
    }
    return _nodes[i];
  }

  void _move(int from, int delta) {
    final to = (from + delta).clamp(0, _count - 1);
    if (to < _nodes.length) _nodes[to].requestFocus();
  }

  KeyEventResult _onKey(int index, KeyEvent event) {
    final key = event.logicalKey;
    if (!event.isActionable && !(event is KeyUpEvent && key.isSelectKey)) {
      return event is KeyUpEvent && key.isDpadDirection ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (event.isActionable) widget.onActivity?.call();
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(index, -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(index, 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    return KeyEventResult.ignored;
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
            final total = audio.length + subs.length;
            _count = total + (state.canSearchSubtitles ? 1 : 0);
            if (!_focusedInitial && _count > 0) {
              _focusedInitial = true;
              final all = [...audio, ...subs];
              final selected = all.indexWhere((o) => o.selected);
              final target = _nodeAt(selected < 0 ? 0 : selected);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && target.context != null) target.requestFocus();
              });
            }
            var i = 0;
            Widget group(String title, List<_Opt> options) {
              final rows = <Widget>[];
              for (final opt in options) {
                final index = i++;
                rows.add(
                  _PanelRow(
                    key: ValueKey('ktv-track-$index'),
                    node: _nodeAt(index),
                    opt: opt,
                    first: rows.isEmpty,
                    onKey: (event) => _onKey(index, event),
                  ),
                );
              }
              return _Group(title: title, rows: rows);
            }

            final audioGroup = audio.isEmpty ? null : group(t.videoControls.audioLabel, audio);
            final subGroup = subs.isEmpty ? null : group(t.videoControls.subtitlesLabel, subs);
            Widget? search;
            if (state.canSearchSubtitles) {
              final index = i++;
              search = _Group(
                title: null,
                rows: [
                  _PanelRow(
                    key: ValueKey('ktv-track-$index'),
                    node: _nodeAt(index),
                    opt: _Opt(
                      TrackLabel(t.videoControls.searchSubtitles),
                      false,
                      _openSearch,
                      icon: Symbols.search_rounded,
                    ),
                    first: true,
                    onKey: (event) => _onKey(index, event),
                  ),
                ],
              );
            }
            return ColoredBox(
              color: const Color(0xFF1C1C1E),
              child: SizedBox(
                width: kTvTrackPanelWidth,
                height: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(48, 56, 48, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.videoControls.tracksButton,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                          color: KColors.text,
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 56),
                          children: [?audioGroup, ?subGroup, ?search],
                        ),
                      ),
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

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows});

  final String? title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(12, title == null ? 28 : 30, 0, 12),
          child: title == null
              ? const SizedBox.shrink()
              : Text(
                  title!,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: Color(0x8CFFFFFF),
                  ),
                ),
        ),
        ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          child: ColoredBox(
            color: const Color(0x12FFFFFF),
            child: Column(children: rows),
          ),
        ),
      ],
    );
  }
}

/// One 76 px row: label, optional secondary text, a check when active; white
/// fill when active, a white inset ring when the D-pad is on it.
class _PanelRow extends StatefulWidget {
  const _PanelRow({super.key, required this.node, required this.opt, required this.first, required this.onKey});

  final FocusNode node;
  final _Opt opt;
  final bool first;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_PanelRow> createState() => _PanelRowState();
}

class _PanelRowState extends State<_PanelRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final opt = widget.opt;
    final fg = opt.selected ? Colors.black : KColors.text;
    return Focus(
      focusNode: widget.node,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: KMotion.d(context, const Duration(milliseconds: 150)),
          );
        }
      },
      onKeyEvent: (node, event) {
        final result = widget.onKey(event);
        if (result != KeyEventResult.ignored) return result;
        return handleOneShotSelect(event, opt.onSelect);
      },
      child: Semantics(
        button: true,
        selected: opt.selected,
        label: opt.label.joined,
        excludeSemantics: true,
        onTap: opt.onSelect,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: opt.onSelect,
          child: Container(
            height: 76,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            foregroundDecoration: _focused
                ? BoxDecoration(
                    border: Border.all(color: Colors.white, width: 4),
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                  )
                : null,
            decoration: BoxDecoration(
              color: opt.selected ? Colors.white : Colors.transparent,
              border: widget.first ? null : const Border(top: BorderSide(color: Color(0x1FFFFFFF))),
            ),
            child: Row(
              children: [
                if (opt.icon != null) ...[AppIcon(opt.icon, size: 28, color: fg), const SizedBox(width: 16)],
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: opt.label.primary,
                      style: TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w600, color: fg),
                      children: [
                        if (opt.label.secondary != null)
                          TextSpan(
                            text: '   ${opt.label.secondary}',
                            style: TextStyle(
                              fontSize: 19,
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
            ),
          ),
        ),
      ),
    );
  }
}
