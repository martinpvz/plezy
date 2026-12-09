import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../widgets/overlay_sheet.dart';
import '../detail/detail_trailer.dart';

/// Where card [index]'s trailer plays from; null when it has none (or may not
/// play on this connection). Never throws.
typedef KFeaturedTrailerResolver = Future<KTrailerSource?> Function(int index);

/// What the "Fila destacada" row's trailer is doing.
enum KFeaturedTrailerPhase {
  /// Nothing exists: no timer, no player.
  idle,

  /// Waiting out the start delay on a settled card.
  armed,

  /// Asking the server where the trailer plays from.
  resolving,

  /// The player exists, hidden, and has not drawn a frame yet.
  preparing,

  /// The video is on screen (fading in, or fully shown).
  showing,

  /// The video is fading out; the player is freed once it has.
  leaving,
}

/// The one trailer of the Home "featured collection" row.
///
/// The row has many cards and exactly one player: it belongs to the card the
/// row has settled on, and it is freed the moment anything says it should not
/// run (a drag, another card, the row mostly off screen, a page over Home,
/// the app in the background, the setting). Cards only read this; their
/// layers rebuild on a change of [phase] / [videoIndex] (a handful of times
/// per trailer), never per frame. The fade has its own [fade] animation.
///
/// It reuses the detail hero's pieces ([KTrailerPlayer], [KTrailerSource],
/// [KTrailerRelease]) and its discipline: the player is created only after
/// the row has been at rest for [startDelay], is shown only once it has
/// proven it decodes frames, and is freed when the screen is at rest.
class KFeaturedTrailerController extends ChangeNotifier {
  KFeaturedTrailerController({
    required TickerProvider vsync,
    required this.resolve,
    required this.playerFactory,
    this.startDelay = defaultStartDelay,
    this.fadeDuration = defaultFadeDuration,
    this.leaveDuration = defaultLeaveDuration,
    this.prepareTimeout = defaultPrepareTimeout,
  }) {
    _fade = AnimationController(vsync: vsync, duration: fadeDuration, reverseDuration: leaveDuration)
      ..addStatusListener(_onFadeStatus);
    fade = CurvedAnimation(parent: _fade, curve: Curves.easeInOut);
    OverlaySheetController.openSheetCount.addListener(_sync);
  }

  final KFeaturedTrailerResolver resolve;
  final KTrailerPlayerFactory playerFactory;
  final Duration startDelay;
  final Duration fadeDuration;
  final Duration leaveDuration;
  final Duration prepareTimeout;

  static const Duration defaultStartDelay = Duration(milliseconds: 150);
  static const Duration defaultFadeDuration = Duration(milliseconds: 450);
  static const Duration defaultLeaveDuration = Duration(milliseconds: 220);
  static const Duration defaultPrepareTimeout = Duration(seconds: 12);

  /// Playback that has to be seen before the video is shown (see
  /// [KDetailHeroTrailer.firstFrameProof]).
  static const Duration firstFrameProof = KDetailHeroTrailer.firstFrameProof;

  /// The card has to show at least this much of itself vertically for a
  /// trailer to start, and less than [stopFraction] ends one: the gap keeps a
  /// card hovering at the edge from starting and stopping all the time.
  static const double startFraction = 0.6;
  static const double stopFraction = 0.5;

  late final AnimationController _fade;

  /// 0 (artwork) to 1 (video). Drives the video's and the chrome's opacity.
  late final Animation<double> fade;

  KFeaturedTrailerPhase _phase = KFeaturedTrailerPhase.idle;
  KTrailerPlayer? _player;
  int? _playerIndex;
  Timer? _startTimer;
  Timer? _timeout;
  int _generation = 0;
  bool _disposed = false;

  // The card the row has settled on (null until it has).
  int? _index;
  int? _endedIndex;
  final Set<int> _withoutTrailer = <int>{};

  // The gates.
  bool _enabled = true;
  bool _settled = true;
  bool _dragging = false;
  double _visible = 1;
  bool _foreground = true;
  bool _routeCurrent = true;
  bool _tabVisible = true;

  KFeaturedTrailerPhase get phase => _phase;

  /// The card whose video layer exists ([phase] showing or leaving), or null.
  int? get videoIndex =>
      _phase == KFeaturedTrailerPhase.showing || _phase == KFeaturedTrailerPhase.leaving ? _playerIndex : null;

  /// The player whose view the card at [videoIndex] shows.
  KTrailerPlayer? get player => videoIndex == null ? null : _player;

  /// The card the row is settled on.
  int? get activeIndex => _index;

  /// Whether the trailer is muted: the session's choice, shared with the
  /// detail hero ([KDetailTrailerController.sessionMuted]); muted on launch.
  bool get muted => KDetailTrailerController.sessionMuted;

  /// Whether a player exists right now (tests: never more than one).
  /// Whether the setting (and motion) allow a trailer at all.
  bool get enabled => _enabled;

  bool get hasPlayer => _player != null;

  void toggleMute() => setMuted(!muted);

  void setMuted(bool value) {
    if (muted == value) return;
    KDetailTrailerController.sessionMuted = value;
    final player = _player;
    if (player != null && _phase != KFeaturedTrailerPhase.leaving) unawaited(_quietly(player.setVolume(value ? 0 : 1)));
    _notify();
  }

  // ---------------------------------------------------------------- gates ---

  /// The [SettingsService.trailerAutoplay] preference (and reduced motion)
  /// allows a trailer at all.
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    _sync();
  }

  /// The row is at rest on card [index] (its scroll ended). Starts the delay
  /// for that card's trailer.
  void settleOn(int index) {
    final changed = _index != index;
    _settled = true;
    _dragging = false;
    _index = index;
    if (changed) _endedIndex = null;
    _sync();
  }

  /// The row began to move: dragged by a finger ([drag]) or by something else.
  /// The trailer goes at once.
  void scrollStarted({required bool drag}) {
    _settled = false;
    _dragging = drag;
    _sync();
  }

  /// How much of the card is on screen vertically, 0..1.
  void setVisibleFraction(double value) {
    if (_visible == value) return;
    _visible = value;
    _sync();
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _sync();
  }

  /// False while another route covers Home.
  void setRouteCurrent(bool value) {
    if (_routeCurrent == value) return;
    _routeCurrent = value;
    _sync();
  }

  /// False while Home's tab is not the one shown.
  void setTabVisible(bool value) {
    if (_tabVisible == value) return;
    _tabVisible = value;
    _sync();
  }

  /// The cards changed (a refresh, another collection): forget what was
  /// learned about them and stop.
  void reset() {
    _withoutTrailer.clear();
    _endedIndex = null;
    _index = null;
    _stop(immediately: true);
  }

  bool get _mayRun =>
      _enabled &&
      _settled &&
      !_dragging &&
      _foreground &&
      _routeCurrent &&
      _tabVisible &&
      OverlaySheetController.openSheetCount.value == 0 &&
      _index != null &&
      _visible >= (_player == null ? startFraction : stopFraction);

  /// Brings the player in line with the gates. Safe to call any number of
  /// times, from anywhere.
  void _sync() {
    if (_disposed) return;
    if (!_mayRun) {
      // Nothing to fade out of when the screen is not drawing the row (the
      // app is in the background, another page or tab is on top): there the
      // fade would not even run.
      _stop(immediately: !_foreground || !_routeCurrent || !_tabVisible);
      return;
    }
    // The player belongs to another card than the settled one: it goes first.
    if (_player != null && _playerIndex != _index) {
      _stop();
      return;
    }
    if (_phase != KFeaturedTrailerPhase.idle) return;
    final index = _index!;
    if (_endedIndex == index || _withoutTrailer.contains(index)) return;
    _arm(startDelay);
  }

  void _arm(Duration delay) {
    _startTimer?.cancel();
    _phase = KFeaturedTrailerPhase.armed;
    _startTimer = Timer(delay, _onArmed);
  }

  void _onArmed() {
    _startTimer = null;
    if (_disposed || _phase != KFeaturedTrailerPhase.armed) return;
    unawaited(_start());
  }

  Future<void> _start() async {
    final generation = ++_generation;
    final index = _index!;
    _phase = KFeaturedTrailerPhase.resolving;
    KTrailerSource? source;
    try {
      source = await resolve(index);
    } catch (_) {
      source = null;
    }
    if (_disposed || generation != _generation) return;
    if (source == null) {
      _withoutTrailer.add(index);
      _phase = KFeaturedTrailerPhase.idle;
      return;
    }

    final KTrailerPlayer player;
    try {
      // A phone has a handful of hardware decoders, and the one of the card
      // just left may still be waiting for a quiet moment to be freed: it
      // goes now, so the row never has two.
      KTrailerRelease.flush();
      player = playerFactory(source);
    } catch (_) {
      _giveUp(index);
      return;
    }
    _player = player;
    _playerIndex = index;
    _phase = KFeaturedTrailerPhase.preparing;
    _timeout = Timer(prepareTimeout, () => _giveUp(index));
    try {
      await player.prepare();
      if (_disposed || generation != _generation) return;
      await player.setVolume(muted ? 0 : 1);
      if (_disposed || generation != _generation) return;
      player.playback.addListener(_onPlayback);
      await player.play();
    } catch (_) {
      if (!_disposed && generation == _generation) _giveUp(index);
      return;
    }
  }

  void _onPlayback() {
    final player = _player;
    if (_disposed || player == null) return;
    final playback = player.playback.value;
    if (playback.failed) {
      _giveUp(_playerIndex);
      return;
    }
    switch (_phase) {
      case KFeaturedTrailerPhase.preparing:
        if (playback.playing && !playback.size.isEmpty && playback.position >= firstFrameProof) _reveal();
      case KFeaturedTrailerPhase.showing:
        if (playback.ended) _end();
      case KFeaturedTrailerPhase.idle ||
          KFeaturedTrailerPhase.armed ||
          KFeaturedTrailerPhase.resolving ||
          KFeaturedTrailerPhase.leaving:
        break;
    }
  }

  /// The video has drawn: cross-fade to it.
  void _reveal() {
    _timeout?.cancel();
    _timeout = null;
    _phase = KFeaturedTrailerPhase.showing;
    _notify();
    unawaited(_fade.forward(from: 0));
  }

  /// The trailer played out: back to the artwork, and nothing starts again on
  /// this card until the row has been somewhere else.
  void _end() {
    _endedIndex = _playerIndex;
    _leave();
  }

  /// Anything went wrong: the card keeps its picture and nothing is retried.
  void _giveUp(int? index) {
    if (index != null) _withoutTrailer.add(index);
    _stop(immediately: true);
  }

  /// Ends whatever is running: a timer or a request just stops, a video that
  /// is on screen fades out first (and is silenced at once), a player that
  /// never showed is freed right away.
  void _stop({bool immediately = false}) {
    switch (_phase) {
      case KFeaturedTrailerPhase.idle:
        _cancelPending();
        return;
      case KFeaturedTrailerPhase.armed || KFeaturedTrailerPhase.resolving:
        _cancelPending();
        _phase = KFeaturedTrailerPhase.idle;
      case KFeaturedTrailerPhase.preparing:
        _release();
      case KFeaturedTrailerPhase.showing:
        if (immediately) {
          _release();
        } else {
          _leave();
        }
      case KFeaturedTrailerPhase.leaving:
        if (immediately) _release();
    }
  }

  void _cancelPending() {
    _startTimer?.cancel();
    _startTimer = null;
    _timeout?.cancel();
    _timeout = null;
    _generation++;
  }

  /// Fades the video out; [_onFadeStatus] frees the player when it is gone.
  void _leave() {
    final player = _player;
    if (player != null) unawaited(_quietly(player.setVolume(0)));
    _phase = KFeaturedTrailerPhase.leaving;
    _notify();
    unawaited(_fade.reverse());
  }

  void _onFadeStatus(AnimationStatus status) {
    if (_disposed) return;
    if (status == AnimationStatus.dismissed && _phase == KFeaturedTrailerPhase.leaving) _release();
  }

  /// Drops the video from the tree at once and frees the player.
  void _release() {
    _cancelPending();
    final player = _player;
    _player = null;
    _playerIndex = null;
    final wasVisible = _phase == KFeaturedTrailerPhase.showing || _phase == KFeaturedTrailerPhase.leaving;
    _phase = KFeaturedTrailerPhase.idle;
    if (player != null) {
      player.playback.removeListener(_onPlayback);
      _free(player);
    }
    if (wasVisible) {
      _fade.stop();
      _fade.value = 0;
      _notify();
    }
    // A gate may have come back while the player was going.
    if (!_disposed && _mayRun) _sync();
  }

  /// Freeing a native player is a synchronous call on the thread that draws
  /// the frames: while the row or the page is moving, it waits for rest.
  void _free(KTrailerPlayer player) {
    if (_dragging || !_settled) {
      KTrailerRelease.whenQuiet(player);
    } else {
      KTrailerRelease.now(player);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    OverlaySheetController.openSheetCount.removeListener(_sync);
    _cancelPending();
    final player = _player;
    _player = null;
    _playerIndex = null;
    if (player != null) {
      player.playback.removeListener(_onPlayback);
      // The row goes away with its page (or a page covered it): not a frame
      // to free a decoder in when anything still moves.
      if (_dragging || !_settled || !_routeCurrent) {
        KTrailerRelease.whenQuiet(player);
      } else {
        KTrailerRelease.now(player);
      }
    }
    _fade.dispose();
    super.dispose();
  }
}

Future<void> _quietly(Future<void> future) async {
  try {
    await future;
  } catch (_) {
    // A preview never reports its failures: the card keeps its picture.
  }
}
