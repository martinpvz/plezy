import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../models/livetv_program.dart';
import '../../../media/media_source_info.dart';
import '../../../media/stepped_seek.dart';
import '../../../mpv/mpv.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../utils/formatters.dart' show formatPlaybackRate;
import '../../../widgets/app_icon.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';
import '../../../widgets/video_controls/player_chrome_controller.dart';
import '../../../widgets/video_controls/player_chrome_host.dart';
import '../../../widgets/video_controls/sheets/video_settings_sheet.dart';
import '../../../widgets/video_controls/widgets/first_frame_guard.dart';
import '../../../widgets/video_controls/widgets/play_pause_stream_builder.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_tokens.dart';
import 'tv_live_osd.dart';
import 'tv_osd_button.dart';
import 'tv_player_strip.dart';
import 'tv_player_title.dart';
import 'tv_quick_row.dart';
import 'tv_scrubber.dart';
import 'tv_track_panel.dart';

/// The Kinora TV player OSD, drawn on the 1920 x 1080 canvas: the phone player's look with everything the D-pad can
/// reach at the bottom, so up and down never leave a doubt about where they go.
///
/// From the bottom up: the quick audio / subtitle choices (when there is something to switch to), the buttons
/// (`[episodes] [next]   [-10 play +10]   [subtitles audio speed settings]`), the bar with its times, and what is
/// playing. On top only the back button and the clock. Down from the last row opens the episodes and scenes; audio and
/// subtitles open in a panel at the right.
///
/// A twin of [DesktopVideoControls] for [kinoraTvLayout]: it takes the same
/// callbacks from [PlexVideoControls], so playback, seeking, tracks and the
/// chrome timers stay Plezy's. D-pad: Left / Right seek while the bar has
/// focus (hold to accelerate; the seek commits once the burst pauses), Up /
/// Down move between the rows, Back closes the panel, then the OSD, then exits
/// (the player screen owns that chain).
///
/// The glass is a tint with a rim, never a blur. Position ticks rebuild
/// [KTvScrubber] alone.
class KTvVideoControls extends StatefulWidget {
  const KTvVideoControls({
    super.key,
    required this.player,
    required this.metadata,
    required this.onPlayPause,
    required this.chapters,
    this.cutBarAtChapters = true,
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

  /// The "chapter markers on the timeline" setting.
  final bool cutBarAtChapters;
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
  final _episodes = FocusNode(debugLabel: 'KTvOsd.episodes');
  final _rewind = FocusNode(debugLabel: 'KTvOsd.rewind');
  final _goLive = FocusNode(debugLabel: 'KTvOsd.goLive');
  final _playPause = FocusNode(debugLabel: 'KTvOsd.playPause');
  final _forward = FocusNode(debugLabel: 'KTvOsd.forward');
  final _subtitles = FocusNode(debugLabel: 'KTvOsd.subtitles');
  final _audio = FocusNode(debugLabel: 'KTvOsd.audio');
  final _speed = FocusNode(debugLabel: 'KTvOsd.speed');
  final _settings = FocusNode(debugLabel: 'KTvOsd.settings');
  final _next = FocusNode(debugLabel: 'KTvOsd.next');
  final _chDown = FocusNode(debugLabel: 'KTvOsd.channelDown');
  final _chUp = FocusNode(debugLabel: 'KTvOsd.channelUp');
  final _quickNodes = List.generate(4, (i) => FocusNode(debugLabel: 'KTvOsd.quick$i'));

  final _barFocused = ValueNotifier<bool>(false);
  final _preview = ValueNotifier<Duration?>(null);

  late final DebouncedSeekAccumulator _timelineSeek;
  late final AnimationController _panelCtl;
  late final CurvedAnimation _panelCurve;

  /// One per opening.
  GlobalKey<KTvPlayerStripState> _stripKey = GlobalKey();

  LogicalKeyboardKey? _seekDirection;
  int _seekRepeatCount = 0;
  bool _panelOpen = false;

  /// One per opening: the panel is still there while it leaves, and one that is already built does not take the focus
  /// again.
  Key _panelKey = UniqueKey();
  bool _panelOnSubtitles = false;
  LiveTvProgram? _program;
  Timer? _programTimer;
  int _programLoad = 0;
  bool _stripVisible = false;
  KTvStripTab _stripTab = KTvStripTab.episodes;
  FocusNode? _lastRowNode;
  List<KTvQuickChoice> _quick = const [];
  bool _applyingQuick = false;

  /// The pill to give focus back to once a server switch has reopened the file.
  FocusNode? _refocusAfterOpen;

  /// Where closing the panel or the strip returns to: the button that opened it.
  FocusNode? _panelReturn;
  FocusNode? _stripReturn;

  bool get _canControl => widget.trackControlsState.canControl;
  bool get _hasQueue => widget.showQueueTab && widget.onQueueItemSelected != null;
  bool get _hasStripContent => !_isLive && (widget.chapters.isNotEmpty || _hasQueue);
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
      _episodes,
      _rewind,
      _playPause,
      _forward,
      _subtitles,
      _audio,
      _speed,
      _settings,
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

  /// Down from the skip button, which sits over the bar.
  void focusUnderSkip() => (_isLive ? _playPause : _bar).requestFocus();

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
    final target = _panelOpen
        ? (_panelReturn ?? _subtitles)
        : (_stripReturn ?? _quickEntry ?? _lastRowNode ?? _playPause);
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

  void _openPanel(FocusNode from, {bool subtitles = false}) {
    if (_panelOpen) return;
    _panelReturn = from;
    _panelKey = UniqueKey();
    setState(() {
      _panelOpen = true;
      _panelOnSubtitles = subtitles;
      _stripVisible = false;
    });
    widget.onContentStripVisibilityChanged?.call(true);
    unawaited(_panelCtl.forward());
  }

  /// [from] is the button that opened it; Down from the last row otherwise.
  void _showStrip({FocusNode? from}) {
    if (!_hasStripContent || _stripVisible) return;
    _stripReturn = from;
    _stripKey = GlobalKey();
    setState(() {
      _stripVisible = true;
      _stripTab = _hasQueue ? KTvStripTab.episodes : KTvStripTab.scenes;
    });
    widget.onContentStripVisibilityChanged?.call(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _stripKey.currentState?.requestInitialFocus();
    });
  }

  void _openSettings({bool speed = false}) {
    widget.onCancelAutoHide?.call();
    OverlaySheetController.of(context)
        .show(
          builder: (_) => VideoSettingsSheet(
            player: widget.player,
            trackControlsState: widget.trackControlsState,
            startOnSpeed: speed,
          ),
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

  /// From the title down to the quick row. Rebuilds on track changes only, never on position ticks.
  Widget _bottomBlock() {
    final state = widget.trackControlsState;
    return StreamBuilder<Tracks>(
      stream: widget.player.streams.tracks,
      initialData: widget.player.state.tracks,
      builder: (context, tracks) => StreamBuilder<TrackSelection>(
        stream: widget.player.streams.track,
        initialData: widget.player.state.track,
        builder: (context, snapshot) {
          final selection = snapshot.data ?? widget.player.state.track;
          final choices = _isLive || state.isLive
              ? const <KTvQuickChoice>[]
              : ktvQuickChoices(
                  context,
                  player: widget.player,
                  state: state,
                  tracks: tracks.data ?? widget.player.state.tracks,
                  selection: selection,
                  fileKey: '${widget.metadata.serverId}/${widget.metadata.id}/${state.selectedMediaIndex}',
                  remember: widget.hasFirstFrame?.value ?? true,
                );
          _setQuick(choices.isEmpty ? choices : KTvQuickRow.fit(context, choices));
          return Stack(
            children: [
              Positioned(
                left: KTv.padH,
                right: KTv.padH,
                bottom: _blockBottom,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListenableBuilder(
                      listenable: Listenable.merge([_preview, _barFocused]),
                      // The picture of a seek goes where the title is.
                      builder: (context, title) => AnimatedOpacity(
                        opacity: _preview.value == null || !_barFocused.value ? 1 : 0,
                        duration: KMotion.d(context, const Duration(milliseconds: 160)),
                        child: title,
                      ),
                      child: _title(),
                    ),
                    const SizedBox(height: _titleGap),
                    if (_isLive) _liveProgress() else _scrubber(),
                    const SizedBox(height: _barGap),
                    SizedBox(height: _buttonsHeight, child: _controlsRow(selection)),
                    if (_quick.isNotEmpty) ...[
                      const SizedBox(height: _quickGap),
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

  static const double _titleGap = 20;
  static const double _barGap = 24;
  static const double _buttonsHeight = 112;
  static const double _quickGap = 26;

  double get _blockBottom => _quick.isEmpty ? 68 : 52;

  Widget _title() {
    if (widget.live case final live?) return _liveTitle(live);
    final state = widget.trackControlsState;
    return KTvPlayerTitle(
      item: widget.metadata,
      versionIndex: state.selectedMediaIndex,
      convertedTo: state.isTranscoding ? state.selectedQualityPreset : null,
    );
  }

  /// What shows while the next episode or channel opens: the title where it will stay.
  Widget _openingTitle() {
    final quick = _quick.isEmpty ? 0 : _quickGap + KTvButtonSize.regular.height;
    return Stack(
      children: [
        Positioned(
          left: KTv.padH,
          right: KTv.padH,
          bottom: _blockBottom + quick + _buttonsHeight + _barGap + KTvScrubber.height + _titleGap,
          child: _title(),
        ),
      ],
    );
  }

  Widget _liveProgress() => KTvLiveProgress(
    program: _program,
    player: widget.live!.canTimeShift ? widget.player : null,
    epochForPosition: widget.live!.epochForPosition,
    isAtLiveEdge: widget.live!.isAtLiveEdge,
  );

  Widget _scrubber() => Focus(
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
      cut: widget.cutBarAtChapters,
      thumbnailDataBuilder: widget.thumbnailDataBuilder,
    ),
  );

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

  /// The buttons from left to right.
  List<FocusNode> get _rowOrder {
    final live = widget.live;
    return [
      if (live != null) ...[
        if (live.onChannelDown != null) _chDown,
        if (live.onChannelUp != null) _chUp,
        if (_showGoLive) _goLive,
      ] else ...[
        if (_hasStripContent) _episodes,
        if (_nextEnabled) _next,
      ],
      if (_canSeek) ...[_rewind, _playPause, _forward] else _playPause,
      _subtitles,
      _audio,
      if (_canChangeSpeed) _speed,
      _settings,
    ];
  }

  bool get _canSeek => _canControl && (!_isLive || _timeShift);
  bool get _canChangeSpeed => _canControl && !_isLive;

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
    return KTvCanvas(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_stripVisible) const _StripShade(),
          _topRow(),
          Positioned.fill(
            child: FirstFrameGuard(
              hasFirstFrame: widget.hasFirstFrame,
              placeholder: _openingTitle(),
              builder: (context) => Stack(
                fit: StackFit.expand,
                children: [
                  // Kept while the strip is up, so closing it finds every button where it was.
                  ExcludeFocus(
                    excluding: _stripVisible,
                    child: IgnorePointer(
                      ignoring: _stripVisible,
                      child: AnimatedOpacity(
                        opacity: _stripVisible ? 0 : 1,
                        duration: KMotion.d(context, const Duration(milliseconds: 180)),
                        child: _bottomBlock(),
                      ),
                    ),
                  ),
                  if (_stripVisible) _strip(),
                  if (_panelCtl.value > 0 || _panelOpen) _panel(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _strip() => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.d(context, const Duration(milliseconds: 260)),
      curve: KMotion.easeOut,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 48 * (1 - value)), child: child),
      ),
      child: KTvPlayerStrip(
        key: _stripKey,
        player: widget.player,
        chapters: widget.chapters,
        showEpisodes: _hasQueue,
        onEpisodeSelected: (item) => widget.onQueueItemSelected?.call(item),
        onClose: dismissContentStrip,
        initialTab: _stripTab,
        serverId: widget.serverId,
        canControl: _canControl,
        onSeekRequested: widget.onSeekRequested,
        onSeekCompleted: widget.onSeekCompleted,
        onActivity: widget.onFocusActivity,
      ),
    ),
  );

  Widget _topRow() => Positioned(
    top: KTv.padV,
    left: KTv.padH,
    right: KTv.padH,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        KTvOsdButton(
          node: _back,
          size: 72,
          label: t.common.back,
          onSelect: widget.onBack,
          onKey: (_, event) => _onBackKey(event),
          child: const AppIcon(Symbols.arrow_back_ios_new_rounded, size: 32),
        ),
        KTvOsdClock(player: _isLive ? null : widget.player),
      ],
    ),
  );

  Widget _liveTitle(KTvLiveInfo live) {
    final program = _program;
    final range = program == null ? '' : liveProgramTimeRange(context, program);
    final subtitle = program == null ? '' : [program.title, if (range.isNotEmpty) range].join(' · ');
    return Row(
      children: [
        if (live.logo != null) ...[SizedBox(width: 120, height: 72, child: live.logo), const SizedBox(width: 24)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [live.channelName, ?live.channelNumber].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  height: 1.2,
                  color: KColors.text,
                ),
              ),
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: Color(0xD9FFFFFF),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _controlsRow(TrackSelection selection) {
    final seek = widget.seekTimeSmall;
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: _isLive ? _channelButtons() : _pills()),
        ),
        if (_canSeek) ...[
          KTvOsdButton(
            node: _rewind,
            label: t.videoControls.seekBackwardButton(seconds: seek),
            onSelect: widget.onSeekBackward,
            onKey: _onRowKey,
            child: AppIcon(widget.getReplayIcon(seek), size: 42),
          ),
          const SizedBox(width: 32),
        ],
        PlayPauseStreamBuilder(
          player: widget.player,
          builder: (context, playing) => KTvOsdButton(
            node: _playPause,
            size: _buttonsHeight,
            label: playing ? t.videoControls.pauseButton : t.videoControls.playButton,
            onSelect: _canControl ? widget.onPlayPause : null,
            onKey: _onRowKey,
            child: KTvPlayPauseGlyph(playing: playing),
          ),
        ),
        if (_canSeek) ...[
          const SizedBox(width: 32),
          KTvOsdButton(
            node: _forward,
            label: t.videoControls.seekForwardButton(seconds: seek),
            onSelect: widget.onSeekForward,
            onKey: _onRowKey,
            child: AppIcon(widget.getForwardIcon(seek), size: 42),
          ),
        ],
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: _capsule(selection)),
        ),
      ],
    );
  }

  Widget _pills() {
    final isEpisode = widget.metadata.kind == MediaKind.episode;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_hasStripContent)
          Flexible(
            child: KTvButton(
              label: !_hasQueue
                  ? t.kinoraPlayer.scenes
                  : isEpisode
                  ? t.kinoraPlayer.episodes
                  : t.videoControls.queue,
              icon: _hasQueue ? Symbols.video_library_rounded : Symbols.view_carousel_rounded,
              iconFill: 0,
              glass: true,
              focusNode: _episodes,
              onSelect: () => _showStrip(from: _episodes),
              onKeyEvent: _onRowKey,
            ),
          ),
        if (_hasStripContent && _nextEnabled) const SizedBox(width: KTv.buttonGap),
        if (_nextEnabled)
          Flexible(
            child: KTvButton(
              label: t.kinoraPlayer.next,
              icon: Symbols.skip_next_rounded,
              glass: true,
              semanticLabel: t.videoControls.nextButton,
              focusNode: _next,
              onSelect: () => widget.onNext?.call(),
              onKeyEvent: _onRowKey,
            ),
          ),
      ],
    );
  }

  Widget _channelButtons() {
    final live = widget.live!;
    final buttons = [
      if (live.onChannelDown != null)
        KTvOsdButton.inCapsule(
          node: _chDown,
          label: t.kinoraPlayer.channelDown,
          onSelect: live.onChannelDown,
          onKey: _onRowKey,
          child: const AppIcon(Symbols.keyboard_arrow_down_rounded, size: 44),
        ),
      if (live.onChannelUp != null)
        KTvOsdButton.inCapsule(
          node: _chUp,
          label: t.kinoraPlayer.channelUp,
          onSelect: live.onChannelUp,
          onKey: _onRowKey,
          child: const AppIcon(Symbols.keyboard_arrow_up_rounded, size: 44),
        ),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (buttons.isNotEmpty) KTvOsdCapsule(children: buttons),
        if (_showGoLive) ...[
          if (buttons.isNotEmpty) const SizedBox(width: KTv.buttonGap),
          KTvGoLiveCapsule(node: _goLive, onSelect: _jumpToLive, onKey: _onRowKey),
        ] else if (buttons.isNotEmpty) ...[
          const SizedBox(width: 22),
          Flexible(
            child: Text(
              t.kinoraPlayer.channelHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w600,
                color: Color(0xB3FFFFFF),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _capsule(TrackSelection selection) {
    final subtitle = selection.subtitle;
    final subtitlesOn = subtitle != null && subtitle.id != SubtitleTrack.off.id;
    return KTvOsdCapsule(
      children: [
        KTvOsdButton.inCapsule(
          node: _subtitles,
          label: t.videoControls.subtitlesLabel,
          onSelect: () => _openPanel(_subtitles, subtitles: true),
          onKey: _onRowKey,
          child: AppIcon(
            subtitlesOn || widget.trackControlsState.burnsSelectedSubtitle
                ? Symbols.subtitles_rounded
                : Symbols.subtitles_off_rounded,
            size: 38,
          ),
        ),
        KTvOsdButton.inCapsule(
          node: _audio,
          label: t.videoControls.audioLabel,
          onSelect: () => _openPanel(_audio),
          onKey: _onRowKey,
          child: const AppIcon(Symbols.graphic_eq_rounded, size: 38),
        ),
        if (_canChangeSpeed)
          StreamBuilder<double>(
            stream: widget.player.streams.rate,
            initialData: widget.player.state.rate,
            builder: (context, rate) {
              final speed = formatPlaybackRate(rate.requireData);
              return KTvOsdButton.inCapsule(
                node: _speed,
                label: '${t.videoSettings.playbackSpeed}: $speed',
                onSelect: () => _openSettings(speed: true),
                onKey: _onRowKey,
                child: Text(speed.replaceFirst('x', '×'), maxLines: 1, softWrap: false),
              );
            },
          ),
        KTvOsdButton.inCapsule(
          node: _settings,
          label: t.videoControls.settingsButton,
          onSelect: _openSettings,
          onKey: _onRowKey,
          child: const AppIcon(Symbols.tune_rounded, size: 38),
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
                  key: _panelKey,
                  child: KTvTrackPanel(
                    player: widget.player,
                    state: widget.trackControlsState,
                    startOnSubtitles: _panelOnSubtitles,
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

/// Darkens the picture behind the episodes and scenes, more than the controls need.
class _StripShade extends StatelessWidget {
  const _StripShade();

  @override
  Widget build(BuildContext context) => const Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: KTvPlayerStrip.height + 260,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xB3000000), Color(0xE6000000)],
          stops: [0, 0.45, 1],
        ),
      ),
    ),
  );
}
