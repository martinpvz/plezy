import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/music/music_playback_service.dart';
import '../../services/settings_service.dart';
import '../../services/theme_music/theme_music_controller.dart';
import 'detail_trailer.dart';

/// Lets a detail page play its series' theme tune (see
/// [ThemeMusicController]). It builds nothing of its own: [child] is the page,
/// unchanged.
///
/// The page says what it would play ([demand], null while it is not a show or
/// season page, still loading, offline, not yet at rest...); this adds the
/// gates only the widget tree knows and withdraws the demand the moment any of
/// them closes:
///
/// - the page is covered by another route (an episode, another season, the
///   player), is being popped, or is being dragged away;
/// - the app is not in the foreground;
/// - the hero trailer is on screen with its sound on;
/// - the in-app music player is playing (or loading) a track;
/// - the "Series theme music" setting is off.
class ThemeMusicHost extends StatefulWidget {
  const ThemeMusicHost({super.key, required this.demand, required this.child, this.trailer, this.controller});

  final ThemeMusicDemand? demand;
  final KDetailTrailerController? trailer;

  /// The app-wide controller unless a test hands its own.
  final ThemeMusicController? controller;
  final Widget child;

  @override
  State<ThemeMusicHost> createState() => _ThemeMusicHostState();
}

class _ThemeMusicHostState extends State<ThemeMusicHost> with WidgetsBindingObserver {
  ModalRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  ValueNotifier<bool>? _userGesture;
  ValueNotifier<bool>? _setting;
  KDetailTrailerController? _trailer;
  MusicPlaybackService? _music;
  bool _routeCurrent = true;
  ValueListenable<TickerModeData>? _tickers;
  bool _routeIsCurrent = true;
  bool _closing = false;
  bool _dragging = false;
  AppLifecycleState _lifecycle = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
  bool _wasBackgrounded = false;

  ThemeMusicController get _controller => widget.controller ?? ThemeMusicController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setting = SettingsService.instanceOrNull?.listenable(SettingsService.seriesThemeMusic)?..addListener(_onSetting);
    _watchTrailer(widget.trailer);
    _controller.enabled = _setting?.value ?? true;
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
    _watchMusic(_findMusic());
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
    final status = animation?.status;
    if (status != null) _closing = _isClosing(status);
    _dragging = (gesture?.value ?? false) && _routeCurrent;
    _sync();
  }

  void _onTickerMode() {
    final now = _routeIsCurrent && (_tickers?.value.enabled ?? true);
    if (now == _routeCurrent) return;
    _routeCurrent = now;
    _sync();
  }

  @override
  void didUpdateWidget(ThemeMusicHost old) {
    super.didUpdateWidget(old);
    if (!identical(old.trailer, widget.trailer)) _watchTrailer(widget.trailer);
    _sync();
  }

  MusicPlaybackService? _findMusic() {
    try {
      return Provider.of<MusicPlaybackService>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _watchMusic(MusicPlaybackService? music) {
    if (identical(music, _music)) return;
    _music?.removeListener(_sync);
    _music = music?..addListener(_sync);
  }

  void _watchTrailer(KDetailTrailerController? trailer) {
    _trailer?.removeListener(_sync);
    _trailer = trailer?..addListener(_sync);
  }

  void _onSetting() {
    _controller.enabled = _setting?.value ?? true;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  /// Popping (or being dragged back). A back gesture that is cancelled runs
  /// the route forward again, which reopens the page to its tune.
  static bool _isClosing(AnimationStatus status) =>
      status == AnimationStatus.reverse || status == AnimationStatus.dismissed;

  void _onRouteStatus(AnimationStatus status) {
    final closing = _isClosing(status);
    if (closing == _closing) return;
    _closing = closing;
    _sync();
  }

  void _onUserGesture() {
    _dragging = (_userGesture?.value ?? false) && (_route?.isCurrent ?? true);
    _sync();
  }

  bool get _backgrounded => _lifecycle != AppLifecycleState.resumed;

  /// The trailer is on screen and can be heard: the theme stays out of it.
  bool get _trailerAudible {
    final trailer = _trailer;
    return trailer != null && trailer.videoVisible && !trailer.muted;
  }

  /// The user's own music (mini player) always wins over a theme tune.
  bool get _musicPlaying {
    final status = _music?.status;
    return status == MusicPlaybackStatus.playing || status == MusicPlaybackStatus.loading;
  }

  void _sync() {
    final demand = widget.demand;
    final open =
        demand != null &&
        _routeCurrent &&
        !_closing &&
        !_dragging &&
        !_backgrounded &&
        !_trailerAudible &&
        !_musicPlaying;
    // Leaving the foreground cuts the tune without a fade (timers may not run).
    final immediate = _backgrounded && !_wasBackgrounded;
    _wasBackgrounded = _backgrounded;
    _controller.setDemand(this, open ? demand : null, immediate: immediate);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _tickers?.removeListener(_onTickerMode);
    _userGesture?.removeListener(_onUserGesture);
    _setting?.removeListener(_onSetting);
    _trailer?.removeListener(_sync);
    _music?.removeListener(_sync);
    _controller.setDemand(this, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
