import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/overlay_sheet.dart';
import '../glass.dart';
import 'detail_controls.dart';

/// Where a trailer preview plays from.
@immutable
class KTrailerSource {
  const KTrailerSource({required this.uri, this.headers = const {}, this.isHls = false});

  final Uri uri;
  final Map<String, String> headers;

  /// A server transcode (HLS playlist) rather than the file itself.
  final bool isHls;
}

/// What a [KTrailerPlayer] reports while it plays.
@immutable
class KTrailerPlayback {
  const KTrailerPlayback({
    this.size = Size.zero,
    this.position = Duration.zero,
    this.playing = false,
    this.ended = false,
    this.failed = false,
  });

  /// The video's pixel size ([Size.zero] until known).
  final Size size;
  final Duration position;
  final bool playing;
  final bool ended;
  final bool failed;
}

/// The inline trailer's player: a video that renders into a Flutter texture,
/// so it scrolls, stretches and clips with the hero like any other widget.
/// (The app's full-screen players draw on a native surface under the Flutter
/// view, which cannot follow a scrolling page.)
///
/// The hero only talks to this interface; tests hand it a fake.
abstract class KTrailerPlayer {
  /// Opens the stream. Completes once the video's size is known; throws when
  /// it cannot be opened.
  Future<void> prepare();
  Future<void> play();
  Future<void> pause();
  Future<void> setVolume(double volume);
  Future<void> seekTo(Duration position);
  ValueListenable<KTrailerPlayback> get playback;

  /// The video itself, at any size (the hero cover-fits it).
  Widget buildView();

  /// Stops decoding and frees the decoder and the texture.
  Future<void> dispose();
}

typedef KTrailerPlayerFactory = KTrailerPlayer Function(KTrailerSource source);

/// What the hero's trailer shares with the rest of the page: whether the
/// video is on screen (the top bar's mute button shows only then) and the
/// mute switch.
///
/// The mute choice is kept for the app session ([sessionMuted]) and starts
/// muted on every launch.
class KDetailTrailerController extends ChangeNotifier {
  /// Muted until the user says otherwise; not persisted.
  static bool sessionMuted = true;

  KTrailerPlayer? _player;
  bool _videoVisible = false;

  /// Whether the trailer is what the hero shows (from the start of its
  /// fade-in to the start of its fade-out).
  bool get videoVisible => _videoVisible;

  bool get muted => sessionMuted;

  void toggleMute() => setMuted(!sessionMuted);

  void setMuted(bool value) {
    if (sessionMuted == value) return;
    sessionMuted = value;
    final player = _player;
    if (player != null) unawaited(_quietly(player.setVolume(value ? 0 : 1)));
    notifyListeners();
  }

  void _attach(KTrailerPlayer? player) => _player = player;

  void _setVideoVisible(bool value) {
    if (_videoVisible == value) return;
    _videoVisible = value;
    notifyListeners();
  }
}

Future<void> _quietly(Future<void> future) async {
  try {
    await future;
  } catch (_) {
    // A preview never reports its failures: the hero keeps its picture.
  }
}

enum _Phase {
  /// Nothing exists: no timer, no player.
  idle,

  /// Waiting out the idle delay.
  armed,

  /// Asking the server where the trailer plays from.
  resolving,

  /// The player exists, hidden, and has not drawn a frame yet.
  preparing,

  /// The video is on screen (fading in, or fully shown).
  showing,
}

/// The trailer that plays in the detail hero, over the backdrop.
///
/// It is a layer of the hero's artwork (the last child of its stack), so it
/// gets the artwork's clip, overscroll stretch and scrims for free. Until the
/// video has actually drawn a frame this builds nothing at all; the backdrop
/// stays underneath for its whole life, so every way out (the trailer ends,
/// fails, the page is covered or begins to close) is "stop drawing the video".
///
/// Nothing here runs until the page is at rest: [ready] (the route has landed
/// and the page shows its content), then [idleDelay] without scrolling. The
/// player is released when the page is covered by another route, sent to the
/// background, dragged or closed; it is only paused while the hero is
/// scrolled away or a sheet is open over the page.
class KDetailHeroTrailer extends StatefulWidget {
  const KDetailHeroTrailer({
    super.key,
    required this.controller,
    required this.ready,
    required this.resolve,
    required this.playerFactory,
    required this.scrollController,
    required this.heroHeight,
    this.idleDelay = defaultIdleDelay,
    this.fadeDuration = defaultFadeDuration,
    this.prepareTimeout = defaultPrepareTimeout,
  });

  final KDetailTrailerController controller;

  /// The page is at rest with its content shown, and a trailer may play at
  /// all (phone layout, motion not reduced, the setting allows it).
  final bool ready;

  /// Where the trailer plays from; null when the title has none (or it may
  /// not play on this connection). Asked once the page has been idle.
  final Future<KTrailerSource?> Function() resolve;

  final KTrailerPlayerFactory playerFactory;
  final ScrollController scrollController;
  final double heroHeight;
  final Duration idleDelay;
  final Duration fadeDuration;

  /// How long the player may take to draw its first frame before the hero
  /// gives up on it.
  final Duration prepareTimeout;

  static const Duration defaultIdleDelay = Duration(milliseconds: 1000);
  static const Duration defaultFadeDuration = Duration(milliseconds: 500);
  static const Duration defaultPrepareTimeout = Duration(seconds: 12);

  /// Playback that has to be seen before the video is shown: proof that the
  /// decoder is delivering frames to the texture, not just that it opened.
  static const Duration firstFrameProof = Duration(milliseconds: 120);

  /// The hero counts as on screen while less than this much of it has
  /// scrolled under the top edge.
  static const double scrolledAwayFraction = 0.6;

  @override
  State<KDetailHeroTrailer> createState() => _KDetailHeroTrailerState();
}

class _KDetailHeroTrailerState extends State<KDetailHeroTrailer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _fade = AnimationController(vsync: this, duration: widget.fadeDuration)
    ..addStatusListener(_onFadeStatus);
  late final Animation<double> _fadeCurve = CurvedAnimation(parent: _fade, curve: Curves.easeInOut);
  final GlobalKey _viewKey = GlobalKey(debugLabel: 'KDetailHeroTrailer.view');

  _Phase _phase = _Phase.idle;
  KTrailerPlayer? _player;
  Timer? _idleTimer;
  Timer? _timeout;

  /// Bumped whenever what is in flight is abandoned.
  int _generation = 0;

  /// The trailer ended, failed or the page is leaving: nothing starts again.
  /// Set through [_finish].
  bool _finished = false;

  /// Whether [_onScroll] is on the page's scroll controller: until [_finish].
  bool _watchingScroll = false;
  bool _showVideo = false;
  bool _leaving = false;

  /// Where to pick the trailer up again after the player was released.
  Duration _resumeAt = Duration.zero;
  Duration _preparedAt = Duration.zero;
  bool _prepared = false;
  bool _wantPlaying = false;

  /// Set while a lifecycle method that is followed by this widget's build
  /// runs: state changes need no [setState] there (and may not call it).
  bool _buildFollows = false;
  DateTime _lastScroll = DateTime.fromMillisecondsSinceEpoch(0);

  // The gates.
  ModalRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  ValueNotifier<bool>? _userGesture;
  bool _routeCurrent = true;
  ValueListenable<TickerModeData>? _tickers;
  bool _routeIsCurrent = true;
  bool _closing = false;
  bool _dragging = false;
  bool _heroInView = true;
  AppLifecycleState _lifecycle = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;

  bool get _backgrounded =>
      _lifecycle == AppLifecycleState.paused ||
      _lifecycle == AppLifecycleState.hidden ||
      _lifecycle == AppLifecycleState.detached;

  /// Whether a player may exist at all.
  bool get _mayRun => widget.ready && _routeCurrent && !_closing && !_dragging && !_backgrounded;

  /// Whether it may be decoding right now.
  bool get _mayPlay =>
      _mayRun &&
      _heroInView &&
      _lifecycle == AppLifecycleState.resumed &&
      OverlaySheetController.openSheetCount.value == 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scrollController.addListener(_onScroll);
    _watchingScroll = true;
    OverlaySheetController.openSheetCount.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _route = route;
    final animation = route?.animation;
    if (!identical(animation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteStatus);
      _routeAnimation = animation?..addStatusListener(_onRouteStatus);
    }
    final gesture = Navigator.maybeOf(context)?.userGestureInProgressNotifier;
    if (!identical(gesture, _userGesture)) {
      _userGesture?.removeListener(_onUserGesture);
      _userGesture = gesture?..addListener(_onUserGesture);
    }
    // Rebuilt by the route's scope when another route covers or uncovers it.
    // An opaque route in ANY ancestor navigator (the desktop player and Live TV
    // push on the root navigator, above the nested content one) disables the
    // tickers of everything beneath it without making this route non-current.
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickers)) {
      _tickers?.removeListener(_onTickerMode);
      _tickers = tickers..addListener(_onTickerMode);
    }
    _routeIsCurrent = route?.isCurrent ?? true;
    _routeCurrent = _routeIsCurrent && tickers.value.enabled;
    _closing = _closing || animation?.status == AnimationStatus.reverse;
    _dragging = (gesture?.value ?? false) && _routeCurrent;
    _buildFollows = true;
    _sync();
    _buildFollows = false;
  }

  void _onTickerMode() {
    final now = _routeIsCurrent && (_tickers?.value.enabled ?? true);
    if (now == _routeCurrent) return;
    _routeCurrent = now;
    _sync();
  }

  @override
  void didUpdateWidget(KDetailHeroTrailer old) {
    super.didUpdateWidget(old);
    if (_watchingScroll && !identical(old.scrollController, widget.scrollController)) {
      old.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }
    if (old.fadeDuration != widget.fadeDuration) _fade.duration = widget.fadeDuration;
    if (old.ready != widget.ready) {
      _buildFollows = true;
      _sync();
      _buildFollows = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  static bool _isClosing(AnimationStatus? status) =>
      status == AnimationStatus.reverse || status == AnimationStatus.dismissed;

  /// The page began to leave (a pop, or a drag let go past the threshold).
  void _onRouteStatus(AnimationStatus status) {
    if (!_isClosing(status)) return;
    _closing = true;
    _sync();
  }

  void _onUserGesture() {
    // A back-swipe or drag-to-dismiss on this page's navigator.
    _dragging = (_userGesture?.value ?? false) && (_route?.isCurrent ?? true);
    _sync();
  }

  void _onScroll() {
    final controller = widget.scrollController;
    if (!controller.hasClients || controller.positions.length != 1) return;
    _lastScroll = clock.now();
    final inView = controller.position.pixels < widget.heroHeight * KDetailHeroTrailer.scrolledAwayFraction;
    if (inView == _heroInView) return;
    _heroInView = inView;
    _sync();
  }

  /// Nothing starts again. The page's scroll only ever decided whether and
  /// when the trailer plays: from here on it is not listened to, so the rest
  /// of the page's life its scroll ticks cost the hero nothing.
  void _finish() {
    _finished = true;
    if (!_watchingScroll) return;
    _watchingScroll = false;
    widget.scrollController.removeListener(_onScroll);
  }

  bool get _scrolling {
    final controller = widget.scrollController;
    if (!controller.hasClients || controller.positions.length != 1) return false;
    return controller.position.isScrollingNotifier.value;
  }

  /// Brings the player in line with the gates. Safe to call from anywhere,
  /// any number of times.
  void _sync() {
    if (!mounted) return;
    if (_closing) _finish();
    if (!_mayRun) {
      _release(remember: !_finished);
      return;
    }
    if (_finished) return;
    switch (_phase) {
      case _Phase.idle:
        if (_mayPlay) _arm(widget.idleDelay);
      case _Phase.armed:
        // The hero left the screen (or a sheet opened) before the delay ran
        // out: start over when it is back.
        if (!_mayPlay) {
          _idleTimer?.cancel();
          _idleTimer = null;
          _phase = _Phase.idle;
        }
      case _Phase.resolving:
        break;
      case _Phase.preparing || _Phase.showing:
        _applyPlayState();
    }
  }

  void _arm(Duration delay) {
    _idleTimer?.cancel();
    _phase = _Phase.armed;
    _idleTimer = Timer(delay, _onIdle);
  }

  void _onIdle() {
    _idleTimer = null;
    if (!mounted || _phase != _Phase.armed) return;
    // Not while the page is moving: wait for calm.
    final sinceScroll = clock.now().difference(_lastScroll);
    if (_scrolling) {
      _arm(const Duration(milliseconds: 400));
      return;
    }
    if (sinceScroll < widget.idleDelay) {
      _arm(widget.idleDelay - sinceScroll);
      return;
    }
    unawaited(_start());
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _phase = _Phase.resolving;
    KTrailerSource? source;
    try {
      source = await widget.resolve();
    } catch (_) {
      source = null;
    }
    if (!mounted || generation != _generation) return;
    if (source == null) {
      _giveUp();
      return;
    }

    final KTrailerPlayer player;
    try {
      // A phone has a handful of hardware decoders, and players of pages
      // just left may still be waiting for a quiet moment to be freed (up to
      // seven seconds on a screen that keeps moving): this page has sat idle
      // for its delay, so this is one, and theirs come back before another
      // is asked for.
      KTrailerRelease.flush();
      player = widget.playerFactory(source);
    } catch (_) {
      _giveUp();
      return;
    }
    _player = player;
    _prepared = false;
    _wantPlaying = false;
    _phase = _Phase.preparing;
    _timeout = Timer(widget.prepareTimeout, _giveUp);
    try {
      await player.prepare();
      // Stale: whoever abandoned this run already disposed the player.
      if (!mounted || generation != _generation) return;
      await player.setVolume(widget.controller.muted ? 0 : 1);
      if (_resumeAt > Duration.zero) await player.seekTo(_resumeAt);
    } catch (_) {
      if (mounted && generation == _generation) _giveUp();
      return;
    }
    if (!mounted || generation != _generation) return;
    _preparedAt = _resumeAt;
    _prepared = true;
    widget.controller._attach(player);
    player.playback.addListener(_onPlayback);
    _applyPlayState();
  }

  void _applyPlayState() {
    final player = _player;
    // Still opening: [_start] applies the gates when it is.
    if (player == null || !_prepared) return;
    final play = _mayPlay;
    if (_phase == _Phase.preparing) {
      // The first-frame deadline only runs while the player is trying.
      _timeout?.cancel();
      _timeout = play ? Timer(widget.prepareTimeout, _giveUp) : null;
    }
    if (play == _wantPlaying) return;
    _wantPlaying = play;
    unawaited(_quietly(play ? player.play() : player.pause()));
  }

  void _onPlayback() {
    final player = _player;
    if (!mounted || player == null) return;
    final playback = player.playback.value;
    if (playback.failed) {
      _giveUp();
      return;
    }
    switch (_phase) {
      case _Phase.preparing:
        final played = playback.position - _preparedAt;
        if (playback.playing && !playback.size.isEmpty && played >= KDetailHeroTrailer.firstFrameProof) _reveal();
      case _Phase.showing:
        if (playback.ended) _end();
      case _Phase.idle || _Phase.armed || _Phase.resolving:
        break;
    }
  }

  /// The video has drawn: cross-fade to it, once.
  void _reveal() {
    _timeout?.cancel();
    _timeout = null;
    _phase = _Phase.showing;
    _leaving = false;
    _rebuild(() => _showVideo = true);
    unawaited(_fade.forward(from: 0));
    _announce(true);
  }

  /// The trailer played out: fade back to the backdrop and stop for good.
  void _end() {
    _finish();
    _leaving = true;
    _resumeAt = Duration.zero;
    _announce(false);
    _rebuild(() {});
    unawaited(_fade.reverse());
  }

  void _onFadeStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed && _leaving) {
      _release(remember: false);
    } else if (status == AnimationStatus.completed) {
      // Fully shown: drop the opacity layer.
      _rebuild(() {});
    }
  }

  /// Anything went wrong: the hero keeps its picture and nothing is retried.
  void _giveUp() {
    _finish();
    _release(remember: false);
  }

  /// Drops the video from the tree at once and frees the player.
  void _release({required bool remember}) {
    _idleTimer?.cancel();
    _idleTimer = null;
    _timeout?.cancel();
    _timeout = null;
    _generation++;
    _phase = _Phase.idle;
    _leaving = false;
    final player = _player;
    _player = null;
    widget.controller._attach(null);
    if (player != null) {
      player.playback.removeListener(_onPlayback);
      if (remember) _resumeAt = player.playback.value.position;
      if (_closing || _dragging) {
        // The page is about to fly or to follow the finger. Freeing the
        // native player is a synchronous call on the thread that draws the
        // frames: it waits until nothing moves.
        KTrailerRelease.whenQuiet(player);
      } else {
        // Covered or in the background: the decoder is wanted elsewhere.
        KTrailerRelease.now(player);
      }
    }
    if (!remember) _resumeAt = Duration.zero;
    _announce(false);
    if (_showVideo) {
      _fade.stop();
      _fade.value = 0;
      _rebuild(() => _showVideo = false);
    }
  }

  bool get _midFrame => SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks;

  void _rebuild(VoidCallback change) {
    if (!mounted) return;
    if (_buildFollows) {
      change();
    } else if (_midFrame) {
      // A gate changed while the frame was being built or painted.
      change();
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(change);
    }
  }

  /// Tells the top bar whether the video is on screen. Its listeners rebuild,
  /// so mid-frame the news waits for the end of the frame.
  void _announce(bool visible) {
    final controller = widget.controller;
    if (!_buildFollows && !_midFrame) {
      controller._setVideoVisible(visible);
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller._setVideoVisible(_phase == _Phase.showing && !_leaving);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_watchingScroll) widget.scrollController.removeListener(_onScroll);
    OverlaySheetController.openSheetCount.removeListener(_sync);
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _tickers?.removeListener(_onTickerMode);
    _userGesture?.removeListener(_onUserGesture);
    _idleTimer?.cancel();
    _timeout?.cancel();
    _generation++;
    final player = _player;
    _player = null;
    if (player != null) {
      player.playback.removeListener(_onPlayback);
      if (_closing || _dragging) {
        // The page goes away in the frame that hands the screen back to the
        // page below: not the frame to free a decoder in.
        KTrailerRelease.whenQuiet(player);
      } else {
        KTrailerRelease.now(player);
      }
    }
    // After this frame: the top bar listens to the controller and is being
    // torn down with the page.
    final controller = widget.controller.._attach(null);
    SchedulerBinding.instance.addPostFrameCallback((_) => controller._videoVisible = false);
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (!_showVideo || player == null) return const SizedBox.shrink();
    final size = player.playback.value.size;
    Widget video = KeyedSubtree(
      key: _viewKey,
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: size.width, height: size.height, child: player.buildView()),
      ),
    );
    // An opacity layer only for the length of a fade.
    if (!_fade.isCompleted) video = FadeTransition(opacity: _fadeCurve, child: video);
    return IgnorePointer(
      child: ExcludeSemantics(child: RepaintBoundary(child: video)),
    );
  }
}

/// The top bar's mute switch for the hero trailer: a glass circle like the
/// share button it sits beside. It takes no room until the trailer is on
/// screen, then fades in (and out again when the trailer leaves).
class KDetailTrailerMuteButton extends StatefulWidget {
  const KDetailTrailerMuteButton({
    super.key,
    required this.controller,
    required this.muteTooltip,
    required this.unmuteTooltip,
    this.size = 42,
    this.gap = 10,
  });

  final KDetailTrailerController controller;

  /// Label while the sound is on.
  final String muteTooltip;

  /// Label while the sound is off.
  final String unmuteTooltip;
  final double size;

  /// Space kept between the button and what follows it.
  final double gap;

  @override
  State<KDetailTrailerMuteButton> createState() => _KDetailTrailerMuteButtonState();
}

class _KDetailTrailerMuteButtonState extends State<KDetailTrailerMuteButton> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))
    ..addStatusListener((_) {
      if (mounted) setState(() {});
    });

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
    if (widget.controller.videoVisible) _fade.value = 1;
  }

  @override
  void didUpdateWidget(KDetailTrailerMuteButton old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    old.controller.removeListener(_onController);
    widget.controller.addListener(_onController);
    _onController();
  }

  void _onController() {
    if (!mounted) return;
    final visible = widget.controller.videoVisible;
    if (visible && _fade.status != AnimationStatus.forward && !_fade.isCompleted) {
      unawaited(_fade.forward());
    } else if (!visible && _fade.status != AnimationStatus.reverse && !_fade.isDismissed) {
      unawaited(_fade.reverse());
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_fade.isDismissed) return const SizedBox.shrink();
    final muted = widget.controller.muted;
    final fading = !_fade.isCompleted;
    Widget button = KGlassIconButton(
      icon: muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded,
      size: widget.size,
      iconSize: 20,
      tooltip: muted ? widget.unmuteTooltip : widget.muteTooltip,
      onTap: widget.controller.toggleMute,
    );
    if (fading) {
      // Glass cannot read its backdrop from inside an opacity layer: flat
      // for the length of the fade, real glass once it is fully there.
      button = FadeTransition(
        opacity: _fade,
        child: FlatGlassScope(child: button),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(end: widget.gap),
      child: button,
    );
  }
}

/// Frees trailer players without costing a frame of a transition.
///
/// Disposing a player releases its decoder synchronously on the platform
/// thread, which on Android is the thread the UI runs on. A player that is
/// dropped because the page is being dragged or closed is silenced at once
/// and freed when the screen is at rest: nothing animating, or (a page with
/// something that always animates) no finger on the glass for a while.
abstract final class KTrailerRelease {
  static final List<KTrailerPlayer> _waiting = [];
  static Timer? _timer;
  static int _quietChecks = 0;
  static int _checks = 0;
  static int _untouchedChecks = 0;
  static final Set<int> _pointers = <int>{};

  static const Duration _interval = Duration(milliseconds: 120);

  /// Checks without a pointer event before a page that never stops
  /// animating counts as at rest: a flick has run out by then.
  static const int _untouchedForRest = 12;

  /// A decoder is not held longer than this, whatever the screen is doing.
  static const int _maxChecks = 60;

  /// Frees [player], and every player still waiting, right now.
  static void now(KTrailerPlayer player) {
    unawaited(_quietly(player.dispose()));
    flush();
  }

  /// Silences [player] now and frees it once the screen is at rest.
  static void whenQuiet(KTrailerPlayer player) {
    unawaited(_quietly(player.pause()));
    _waiting.add(player);
    _quietChecks = 0;
    _checks = 0;
    _untouchedChecks = 0;
    if (_timer != null) return;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _timer = Timer.periodic(_interval, (_) => _check());
  }

  /// Players silenced and not freed yet.
  @visibleForTesting
  static int get debugWaiting => _waiting.length;

  /// Frees every waiting player.
  static void flush() {
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      _pointers.clear();
    }
    final players = List<KTrailerPlayer>.of(_waiting);
    _waiting.clear();
    for (final player in players) {
      unawaited(_quietly(player.dispose()));
    }
  }

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _pointers.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointers.remove(event.pointer);
    }
    _untouchedChecks = 0;
  }

  static void _check() {
    final scheduler = SchedulerBinding.instance;
    final still = scheduler.transientCallbackCount == 0 && !scheduler.hasScheduledFrame;
    _quietChecks = still && _pointers.isEmpty ? _quietChecks + 1 : 0;
    _untouchedChecks = _pointers.isEmpty ? _untouchedChecks + 1 : 0;
    _checks++;
    if (_quietChecks >= 2 || _untouchedChecks >= _untouchedForRest || _checks >= _maxChecks) flush();
  }
}
