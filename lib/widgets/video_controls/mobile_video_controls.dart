import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../kinora/kinora.dart';
import '../../kinora/player/chrome_reveal.dart';
import '../../kinora/player/episodes_panel.dart';
import '../../kinora/player/info_sheet.dart';
import '../../kinora/player/player_glass.dart';
import '../../kinora/player/player_labels.dart';
import '../../kinora/player/player_metrics.dart';
import '../../kinora/player/quality_label.dart';
import '../../kinora/player/scrubber.dart';
import '../../kinora/player/transport_buttons.dart';
import '../../kinora/player/volume_capsule.dart';
import '../../media/media_item.dart';
import '../../services/fullscreen_state_manager.dart';
import '../../media/media_kind.dart';
import '../../media/media_source_info.dart';
import '../../models/livetv_capture_buffer.dart';
import '../../mpv/mpv.dart';
import '../../services/scrub_preview_source.dart';
import '../../services/video_volume_controller.dart';
import '../../services/sleep_timer_service.dart';
import '../../utils/desktop_window_padding.dart';
import '../../utils/formatters.dart';
import '../../watch_together/providers/watch_together_provider.dart';
import '../../watch_together/widgets/watch_together_overlay.dart';
import '../app_icon.dart';
import '../system_clock.dart';
import '../overlay_sheet.dart';
import 'models/track_controls_state.dart';
import 'player_chrome_controller.dart';
import 'player_chrome_host.dart';
import 'sheets/chapter_sheet.dart';
import 'sheets/queue_sheet.dart';
import 'sheets/track_sheet.dart';
import 'sheets/video_settings_sheet.dart';
import 'widgets/content_strip.dart';
import 'widgets/content_strip_panel.dart';
import 'widgets/first_frame_guard.dart';
import 'widgets/live_timeline_bar.dart';
import 'widgets/play_pause_stream_builder.dart';

/// Touch (phone/tablet) player chrome — Kinora "Reproductor" design.
///
/// * Top-left: glass close circle + glass capsule (PiP, aspect, rotation
///   lock, screen lock). Top-right: Watch Together, a quality chip and the
///   device-volume capsule.
/// * Centre: glass −N / play-pause / +N circles.
/// * Bottom: episode line + title, a glass capsule (subtitles, audio, speed,
///   playback settings), the white scrubber and the pill row (Info, Episodes,
///   Chapters, previous, next episode).
///
/// On a desktop window ([desktop]) it is the very same chrome sized for a big
/// window ([KPlayerMetrics.desktopWindow]): a fullscreen button joins the top
/// capsule, the volume capsule drives the player volume, the scrubber previews
/// on hover and "Episodes" opens a glass side panel instead of a sheet.
///
/// Groups slide/scale in with the reveal spring of [PlayerChromeFade]. When
/// chapters or a queue exist the user can still swipe up on the lower area to
/// slide the content strip in; the transport fades out while it does.
class MobileVideoControls extends StatefulWidget {
  final Player player;
  final MediaItem metadata;
  final List<MediaChapter> chapters;
  final bool chaptersLoaded;
  final bool showChapterMarkersOnTimeline;
  final int seekTimeSmall;

  /// Shared player-control state (tracks, sheets, PiP, aspect, locks…).
  final TrackControlsState trackControlsState;
  final Function(Duration) onSeek;
  final Function(Duration) onSeekEnd;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;
  final Future<void> Function(Duration position)? onSeekRequested;
  final Function(Duration)? onSeekCompleted;
  final VoidCallback onPlayPause;
  final VoidCallback? onSeekBackward;
  final VoidCallback? onSeekForward;
  final VoidCallback? onCancelAutoHide;
  final VoidCallback? onStartAutoHide;
  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  /// Whether the user can control playback (false in host-only mode for non-host).
  final bool canControl;

  /// Notifier for whether first video frame has rendered (shows loading state when false).
  final ValueNotifier<bool>? hasFirstFrame;

  /// Optional callback that returns thumbnail image bytes for a given timestamp.
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  /// Whether this is a live TV stream
  final bool isLive;

  final String? liveChannelName;

  // Live TV time-shift
  final CaptureBuffer? captureBuffer;
  final bool isAtLiveEdge;
  final int Function(Duration position)? liveEpochForPosition;
  final ValueChanged<int>? onLiveSeek;

  /// Server ID for chapter thumbnails in the content strip
  final String? serverId;

  final bool showQueueTab;

  /// Callback when a queue item is selected from the content strip
  final Function(MediaItem)? onQueueItemSelected;

  /// Shared controller for chrome visibility (used to reset strip on hide)
  final PlayerChromeController? chromeController;

  /// Called when the content strip visibility changes
  final ValueChanged<bool>? onStripVisibilityChanged;

  /// Returns true when a global touch position belongs to the parent edge-adjustment zone.
  final bool Function(Offset globalPosition)? isInEdgeAdjustmentZone;

  /// The Kinora desktop app: big-window sizes and mouse affordances.
  final bool desktop;

  /// Player volume the desktop volume capsule drives.
  final VideoVolumeController? volumeController;

  const MobileVideoControls({
    super.key,
    required this.player,
    required this.metadata,
    required this.chapters,
    required this.chaptersLoaded,
    this.showChapterMarkersOnTimeline = true,
    required this.seekTimeSmall,
    this.trackControlsState = const TrackControlsState(),
    required this.onSeek,
    required this.onSeekEnd,
    this.onScrubStart,
    this.onScrubEnd,
    required this.onPlayPause,
    this.onSeekBackward,
    this.onSeekForward,
    this.onSeekRequested,
    this.onSeekCompleted,
    this.onCancelAutoHide,
    this.onStartAutoHide,
    this.onBack,
    this.onNext,
    this.onPrevious,
    this.canControl = true,
    this.hasFirstFrame,
    this.thumbnailDataBuilder,
    this.isLive = false,
    this.liveChannelName,
    this.captureBuffer,
    this.isAtLiveEdge = true,
    this.liveEpochForPosition,
    this.onLiveSeek,
    this.serverId,
    this.showQueueTab = false,
    this.onQueueItemSelected,
    this.chromeController,
    this.onStripVisibilityChanged,
    this.isInEdgeAdjustmentZone,
    this.desktop = false,
    this.volumeController,
  });

  @override
  State<MobileVideoControls> createState() => MobileVideoControlsState();
}

class MobileVideoControlsState extends State<MobileVideoControls>
    with SingleTickerProviderStateMixin
    implements PlayerChromeHost {
  late final AnimationController _stripAnim;
  bool _stripVisible = false;
  late bool _lastControlsVisible;
  bool _stripDragEnabled = true;

  /// Drag distance (in pixels) required to fully reveal the strip.
  static const _dragExtent = 150.0;

  // The swipe-up strip is a touch gesture; the desktop has pills and a panel.
  bool get _hasStripContent =>
      !widget.desktop && (widget.chapters.isNotEmpty || (widget.showQueueTab && widget.onQueueItemSelected != null));

  KPlayerMetrics get _m => widget.desktop ? KPlayerMetrics.desktopWindow : KPlayerMetrics.phone;

  /// Desktop "Episodios" side panel open.
  bool _episodesOpen = false;

  void _openEpisodes() {
    if (_episodesOpen) return;
    setState(() => _episodesOpen = true);
    // The panel holds the chrome up like the touch content strip does.
    widget.onStripVisibilityChanged?.call(true);
  }

  void _closeEpisodes() {
    if (!_episodesOpen) return;
    setState(() => _episodesOpen = false);
    widget.onStripVisibilityChanged?.call(false);
  }

  @override
  void abandonPendingSeek() {}

  @override
  void requestPlayPauseFocus() {}

  @override
  void hideContentStrip() => dismissContentStrip();

  @override
  void dismissContentStrip() {
    if (_episodesOpen && mounted) _closeEpisodes();
  }

  /// Desktop: chrome that sits under the episodes panel fades out while it is
  /// open (and stops taking the pointer). Phones get [child] as it is.
  Widget _fadeUnderPanel(Widget child) {
    if (!widget.desktop) return child;
    return IgnorePointer(
      ignoring: _episodesOpen,
      child: AnimatedOpacity(
        opacity: _episodesOpen ? 0 : 1,
        duration: KMotion.d(context, const Duration(milliseconds: 200)),
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }

  TrackControlsState get _state => widget.trackControlsState;

  @override
  void initState() {
    super.initState();
    _stripAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
    _stripAnim.addListener(_onStripAnimChanged);
    _lastControlsVisible = widget.chromeController?.controlsVisible ?? true;
    widget.chromeController?.addListener(_onChromeVisibilityChanged);
  }

  @override
  void didUpdateWidget(MobileVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chromeController != widget.chromeController) {
      oldWidget.chromeController?.removeListener(_onChromeVisibilityChanged);
      _lastControlsVisible = widget.chromeController?.controlsVisible ?? true;
      widget.chromeController?.addListener(_onChromeVisibilityChanged);
    }
  }

  @override
  void dispose() {
    widget.chromeController?.removeListener(_onChromeVisibilityChanged);
    _stripAnim.removeListener(_onStripAnimChanged);
    _stripAnim.dispose();
    super.dispose();
  }

  void _onStripAnimChanged() {
    final visible = _stripAnim.value > 0.5;
    if (visible != _stripVisible) {
      _stripVisible = visible;
      widget.onStripVisibilityChanged?.call(visible);
    }
  }

  void _onChromeVisibilityChanged() {
    final chromeController = widget.chromeController;
    final controlsVisible = chromeController?.controlsVisible ?? true;
    final wasControlsVisible = _lastControlsVisible;
    _lastControlsVisible = controlsVisible;
    // About to hide: the layout is final, so this is the spot to remember.
    if (!controlsVisible && wasControlsVisible) _reportCenter();

    if (chromeController?.contentStripVisible == false && _stripAnim.value > 0) {
      _stripAnim.reverse();
    }

    // The desktop episodes panel is the strip's twin: when the chrome lets go
    // of the strip (it hid), the panel goes with it, or it would stay up with
    // the chrome's hold released (wheel = volume, Esc = leave the player).
    if (chromeController?.contentStripVisible == false && _episodesOpen && mounted) {
      setState(() => _episodesOpen = false);
    }

    if (!controlsVisible && wasControlsVisible && _stripVisible) {
      // Just notify parent that strip is no longer active — don't animate,
      // let the overlay fade out with the strip still showing.
      _stripVisible = false;
      widget.onStripVisibilityChanged?.call(false);
    } else if (controlsVisible && !wasControlsVisible && _stripAnim.value > 0) {
      // Reset strip when controls reappear so page 0 is shown.
      _stripAnim.value = 0;
    }
  }

  void _onVerticalDragStart(DragStartDetails details) {
    _stripDragEnabled = widget.isInEdgeAdjustmentZone?.call(details.globalPosition) != true;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (!_stripDragEnabled) return;
    // Negative primaryDelta = swipe up = reveal strip (increase value)
    _stripAnim.value -= (details.primaryDelta ?? 0) / _dragExtent;
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (!_stripDragEnabled) {
      _stripDragEnabled = true;
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    // Fast swipe up or past halfway without fast swipe down → show strip
    if (velocity < -200 || (_stripAnim.value > 0.5 && velocity < 200)) {
      _stripAnim.forward();
    } else {
      _stripAnim.reverse();
    }
  }

  // ---------------------------------------------------------------------------
  // Layout metrics

  bool _isPortrait(BuildContext context) => MediaQuery.orientationOf(context) == Orientation.portrait;

  /// Horizontal inset: clears the notch / rounded corners in landscape and
  /// matches the mockup's 52 pt on a notched phone, 24 pt elsewhere.
  double _sideInset(BuildContext context) {
    if (widget.desktop) return KPlayerMetrics.desktopSide;
    final pad = MediaQuery.paddingOf(context);
    final side = math.max(pad.left, pad.right);
    return side > 0 ? side + 6 : 24;
  }

  // Desktop: the settings, audio, subtitle and chapter sheets are one glass panel over the button that opened it.
  final _capsuleKey = GlobalKey();
  final _chaptersKey = GlobalKey();
  String? _openPanelId;
  int _panelToken = 0;

  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Opens [builder] as a sheet; on the desktop, with [anchor], as the anchored panel (its button turns white and
  /// the controls stay up while it is open).
  void _openSheet(WidgetBuilder builder, {GlobalKey? anchor, bool anchorEnd = true, String? id}) {
    _state.onCancelAutoHide?.call();
    final rect = widget.desktop && anchor != null ? _rectOf(anchor) : null;
    final chrome = widget.chromeController;
    final token = ++_panelToken;
    if (rect != null) {
      chrome?.hold(PlayerChromeHold.panel);
      setState(() => _openPanelId = id);
    } else {
      // Over a panel still closing: it will not answer for itself any more (its token is old).
      chrome?.release(PlayerChromeHold.panel, restartAutoHide: false);
      if (_openPanelId != null) setState(() => _openPanelId = null);
    }
    unawaited(
      OverlaySheetController.of(
        context,
      ).show(builder: builder, anchorRect: rect, anchorEnd: anchorEnd, scrollsUnderInset: true).whenComplete(() {
        if (token == _panelToken && rect != null) {
          chrome?.release(PlayerChromeHold.panel);
          if (mounted) setState(() => _openPanelId = null);
        }
        _state.onStartAutoHide?.call();
      }),
    );
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _scheduleCenterReport();
    final body = _buildBody(context);
    if (!widget.desktop) return body;
    // One backdrop group for all the chrome's glass, as everywhere else.
    return BackdropGroup(
      child: Stack(
        children: [
          Positioned.fill(child: body),
          if (_episodesOpen)
            Positioned(
              top: PlayerEpisodesPanel.margin,
              right: PlayerEpisodesPanel.margin,
              bottom: PlayerEpisodesPanel.margin,
              width: PlayerEpisodesPanel.width,
              child: PlayerEpisodesPanel(
                onClose: _closeEpisodes,
                onSelected: (item) {
                  _closeEpisodes();
                  widget.onQueueItemSelected?.call(item);
                },
              ),
            ),
        ],
      ),
    );
  }

  final GlobalKey _centerKey = GlobalKey();
  bool _centerReportScheduled = false;

  /// Tells the chrome controller where the centre transport sits (as a
  /// fraction of this widget) so the hidden chrome's play/pause feedback can
  /// appear on the same spot.
  void _scheduleCenterReport() {
    final controller = widget.chromeController;
    if (controller == null || _centerReportScheduled) return;
    _centerReportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerReportScheduled = false;
      _reportCenter();
    });
  }

  void _reportCenter() {
    final controller = widget.chromeController;
    if (controller == null || !mounted) return;
    final center = _centerKey.currentContext?.findRenderObject();
    final own = context.findRenderObject();
    if (center is! RenderBox || own is! RenderBox || !center.attached || !own.attached) return;
    if (!center.hasSize || !own.hasSize || own.size.isEmpty) return;
    final p = own.globalToLocal(center.localToGlobal(center.size.center(Offset.zero)));
    controller.kinoraCenterFraction = Offset(p.dx / own.size.width, p.dy / own.size.height);
  }

  Widget _buildBody(BuildContext context) {
    if (!_hasStripContent) {
      return Column(
        children: [
          _buildTopBar(context),
          Expanded(child: _buildCenter(context)),
          _buildBottom(context),
        ],
      );
    }

    // Top bar stays fixed. Everything below it is a Stack where the controls
    // fade out and the content strip slides up from the bottom on swipe.
    return Column(
      children: [
        _buildTopBar(context),
        Expanded(
          child: GestureDetector(
            onVerticalDragStart: _onVerticalDragStart,
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            behavior: HitTestBehavior.translucent,
            child: ListenableBuilder(
              listenable: _stripAnim,
              builder: (context, _) {
                final t = _stripAnim.value;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Normal controls — fade out as strip appears
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: t > 0.5,
                        child: Opacity(
                          opacity: (1 - t * 2).clamp(0.0, 1.0),
                          child: Column(
                            children: [
                              Expanded(child: _buildCenter(context)),
                              _buildBottom(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Content strip — slides up from below the bottom edge.
                    // Removed from the tree while fully hidden.
                    if (t > 0)
                      Align(
                        alignment: .bottomCenter,
                        child: FractionalTranslation(
                          translation: Offset(0, 1 - t),
                          child: IgnorePointer(
                            ignoring: t < 0.5,
                            child: Opacity(
                              opacity: (t * 2).clamp(0.0, 1.0),
                              child: ContentStripPanel(
                                padding: const EdgeInsets.only(top: 32),
                                chevron: Symbols.keyboard_arrow_down_rounded,
                                child: ContentStrip(
                                  player: widget.player,
                                  chapters: widget.chapters,
                                  canControl: widget.canControl,
                                  serverId: widget.serverId,
                                  showQueueTab: widget.showQueueTab,
                                  onQueueItemSelected: widget.onQueueItemSelected,
                                  onSeekRequested: widget.onSeekRequested,
                                  onSeekCompleted: widget.onSeekCompleted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Top bar

  Widget _buildTopBar(BuildContext context) {
    final side = _sideInset(context);
    final m = _m;
    final landscape = widget.desktop || !_isPortrait(context);
    final quality = playerQualityLabel(
      widget.metadata,
      versionIndex: _state.selectedMediaIndex,
      isTranscoding: _state.isTranscoding,
      preset: _state.selectedQualityPreset,
    );

    final topBar = SafeArea(
      top: !landscape,
      bottom: false,
      left: false,
      right: false,
      child: ListenableBuilder(
        // macOS windowed: the traffic lights sit where the close button starts.
        listenable: FullscreenStateManager(),
        builder: (context, child) => Padding(
          padding: EdgeInsets.fromLTRB(
            side +
                (widget.desktop
                    ? KPlayerMetrics.lightsInset(
                        macOS: Platform.isMacOS,
                        fullscreen: FullscreenStateManager().isFullscreen,
                      )
                    : 0),
            m.topInset,
            side,
            0,
          ),
          child: child,
        ),
        child: PlayerRevealMotion(
          offset: const Offset(0, -12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildCloseButton(context),
              SizedBox(width: m.topGap),
              ?_buildTopCapsule(),
              SizedBox(width: m.topGap),
              Expanded(
                child: _fadeUnderPanel(
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: m.topGap,
                      runSpacing: 8,
                      children: [
                        Selector<WatchTogetherProvider, bool>(
                          selector: (_, p) => p.isInSession,
                          builder: (context, inSession, _) {
                            if (!inSession) return const SizedBox.shrink();
                            return WatchTogetherSessionIndicator(
                              onCancelAutoHide: widget.onCancelAutoHide,
                              onStartAutoHide: widget.onStartAutoHide,
                            );
                          },
                        ),
                        // Wall clock (landscape only: a portrait row has no room).
                        // Not on the desktop, where the OS has one.
                        if (landscape && !widget.desktop)
                          const SystemClock(
                            style: TextStyle(
                              fontFamily: 'Inter',
                              color: Color(0xCCFFFFFF),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                              shadows: [Shadow(color: Color(0x66000000), blurRadius: 8)],
                            ),
                          ),
                        if (quality != null)
                          PlayerGlassCapsule(
                            height: m.chipHeight,
                            padding: EdgeInsets.symmetric(horizontal: widget.desktop ? 14 : 12),
                            child: Text(
                              quality,
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: m.chipFont,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.24,
                                color: Colors.white,
                                height: 1,
                              ),
                            ),
                          ),
                        if (landscape)
                          PlayerVolumeCapsule(
                            metrics: m,
                            volumeController: widget.desktop ? widget.volumeController : null,
                            onInteractionStart: widget.onCancelAutoHide,
                            onInteractionEnd: widget.onStartAutoHide,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return DesktopAppBarHelper.wrapWithGestureDetector(topBar, opaque: true);
  }

  Widget _buildCloseButton(BuildContext context) {
    void close() => (widget.onBack ?? () => Navigator.of(context).pop(true))();
    return Tooltip(
      message: t.common.close,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: t.common.close,
        onTap: close,
        excludeSemantics: true,
        child: Pressable(
          onTap: close,
          pressedScale: 0.9,
          child: PlayerGlassCircle(
            size: _m.closeSize,
            child: const AppIcon(Symbols.close_rounded, fill: 0, weight: 700, color: Colors.white, size: 20),
          ),
        ),
      ),
    );
  }

  Widget? _buildTopCapsule() {
    final s = _state;
    final m = _m;
    final desktop = widget.desktop;
    final buttons = <Widget>[
      if (s.onTogglePIPMode != null)
        PlayerIconButton(
          size: m.iconButton,
          icon: Symbols.picture_in_picture_alt_rounded,
          tooltip: t.videoControls.pipButton,
          onPressed: s.onTogglePIPMode,
        ),
      if (desktop && s.onToggleFullscreen != null)
        PlayerIconButton(
          size: m.iconButton,
          icon: s.isFullscreen ? Symbols.fullscreen_exit_rounded : Symbols.fullscreen_rounded,
          tooltip: s.isFullscreen ? t.videoControls.exitFullscreenButton : t.videoControls.fullscreenButton,
          checked: s.isFullscreen,
          onPressed: s.onToggleFullscreen,
        ),
      if (s.onCycleBoxFitMode != null)
        PlayerIconButton(
          size: m.iconButton,
          icon: switch (s.boxFitMode) {
            1 => Symbols.aspect_ratio_rounded,
            2 => Symbols.settings_overscan_rounded,
            _ => Symbols.fit_screen_rounded,
          },
          tooltip: switch (s.boxFitMode) {
            1 => t.videoControls.fillScreen,
            2 => t.videoControls.stretch,
            _ => t.videoControls.letterbox,
          },
          semanticLabel: t.videoControls.aspectRatioButton,
          onPressed: s.onCycleBoxFitMode,
        ),
      if (!desktop && s.onToggleRotationLock != null)
        PlayerIconButton(
          icon: s.isRotationLocked ? Symbols.screen_lock_rotation_rounded : Symbols.screen_rotation_rounded,
          tooltip: s.isRotationLocked ? t.videoControls.unlockRotation : t.videoControls.lockRotation,
          semanticLabel: t.videoControls.rotationLockButton,
          checked: s.isRotationLocked,
          active: s.isRotationLocked,
          onPressed: s.onToggleRotationLock,
        ),
      if (!desktop && s.onToggleScreenLock != null)
        PlayerIconButton(
          icon: Symbols.lock_rounded,
          tooltip: t.videoControls.lockScreen,
          semanticLabel: t.videoControls.screenLockButton,
          onPressed: s.onToggleScreenLock,
        ),
    ];
    if (buttons.isEmpty) return null;
    return PlayerGlassCapsule(
      height: m.capsuleHeight,
      padding: EdgeInsets.symmetric(horizontal: desktop ? 5 : 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
    );
  }

  // ---------------------------------------------------------------------------
  // Centre transport

  Widget _buildCenter(BuildContext _) {
    // Hide all playback controls in host-only mode for non-host
    if (!widget.canControl) return const SizedBox.shrink();

    return Center(
      child: FirstFrameGuard(
        hasFirstFrame: widget.hasFirstFrame,
        builder: (context) => PlayerRevealMotion(
          scale: 0.9,
          child: PlayPauseStreamBuilder(
            player: widget.player,
            builder: (context, isPlaying) {
              final playPause = PlayerPlayPauseButton(
                key: _centerKey,
                size: _m.playSize,
                isPlaying: isPlaying,
                semanticLabel: isPlaying ? t.videoControls.pauseButton : t.videoControls.playButton,
                onPressed: () {
                  widget.onPlayPause();
                  if (isPlaying) {
                    widget.onCancelAutoHide?.call();
                  } else {
                    widget.onStartAutoHide?.call();
                  }
                },
              );
              if (widget.isLive) return playPause;
              final seconds = widget.seekTimeSmall;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlayerSeekButton(
                    size: _m.seekSize,
                    seconds: seconds,
                    forward: false,
                    semanticLabel: t.videoControls.seekBackwardButton(seconds: seconds),
                    onPressed: widget.onSeekBackward,
                  ),
                  SizedBox(width: _m.centerGap),
                  playPause,
                  SizedBox(width: _m.centerGap),
                  PlayerSeekButton(
                    size: _m.seekSize,
                    seconds: seconds,
                    forward: true,
                    semanticLabel: t.videoControls.seekForwardButton(seconds: seconds),
                    onPressed: widget.onSeekForward,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom: title + capsule, scrubber, pills

  Widget _buildBottom(BuildContext context) {
    final side = _sideInset(context);
    return SafeArea(
      top: false,
      bottom: !widget.desktop && _isPortrait(context),
      left: false,
      right: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 0, side, _m.bottomPadding),
        child: PlayerRevealMotion(
          offset: const Offset(0, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _buildTitle()),
                  SizedBox(width: widget.desktop ? 24 : 12),
                  _fadeUnderPanel(_buildTrackCapsule()),
                ],
              ),
              SizedBox(height: widget.desktop ? 8 : 2),
              _buildTimeline(),
              SizedBox(height: widget.desktop ? 8 : 4),
              _buildPills(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTitle() {
    final episodeLine = widget.isLive ? widget.liveChannelName : playerEpisodeLine(widget.metadata);
    final title = widget.metadata.title ?? widget.liveChannelName ?? t.common.unknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (episodeLine != null)
          Text(
            episodeLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: _m.episodeFont,
              color: const Color(0xB3FFFFFF),
              height: 1.3,
            ),
          ),
        SizedBox(height: _m.titleGap),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: _m.titleFont,
            fontWeight: FontWeight.w700,
            letterSpacing: _m.titleSpacing,
            color: Colors.white,
            height: 1.2,
          ),
        ),
      ],
    );
  }

  Widget _buildTrackCapsule() {
    final s = _state;
    final m = _m;
    final player = widget.player;
    void openTracks(TrackSheetList list) => _openSheet(
      (_) => TrackSheet(player: player, trackControlsState: s, only: list),
      anchor: _capsuleKey,
      id: list.name,
    );

    final buttons = <Widget>[
      StreamBuilder<TrackSelection>(
        stream: player.streams.track,
        initialData: player.state.track,
        builder: (context, snapshot) {
          final selected = (snapshot.data ?? player.state.track).subtitle;
          final onTrack = selected != null && selected.id != SubtitleTrack.off.id;
          // Drawn into the picture by the server: on screen without a track of its own to tell.
          final hasActive = onTrack || s.burnsSelectedSubtitle;
          final hidden = onTrack && !s.subtitlesVisible;
          return PlayerIconButton(
            size: m.iconButton,
            icon: hidden || !hasActive ? Symbols.subtitles_off_rounded : Symbols.subtitles_rounded,
            tooltip: t.videoControls.subtitlesLabel,
            open: _openPanelId == TrackSheetList.subtitles.name,
            onPressed: () => openTracks(TrackSheetList.subtitles),
          );
        },
      ),
      PlayerIconButton(
        size: m.iconButton,
        icon: Symbols.graphic_eq_rounded,
        tooltip: t.videoControls.audioLabel,
        open: _openPanelId == TrackSheetList.audio.name,
        onPressed: () => openTracks(TrackSheetList.audio),
      ),
      if (s.canControl && !s.isLive)
        StreamBuilder<double>(
          stream: player.streams.rate,
          initialData: player.state.rate,
          builder: (context, snapshot) {
            final rate = snapshot.data ?? 1.0;
            return PlayerIconButton(
              icon: Symbols.speed_rounded,
              size: m.speedButton,
              tooltip: t.videoSettings.playbackSpeed,
              semanticValue: formatPlaybackRate(rate),
              open: _openPanelId == 'speed',
              onPressed: () => _openSheet(
                (_) => VideoSettingsSheet(player: player, trackControlsState: s, startOnSpeed: true),
                anchor: _capsuleKey,
                id: 'speed',
              ),
              child: Text(
                formatPlaybackRate(rate).replaceFirst('x', '×'),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: m.speedFont,
                  fontWeight: FontWeight.w700,
                  color: _openPanelId == 'speed' ? Colors.black : Colors.white,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            );
          },
        ),
      ListenableBuilder(
        listenable: SleepTimerService(),
        builder: (context, _) {
          final shader = s.shaderService;
          final active =
              SleepTimerService().isActive ||
              s.audioSyncOffset != 0 ||
              s.subtitleSyncOffset != 0 ||
              (shader != null && shader.isSupported && shader.currentPreset.isEnabled) ||
              (s.videoZoomScale - 1.0).abs() > 0.0001;
          return PlayerIconButton(
            size: m.iconButton,
            icon: Symbols.tune_rounded,
            tooltip: t.videoControls.settingsButton,
            active: active,
            checked: active,
            open: _openPanelId == 'tune',
            onPressed: () => _openSheet(
              (_) => VideoSettingsSheet(player: player, trackControlsState: s),
              anchor: _capsuleKey,
              id: 'tune',
            ),
          );
        },
      ),
    ];
    return PlayerGlassCapsule(
      key: _capsuleKey,
      height: m.capsuleHeight,
      padding: EdgeInsets.symmetric(horizontal: widget.desktop ? 5 : 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
    );
  }

  Widget _buildTimeline() {
    if (widget.isLive) {
      if (widget.captureBuffer != null) {
        // Live TV with time-shift: seekable timeline
        return FirstFrameGuard(
          hasFirstFrame: widget.hasFirstFrame,
          builder: (context) => LiveTimelineBar(
            player: widget.player,
            captureBuffer: widget.captureBuffer!,
            epochForPosition: widget.liveEpochForPosition!,
            isAtLiveEdge: widget.isAtLiveEdge,
            onSeekEnd: widget.onLiveSeek,
            horizontalLayout: false,
            enabled: widget.canControl,
          ),
        );
      }
      // Fallback: static LIVE badge (no capture buffer)
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: const BoxDecoration(
                color: Color(0xFFFF3B30),
                borderRadius: BorderRadius.all(Radius.circular(6)),
              ),
              child: Text(
                t.liveTv.live,
                style: const TextStyle(color: Colors.white, fontWeight: .bold, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    return FirstFrameGuard(
      hasFirstFrame: widget.hasFirstFrame,
      placeholder: const SizedBox(height: 30),
      builder: (context) => StreamBuilder<Duration>(
        stream: widget.player.streams.position,
        initialData: widget.player.state.position,
        builder: (context, positionSnapshot) => StreamBuilder<Duration>(
          stream: widget.player.streams.duration,
          initialData: widget.player.state.duration,
          builder: (context, durationSnapshot) => StreamBuilder<List<BufferRange>>(
            stream: widget.player.streams.bufferRanges,
            initialData: widget.player.state.bufferRanges,
            builder: (context, bufferSnapshot) {
              final duration = durationSnapshot.data ?? Duration.zero;
              var position = positionSnapshot.data ?? Duration.zero;
              if (position.isNegative) position = Duration.zero;
              if (duration > Duration.zero && position > duration) position = duration;
              return RepaintBoundary(
                child: PlayerScrubber(
                  position: position,
                  duration: duration,
                  bufferRanges: bufferSnapshot.data ?? const [],
                  chapters: widget.chapters,
                  showChapterGaps: widget.chaptersLoaded && widget.showChapterMarkersOnTimeline,
                  onSeek: widget.onSeek,
                  onSeekEnd: widget.onSeekEnd,
                  onScrubStart: widget.onScrubStart,
                  onScrubEnd: widget.onScrubEnd,
                  enabled: widget.canControl,
                  thumbnailDataBuilder: widget.thumbnailDataBuilder,
                  metrics: _m,
                  hoverPreview: widget.desktop,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPills() {
    final s = _state;
    final isEpisode = widget.metadata.kind == MediaKind.episode;
    final hasQueue = widget.showQueueTab && widget.onQueueItemSelected != null;
    final m = _m;
    final pills = <Widget>[
      PlayerPill(
        height: m.pillHeight,
        fontSize: m.pillFont,
        label: t.kinoraPlayer.info,
        onPressed: () =>
            _openSheet((_) => PlayerInfoSheet(metadata: widget.metadata, versionIndex: s.selectedMediaIndex)),
      ),
      if (hasQueue)
        PlayerPill(
          height: m.pillHeight,
          fontSize: m.pillFont,
          label: isEpisode ? t.kinoraPlayer.episodes : t.videoControls.queue,
          onPressed: widget.desktop && isEpisode
              ? _openEpisodes
              : () => _openSheet((_) => QueueSheet(onItemSelected: widget.onQueueItemSelected!)),
        ),
      if (widget.chapters.isNotEmpty)
        PlayerPill(
          key: _chaptersKey,
          height: m.pillHeight,
          fontSize: m.pillFont,
          label: t.videoControls.chapters,
          filled: _openPanelId == 'chapters',
          onPressed: () => _openSheet(
            anchor: _chaptersKey,
            anchorEnd: false,
            id: 'chapters',
            (_) => ChapterSheet(
              player: widget.player,
              chapters: widget.chapters,
              chaptersLoaded: widget.chaptersLoaded,
              canControl: s.canControl,
              serverId: widget.serverId ?? s.serverId,
              onSeekRequested: widget.onSeekRequested,
              onSeekCompleted: widget.onSeekCompleted,
            ),
          ),
        ),
      if (!widget.isLive && widget.onPrevious != null)
        PlayerPill(
          height: m.pillHeight,
          fontSize: m.pillFont,
          label: '',
          icon: Symbols.skip_previous_rounded,
          semanticLabel: t.videoControls.previousButton,
          onPressed: widget.onPrevious,
        ),
      if (!widget.isLive && widget.onNext != null)
        PlayerPill(
          height: m.pillHeight,
          fontSize: m.pillFont,
          label: isEpisode ? t.kinoraPlayer.nextEpisode : t.videoControls.playNext,
          icon: Symbols.skip_next_rounded,
          semanticLabel: t.videoControls.nextButton,
          onPressed: widget.onNext,
        ),
    ];
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(spacing: m.pillGap, runSpacing: 8, children: pills),
    );
  }
}
