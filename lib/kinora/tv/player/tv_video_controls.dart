import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../models/livetv_program.dart';
import '../../../media/media_source_info.dart';
import '../../../media/stepped_seek.dart';
import '../../../mpv/mpv.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';
import '../../../widgets/video_controls/player_chrome_controller.dart';
import '../../../widgets/video_controls/player_chrome_host.dart';
import '../../../widgets/video_controls/sheets/video_settings_sheet.dart';
import '../../../widgets/video_controls/widgets/content_strip.dart';
import '../../../widgets/video_controls/widgets/content_strip_panel.dart';
import '../../../widgets/video_controls/widgets/first_frame_guard.dart';
import '../../../widgets/video_controls/widgets/play_pause_stream_builder.dart';
import '../../player/quality_label.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_live_osd.dart';
import 'tv_quick_row.dart';
import 'tv_scrubber.dart';
import 'tv_track_panel.dart';

/// The Kinora TV player OSD (Reproductor mockup), drawn on the 1920 x 1080
/// canvas: back + title + clock on top, a scrubber with a thumbnail/chapter
/// bubble while seeking, elapsed / remaining, then `[quality] [-10 play +10]
/// [audio & subtitles] [next]`, an optional row of quick audio / subtitle
/// choices under them, and a right side panel for tracks.
///
/// A twin of [DesktopVideoControls] for [kinoraTvLayout]: it takes the same
/// callbacks from [PlexVideoControls], so playback, seeking, tracks and the
/// chrome timers stay Plezy's. D-pad: Left / Right seek while the bar has
/// focus (hold to accelerate; the seek commits once the burst pauses), Up /
/// Down move between the rows, Back closes the panel, then the OSD, then exits
/// (the player screen owns that chain).
///
/// Flat translucent fills only: no blur over the video. Position ticks rebuild
/// [KTvScrubber] alone.
class KTvVideoControls extends StatefulWidget {
  const KTvVideoControls({
    super.key,
    required this.player,
    required this.metadata,
    required this.onPlayPause,
    required this.chapters,
    required this.seekTimeSmall,
    required this.onSeekEnd,
    required this.getReplayIcon,
    required this.getForwardIcon,
    this.onNext,
    this.onSeekBackward,
    this.onSeekForward,
    this.onFocusActivity,
    this.onHideControls,
    this.trackControlsState = const TrackControlsState(),
    this.onBack,
    this.hasFirstFrame,
    this.thumbnailDataBuilder,
    this.serverId,
    this.showQueueTab = false,
    this.onQueueItemSelected,
    this.onCancelAutoHide,
    this.onStartAutoHide,
    this.onContentStripVisibilityChanged,
    this.chromeController,
    this.onSeekRequested,
    this.onSeekCompleted,
    this.skipMarkerFocusNode,
    this.live,
  });

  final Player player;
  final MediaItem metadata;
  final VoidCallback onPlayPause;
  final VoidCallback? onNext;
  final List<MediaChapter> chapters;
  final int seekTimeSmall;
  final ValueChanged<Duration> onSeekEnd;
  final VoidCallback? onSeekBackward;
  final VoidCallback? onSeekForward;
  final IconData Function(int) getReplayIcon;
  final IconData Function(int) getForwardIcon;
  final VoidCallback? onFocusActivity;
  final VoidCallback? onHideControls;
  final TrackControlsState trackControlsState;
  final VoidCallback? onBack;
  final ValueNotifier<bool>? hasFirstFrame;
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;
  final String? serverId;
  final bool showQueueTab;
  final void Function(MediaItem)? onQueueItemSelected;
  final VoidCallback? onCancelAutoHide;
  final VoidCallback? onStartAutoHide;
  final ValueChanged<bool>? onContentStripVisibilityChanged;
  final PlayerChromeController? chromeController;
  final Future<void> Function(Duration position)? onSeekRequested;
  final Function(Duration position)? onSeekCompleted;

  /// The "Saltar intro" capsule's focus node while it is showing, so Up from
  /// the bar can reach it.
  final FocusNode? skipMarkerFocusNode;

  /// Live TV: the channel, the programme and the zap callbacks; null for VOD.
  final KTvLiveInfo? live;

  @override
  State<KTvVideoControls> createState() => KTvVideoControlsState();
}

class KTvVideoControlsState extends State<KTvVideoControls>
    with SingleTickerProviderStateMixin
    implements PlayerChromeHost {
  final _back = FocusNode(debugLabel: 'KTvOsd.back');
  final _bar = FocusNode(debugLabel: 'KTvOsd.bar');
  final _quality = FocusNode(debugLabel: 'KTvOsd.quality');
  final _rewind = FocusNode(debugLabel: 'KTvOsd.rewind');
  final _goLive = FocusNode(debugLabel: 'KTvOsd.goLive');
  final _playPause = FocusNode(debugLabel: 'KTvOsd.playPause');
  final _forward = FocusNode(debugLabel: 'KTvOsd.forward');
  final _tracks = FocusNode(debugLabel: 'KTvOsd.tracks');
  final _next = FocusNode(debugLabel: 'KTvOsd.next');
  final _chDown = FocusNode(debugLabel: 'KTvOsd.channelDown');
  final _chUp = FocusNode(debugLabel: 'KTvOsd.channelUp');
  final _quickNodes = List.generate(4, (i) => FocusNode(debugLabel: 'KTvOsd.quick$i'));

  final _barFocused = ValueNotifier<bool>(false);
  final _preview = ValueNotifier<Duration?>(null);

  late final DebouncedSeekAccumulator _timelineSeek;
  late final AnimationController _panelCtl;
  late final CurvedAnimation _panelCurve;
  final _stripKey = GlobalKey<ContentStripState>();

  LogicalKeyboardKey? _seekDirection;
  int _seekRepeatCount = 0;
  bool _panelOpen = false;
  LiveTvProgram? _program;
  Timer? _programTimer;
  int _programLoad = 0;
  bool _stripVisible = false;
  FocusNode? _lastRowNode;
  List<KTvQuickChoice> _quick = const [];
  bool _applyingQuick = false;

  /// The pill to give focus back to once a server switch has reopened the file.
  FocusNode? _refocusAfterOpen;

  /// Where closing the panel returns to: the button that opened it.
  FocusNode? _panelReturn;

  bool get _canControl => widget.trackControlsState.canControl;
  bool get _hasStripContent =>
      widget.chapters.isNotEmpty || (widget.showQueueTab && widget.onQueueItemSelected != null);
  bool get _isLive => widget.live != null;
  bool get _timeShift => widget.live?.canTimeShift ?? false;
  bool get _showGoLive => _timeShift && !widget.live!.isAtLiveEdge && widget.live!.onJumpToLive != null;
  bool get _nextEnabled => widget.onNext != null && _canControl;

  @override
  void initState() {
    super.initState();
    _panelCtl = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
    _panelCurve = CurvedAnimation(parent: _panelCtl, curve: const Cubic(.2, .8, .2, 1));
    _timelineSeek = DebouncedSeekAccumulator(
      currentPosition: () => widget.player.state.position,
      duration: () => widget.player.state.duration,
      seek: widget.onSeekEnd,
      playheadJumps: widget.player.streams.playheadJump,
      onChanged: () => _preview.value = _timelineSeek.pendingPosition,
    );
    _panelCtl.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && mounted && !_panelOpen) setState(() {});
    });
    _bar.addListener(_onBarFocus);
    widget.hasFirstFrame?.addListener(_onFirstFrame);
    widget.chromeController?.addListener(_onChromeChanged);
    if (_isLive) _startProgramUpdates();
  }

  // Live programme ----------------------------------------------------------

  void _startProgramUpdates() {
    unawaited(_loadProgram());
    _programTimer?.cancel();
    // The programme changes on the hour; re-ask when it has ended (or while
    // nothing is known yet).
    _programTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final ends = _program?.endsAt;
      if (ends == null || DateTime.now().millisecondsSinceEpoch ~/ 1000 >= ends) unawaited(_loadProgram());
    });
  }

  Future<void> _loadProgram() async {
    final load = widget.live?.loadProgram;
    if (load == null) return;
    final token = ++_programLoad;
    LiveTvProgram? program;
    try {
      program = await load();
    } catch (_) {
      program = null;
    }
    if (!mounted || token != _programLoad) return;
    setState(() => _program = program);
  }

  @override
  void didUpdateWidget(KTvVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chromeController != widget.chromeController) {
      oldWidget.chromeController?.removeListener(_onChromeChanged);
      widget.chromeController?.addListener(_onChromeChanged);
    }
    if (oldWidget.hasFirstFrame != widget.hasFirstFrame) {
      oldWidget.hasFirstFrame?.removeListener(_onFirstFrame);
      widget.hasFirstFrame?.addListener(_onFirstFrame);
    }
    if (_isLive &&
        (oldWidget.live?.channelName != widget.live?.channelName || oldWidget.metadata.id != widget.metadata.id)) {
      // A channel zap: forget the old programme until the new one is known.
      setState(() => _program = null);
      _startProgramUpdates();
    }
    // The go-live capsule leaves with the live edge; do not strand focus on it.
    if (!_showGoLive && _goLive.hasFocus) _playPause.requestFocus();
    if (!identical(oldWidget.player, widget.player)) {
      _timelineSeek.attachPlayheadJumps(widget.player.streams.playheadJump);
    }
  }

  @override
  void dispose() {
    _programTimer?.cancel();
    widget.chromeController?.removeListener(_onChromeChanged);
    _bar.removeListener(_onBarFocus);
    widget.hasFirstFrame?.removeListener(_onFirstFrame);
    _timelineSeek.dispose();
    _panelCurve.dispose();
    _panelCtl.dispose();
    _barFocused.dispose();
    _preview.dispose();
    for (final node in [
      _back,
      _bar,
      _quality,
      _rewind,
      _playPause,
      _forward,
      _tracks,
      _next,
      _chDown,
      _chUp,
      _goLive,
      ..._quickNodes,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  // PlayerChromeHost ---------------------------------------------------------

  @override
  void abandonPendingSeek() => _timelineSeek.cancel();

  @override
  void requestPlayPauseFocus() => _playPause.requestFocus();

  @override
  void hideContentStrip() {
    if (!_panelOpen && !_stripVisible) return;
    setState(() {
      _panelOpen = false;
      _stripVisible = false;
    });
    unawaited(_panelCtl.reverse());
    widget.onContentStripVisibilityChanged?.call(false);
  }

  @override
  void dismissContentStrip() {
    if (!_panelOpen && !_stripVisible) return;
    final target = _panelOpen ? (_panelReturn ?? _tracks) : (_quickEntry ?? _lastRowNode ?? _playPause);
    hideContentStrip();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (target.context != null ? target : _playPause).requestFocus();
      widget.onFocusActivity?.call();
    });
  }

  void _onChromeChanged() {
    if (widget.chromeController?.contentStripVisible == false) hideContentStrip();
  }

  void _onBarFocus() {
    _barFocused.value = _bar.hasFocus;
    if (!_bar.hasFocus) {
      _timelineSeek.flush();
      _resetSeekState();
    }
  }

  void _jumpToLive() {
    widget.live?.onJumpToLive?.call();
    // The capsule disappears once live; keep focus on the transport.
    _playPause.requestFocus();
  }

  // Panels -------------------------------------------------------------------

  void _openPanel([FocusNode? from]) {
    if (_panelOpen) return;
    _panelReturn = from;
    setState(() {
      _panelOpen = true;
      _stripVisible = false;
    });
    widget.onContentStripVisibilityChanged?.call(true);
    unawaited(_panelCtl.forward());
  }

  void _showStrip() {
    if (!_hasStripContent) return;
    if (_stripVisible) {
      _stripKey.currentState?.requestInitialFocus();
      return;
    }
    setState(() => _stripVisible = true);
    widget.onContentStripVisibilityChanged?.call(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _stripKey.currentState?.requestInitialFocus();
    });
  }

  void _openSettings() {
    widget.onCancelAutoHide?.call();
    OverlaySheetController.of(context)
        .show(
          builder: (_) => VideoSettingsSheet(player: widget.player, trackControlsState: widget.trackControlsState),
        )
        .whenComplete(() => widget.onStartAutoHide?.call());
  }

  // Quick choices ------------------------------------------------------------

  /// The pill Down (or Up from the strip) lands on: the one in use, else the first.
  FocusNode? get _quickEntry {
    if (_quick.isEmpty) return null;
    final i = _quick.indexWhere((c) => c.selected);
    return _quickNodes[i < 0 ? 0 : i];
  }

  Future<void> _applyQuick(KTvQuickChoice choice) async {
    widget.onFocusActivity?.call();
    if (_applyingQuick || choice.selected) return;
    _applyingQuick = true;
    _refocusAfterOpen = _quickNodes.where((n) => n.hasFocus).firstOrNull;
    try {
      await choice.apply();
    } finally {
      _applyingQuick = false;
      if (mounted) {
        // Nothing reopened (or it already has): the pill never lost focus.
        if (widget.hasFirstFrame?.value ?? true) _refocusAfterOpen = null;
        widget.onFocusActivity?.call();
      }
    }
  }

  void _onFirstFrame() {
    final node = _refocusAfterOpen;
    if (widget.hasFirstFrame?.value != true || node == null) return;
    _refocusAfterOpen = null;
    // After the player has put focus back on Play/Pause, take it to the pill.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
  }

  KeyEventResult _onQuickKey(FocusNode self, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    widget.onFocusActivity?.call();
    final key = event.logicalKey;
    final i = _quickNodes.indexOf(self);
    if (key == LogicalKeyboardKey.arrowLeft) {
      _refocusAfterOpen = null;
      if (i > 0) _quickNodes[i - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _refocusAfterOpen = null;
      // The last one is "More…", at index _quick.length.
      if (i < _quick.length) _quickNodes[i + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _refocusAfterOpen = null;
      (_lastRowNode?.context != null ? _lastRowNode! : _playPause).requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _refocusAfterOpen = null;
      _showStrip();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Scrubber, buttons and, when there is something to switch to, the quick
  /// row. Rebuilds on track changes only, never on position ticks.
  Widget _bottomColumn(Widget progress) {
    final state = widget.trackControlsState;
    return StreamBuilder<Tracks>(
      stream: widget.player.streams.tracks,
      initialData: widget.player.state.tracks,
      builder: (context, tracks) => StreamBuilder<TrackSelection>(
        stream: widget.player.streams.track,
        initialData: widget.player.state.track,
        builder: (context, selection) {
          final choices = _isLive || state.isLive
              ? const <KTvQuickChoice>[]
              : ktvQuickChoices(
                  context,
                  player: widget.player,
                  state: state,
                  tracks: tracks.data ?? widget.player.state.tracks,
                  selection: selection.data ?? widget.player.state.track,
                  fileKey: '${widget.metadata.serverId}/${widget.metadata.id}/${state.selectedMediaIndex}',
                  remember: widget.hasFirstFrame?.value ?? true,
                );
          _setQuick(choices.isEmpty ? choices : KTvQuickRow.fit(context, choices));
          return Stack(
            children: [
              Positioned(
                left: KTv.padH,
                right: KTv.padH,
                bottom: _quick.isEmpty ? 68 : 52,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    progress,
                    const SizedBox(height: 40),
                    _controlsRow(),
                    if (_quick.isNotEmpty) ...[
                      const SizedBox(height: 34),
                      KTvQuickRow(
                        choices: _quick,
                        nodes: _quickNodes,
                        onSelect: (choice) => unawaited(_applyQuick(choice)),
                        onMore: () => _openPanel(_quickNodes[_quick.length]),
                        onKey: _onQuickKey,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// A pill that goes away must not take the focus with it.
  void _setQuick(List<KTvQuickChoice> choices) {
    _quick = choices;
    final focused = _quickNodes.indexWhere((n) => n.hasFocus);
    if (focused < 0 || (choices.isNotEmpty && focused <= choices.length)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playPause.requestFocus();
    });
  }

  // Keys ---------------------------------------------------------------------

  List<FocusNode> get _rowOrder => _isLive
      ? [
          _quality,
          if (_showGoLive) _goLive,
          if (_timeShift && _canControl) ...[_rewind, _playPause, _forward] else _playPause,
          _tracks,
          if (widget.live!.onChannelDown != null) _chDown,
          if (widget.live!.onChannelUp != null) _chUp,
        ]
      : [
          _quality,
          if (_canControl) ...[_rewind, _playPause, _forward] else _playPause,
          _tracks,
          if (_nextEnabled) _next,
        ];

  KeyEventResult _onRowKey(FocusNode self, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    widget.onFocusActivity?.call();
    _lastRowNode = self;
    final key = event.logicalKey;
    final order = _rowOrder;
    final i = order.indexOf(self);
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (i > 0) order[i - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (i >= 0 && i < order.length - 1) order[i + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      (_isLive ? _back : _bar).requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final quick = _quickEntry;
      if (quick != null) {
        quick.requestFocus();
      } else {
        _showStrip();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onBackKey(KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    widget.onFocusActivity?.call();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      (_isLive ? _playPause : _bar).requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.onHideControls?.call();
      return KeyEventResult.handled;
    }
    if (key.isDpadDirection) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  void _resetSeekState() {
    _seekDirection = null;
    _seekRepeatCount = 0;
  }

  KeyEventResult _onBarKey(KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
        _timelineSeek.flush();
        _resetSeekState();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (!event.isActionable) return KeyEventResult.ignored;
    widget.onFocusActivity?.call();

    if (key == LogicalKeyboardKey.arrowUp) {
      _timelineSeek.flush();
      _resetSeekState();
      final skip = widget.skipMarkerFocusNode;
      if (skip != null && skip.context != null) {
        skip.requestFocus();
      } else {
        _back.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _timelineSeek.flush();
      _resetSeekState();
      _playPause.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      if (!_canControl) return KeyEventResult.handled;
      if (_seekDirection != key) {
        _seekDirection = key;
        _seekRepeatCount = 0;
      }
      if (event is KeyRepeatEvent) _seekRepeatCount++;
      final duration = widget.player.state.duration;
      if (duration.inMilliseconds <= 0) return KeyEventResult.handled;
      final multiplier = event is KeyRepeatEvent ? steppedSeekMultiplier(_seekRepeatCount) : 1.0;
      final stepMs = (widget.seekTimeSmall * 1000 * multiplier).clamp(500, 120000).toInt();
      final step = Duration(milliseconds: stepMs);
      // Only the preview moves while the key is held; one real seek commits
      // when the burst pauses or the key is released (a seek per repeat floods
      // a direct stream on low-power devices).
      _timelineSeek.seekBy(key == LogicalKeyboardKey.arrowRight ? step : -step);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // Build --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        KTvCanvas(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _topRow(),
              Positioned.fill(
                child: FirstFrameGuard(
                  hasFirstFrame: widget.hasFirstFrame,
                  builder: (context) => Stack(
                    fit: StackFit.expand,
                    children: [
                      if (!_stripVisible) ...[
                        _centerPause(),
                        _bottomColumn(
                          _isLive
                              ? KTvLiveProgress(
                                  program: _program,
                                  player: widget.live!.canTimeShift ? widget.player : null,
                                  epochForPosition: widget.live!.epochForPosition,
                                  isAtLiveEdge: widget.live!.isAtLiveEdge,
                                )
                              : Focus(
                                  focusNode: _bar,
                                  onKeyEvent: (_, event) {
                                    final result = _onBarKey(event);
                                    if (result != KeyEventResult.ignored) return result;
                                    return handleOneShotSelect(event, () {
                                      widget.onFocusActivity?.call();
                                      if (_canControl) widget.onPlayPause();
                                    });
                                  },
                                  child: KTvScrubber(
                                    player: widget.player,
                                    focused: _barFocused,
                                    preview: _preview,
                                    chapters: widget.chapters,
                                    thumbnailDataBuilder: widget.thumbnailDataBuilder,
                                  ),
                                ),
                        ),
                      ],
                      if (_panelCtl.value > 0 || _panelOpen) _panel(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Plezy's own chapter / queue strip, at the device's own scale.
        if (_stripVisible)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ContentStripPanel(
              padding: const EdgeInsets.only(left: 8, right: 8, bottom: 8, top: 32),
              chevron: Symbols.keyboard_arrow_up_rounded,
              child: ContentStrip(
                key: _stripKey,
                player: widget.player,
                chapters: widget.chapters,
                serverId: widget.serverId,
                canControl: _canControl,
                showQueueTab: widget.showQueueTab,
                onQueueItemSelected: widget.onQueueItemSelected,
                onSeekRequested: widget.onSeekRequested,
                onSeekCompleted: widget.onSeekCompleted,
                useFocusNavigation: true,
                onNavigateUp: dismissContentStrip,
                onFocusActivity: widget.onFocusActivity,
              ),
            ),
          ),
      ],
    );
  }

  Widget _topRow() {
    final live = widget.live;
    if (live != null) return _liveTopRow(live);
    final item = widget.metadata;
    final episodeLine = item.parentIndex != null && item.index != null
        ? seasonEpisodeCode(item.parentIndex!, item.index!)
        : null;
    final isEpisode = item.grandparentTitle != null;
    final title = isEpisode ? item.grandparentTitle! : (item.title ?? '');
    final sub = isEpisode ? [?episodeLine, ?item.title].join(' · ') : null;
    return Positioned(
      top: 48,
      left: KTv.padH,
      right: KTv.padH,
      child: Row(
        children: [
          _backButton(),
          const SizedBox(width: 28),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: KColors.text,
                  ),
                ),
                if (sub != null && sub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 26,
                        fontWeight: FontWeight.w500,
                        color: Color(0xB3FFFFFF),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const KTvOsdClock(),
        ],
      ),
    );
  }

  Widget _backButton() => KTvOsdButton(
    node: _back,
    size: 72,
    label: t.common.back,
    onSelect: widget.onBack,
    onKey: (_, event) => _onBackKey(event),
    child: const AppIcon(Symbols.arrow_back_ios_new_rounded, size: 32),
  );

  Widget _liveTopRow(KTvLiveInfo live) {
    final program = _program;
    final range = program == null ? '' : liveProgramTimeRange(context, program);
    final subtitle = program == null ? null : [program.title, if (range.isNotEmpty) range].join(' · ');
    return Positioned(
      top: 48,
      left: KTv.padH,
      right: KTv.padH,
      child: Row(
        children: [
          _backButton(),
          const SizedBox(width: 28),
          if (live.logo != null) ...[SizedBox(width: 120, height: 72, child: live.logo), const SizedBox(width: 24)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [live.channelName, if (live.channelNumber != null) live.channelNumber!].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: KColors.text,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 26,
                        fontWeight: FontWeight.w500,
                        color: Color(0xB3FFFFFF),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const KTvOsdClock(),
        ],
      ),
    );
  }

  Widget _centerPause() {
    return Positioned.fill(
      child: IgnorePointer(
        child: PlayPauseStreamBuilder(
          player: widget.player,
          builder: (context, playing) {
            if (playing) return const SizedBox.shrink();
            return const Center(
              child: KTvOsdDisc(size: 96, color: Color(0xB3282828), child: AppIcon(Symbols.pause_rounded, size: 44)),
            );
          },
        ),
      ),
    );
  }

  Widget _controlsRow() {
    if (_isLive) return _liveControlsRow();
    final state = widget.trackControlsState;
    final qualityLabel = playerQualityLabel(
      widget.metadata,
      versionIndex: state.selectedMediaIndex,
      isTranscoding: state.isTranscoding,
      preset: state.selectedQualityPreset,
    );
    final seek = widget.seekTimeSmall;
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: _qualityButton(qualityLabel)),
        ),
        if (_canControl)
          KTvOsdButton(
            node: _rewind,
            label: t.videoControls.seekBackwardButton(seconds: seek),
            onSelect: widget.onSeekBackward,
            onKey: _onRowKey,
            child: AppIcon(widget.getReplayIcon(seek), size: 42),
          ),
        if (_canControl) const SizedBox(width: 32),
        _playPauseButton(),
        if (_canControl) const SizedBox(width: 32),
        if (_canControl)
          KTvOsdButton(
            node: _forward,
            label: t.videoControls.seekForwardButton(seconds: seek),
            onSelect: widget.onSeekForward,
            onKey: _onRowKey,
            child: AppIcon(widget.getForwardIcon(seek), size: 42),
          ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KTvOsdButton(
                  node: _tracks,
                  label: t.videoControls.tracksButton,
                  onSelect: _openPanel,
                  onKey: _onRowKey,
                  child: const AppIcon(Symbols.subtitles_rounded, size: 40),
                ),
                if (_nextEnabled) ...[
                  const SizedBox(width: KTv.buttonGap),
                  KTvOsdButton(
                    node: _next,
                    label: t.videoControls.nextButton,
                    onSelect: widget.onNext,
                    onKey: _onRowKey,
                    child: const AppIcon(Symbols.skip_next_rounded, size: 40),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _playPauseButton() => PlayPauseStreamBuilder(
    player: widget.player,
    builder: (context, playing) => KTvOsdButton(
      node: _playPause,
      size: 112,
      label: playing ? t.videoControls.pauseButton : t.videoControls.playButton,
      onSelect: _canControl ? widget.onPlayPause : null,
      onKey: _onRowKey,
      child: AppIcon(playing ? Symbols.pause_rounded : Symbols.play_arrow_rounded, size: 56),
    ),
  );

  /// The source's quality as a text button; a settings glyph when there is no label for it.
  Widget _qualityButton(String? label) => label == null
      ? KTvOsdButton(
          node: _quality,
          label: t.videoControls.settingsButton,
          onSelect: _openSettings,
          onKey: _onRowKey,
          child: const AppIcon(Symbols.tune_rounded, size: 40),
        )
      : KTvButton(
          label: label,
          semanticLabel: t.videoControls.settingsButton,
          focusNode: _quality,
          onSelect: _openSettings,
          onKeyEvent: _onRowKey,
        );

  Widget _liveControlsRow() {
    final live = widget.live!;
    final state = widget.trackControlsState;
    final qualityLabel = playerQualityLabel(
      widget.metadata,
      versionIndex: state.selectedMediaIndex,
      isTranscoding: state.isTranscoding,
      preset: state.selectedQualityPreset,
    );
    final seek = widget.seekTimeSmall;
    final shift = _timeShift && _canControl;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _qualityButton(qualityLabel),
                if (_showGoLive) ...[
                  const SizedBox(width: KTv.buttonGap),
                  KTvGoLiveCapsule(node: _goLive, onSelect: _jumpToLive, onKey: _onRowKey),
                ],
              ],
            ),
          ),
        ),
        if (shift)
          KTvOsdButton(
            node: _rewind,
            label: t.videoControls.seekBackwardButton(seconds: seek),
            onSelect: widget.onSeekBackward,
            onKey: _onRowKey,
            child: AppIcon(widget.getReplayIcon(seek), size: 42),
          ),
        if (shift) const SizedBox(width: 32),
        _playPauseButton(),
        if (shift) const SizedBox(width: 32),
        if (shift)
          KTvOsdButton(
            node: _forward,
            label: t.videoControls.seekForwardButton(seconds: seek),
            onSelect: widget.onSeekForward,
            onKey: _onRowKey,
            child: AppIcon(widget.getForwardIcon(seek), size: 42),
          ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KTvOsdButton(
                  node: _tracks,
                  label: t.videoControls.tracksButton,
                  onSelect: _openPanel,
                  onKey: _onRowKey,
                  child: const AppIcon(Symbols.subtitles_rounded, size: 40),
                ),
                if (live.onChannelDown != null || live.onChannelUp != null) ...[
                  const SizedBox(width: 28),
                  Text(
                    t.kinoraPlayer.channelHint,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: KTv.textSmall,
                      fontWeight: FontWeight.w600,
                      color: Color(0x99FFFFFF),
                    ),
                  ),
                ],
                if (live.onChannelDown != null) ...[
                  const SizedBox(width: KTv.buttonGap),
                  KTvOsdButton(
                    node: _chDown,
                    label: t.kinoraPlayer.channelDown,
                    onSelect: live.onChannelDown,
                    onKey: _onRowKey,
                    child: const AppIcon(Symbols.keyboard_arrow_down_rounded, size: 46),
                  ),
                ],
                if (live.onChannelUp != null) ...[
                  const SizedBox(width: KTv.buttonGap),
                  KTvOsdButton(
                    node: _chUp,
                    label: t.kinoraPlayer.channelUp,
                    onSelect: live.onChannelUp,
                    onKey: _onRowKey,
                    child: const AppIcon(Symbols.keyboard_arrow_up_rounded, size: 46),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel() {
    final curved = _panelCurve;
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_panelOpen,
              child: FadeTransition(
                opacity: _panelCtl,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: dismissContentStrip,
                  child: const ColoredBox(color: Color(0x80000000)),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: kTvTrackPanelWidth,
            child: SlideTransition(
              position: Tween(begin: const Offset(1.03, 0), end: Offset.zero).animate(curved),
              child: RepaintBoundary(
                child: FocusScope(
                  child: KTvTrackPanel(
                    player: widget.player,
                    state: widget.trackControlsState,
                    onClose: dismissContentStrip,
                    onActivity: widget.onFocusActivity,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A flat disc (no blur, so it is cheap over the video).
class KTvOsdDisc extends StatelessWidget {
  const KTvOsdDisc({
    super.key,
    required this.size,
    required this.child,
    this.color = KTv.glass,
    this.foreground = Colors.white,
  });

  final double size;
  final Color color;
  final Color foreground;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: IconTheme(
        data: IconThemeData(color: foreground),
        child: child,
      ),
    );
  }
}

/// A round button of the OSD: grey glass at rest, solid white with a black glyph where the D-pad is.
class KTvOsdButton extends StatefulWidget {
  const KTvOsdButton({
    super.key,
    required this.node,
    required this.label,
    required this.onSelect,
    required this.onKey,
    required this.child,
    this.size = 88,
  });

  final FocusNode node;
  final String label;
  final VoidCallback? onSelect;
  final KeyEventResult Function(FocusNode node, KeyEvent event) onKey;
  final Widget child;
  final double size;

  @override
  State<KTvOsdButton> createState() => _KTvOsdButtonState();
}

class _KTvOsdButtonState extends State<KTvOsdButton> {
  late bool _focused = widget.node.hasFocus;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      focusNode: widget.node,
      ring: false,
      shadow: false,
      scale: KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: BorderRadius.all(Radius.circular(widget.size / 2)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onKeyEvent: widget.onKey,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: KTvOsdDisc(
        size: widget.size,
        color: _focused ? KTv.focusFill : KTv.glass,
        foreground: _focused ? KTv.onFocus : Colors.white,
        child: widget.child,
      ),
    );
  }
}

/// The wall clock at the top right; ticks on the minute, nothing else rebuilds.
class KTvOsdClock extends StatefulWidget {
  const KTvOsdClock({super.key});

  @override
  State<KTvOsdClock> createState() => _KTvOsdClockState();
}

class _KTvOsdClockState extends State<KTvOsdClock> {
  late DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      final now = DateTime.now();
      if (now.minute != _now.minute && mounted) setState(() => _now = now);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      formatClockTime(_now, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
      style: const TextStyle(fontFamily: 'Inter', fontSize: 28, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF)),
    );
  }
}
