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

  /// The video is fading out; the player is freed once it has (or parked,
  /// when a gate closed rather than the card changing).
  leaving,

  /// A gate is closed (a sheet, a drag, another page, the background, ...):
  /// the player exists, paused and hidden, and comes back when the gates
  /// open, without a new decoder. It is freed after
  /// [KFeaturedTrailerController.hiddenRelease].
  parked,
}

/// The one trailer of the Home "featured collection" row.
///
/// The row has many cards and at most one player, which belongs to the card
/// the row has settled on. `video_player` cannot change a controller's source,
/// so a new player is made for each card that is settled on (never for one
/// that merely passes during a swipe: see [startDelay]) and the old one is
/// freed at that moment. Gates (a drag, a sheet, the row mostly off screen, a
/// page over Home, the app in the background, a hidden tab) only *park* the
/// player (pause + hide) and it resumes with them; it is freed only when
/// another card is settled on, the setting turns off, the cards change, or
/// the gate stays closed for [hiddenRelease]. Cards only read this; their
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
    this.hiddenRelease = defaultHiddenRelease,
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

  /// How long a parked player is kept before its decoder is freed.
  final Duration hiddenRelease;

  static const Duration defaultHiddenRelease = Duration(seconds: 30);
  static const Duration defaultStartDelay = Duration(milliseconds: 300);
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
  Timer? _hiddenTimer;
  bool _prepared = false;
  bool _proven = false;
  bool _parkAfterLeave = false;
  double _volume = 1; // what the player was last told (video_player starts at 1)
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
    if (player != null && (_phase == KFeaturedTrailerPhase.showing || _phase == KFeaturedTrailerPhase.preparing)) {
      unawaited(_applyVolume(player));
    }
    _notify();
  }

  // ---------------------------------------------------------------- gates ---

  /// The [SettingsService.trailerAutoplay] preference (and reduced motion)
  /// allows a trailer at all.
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    // Turned off: nothing is kept warm for it.
    if (!value) _stop();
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

  /// Tells [player] the volume the mute choice wants, if it differs from what
  /// it was last told.
  Future<void> _applyVolume(KTrailerPlayer player) async {
    final wanted = muted ? 0.0 : 1.0;
    if (_volume == wanted) return;
    _volume = wanted;
    await _quietly(player.setVolume(wanted));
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
      // The app in the background or another page over Home (the detail
      // page with its own trailer, the full-screen player): a second
      // hardware decoder must not stay alive behind it, and the park timer
      // would free this one mid-playback anyway. Released at once (nothing
      // to fade out of: the fade would not even run).
      if (!_foreground || !_routeCurrent) {
        _stop(immediately: true);
        return;
      }
      // Short in-Home pauses (drag, scroll, row off screen, a sheet, the
      // tab hidden) only park, and resume with the same player.
      _park(immediately: !_tabVisible);
      return;
    }
    // The player belongs to another card than the settled one: it goes first.
    if (_player != null && _playerIndex != _index) {
      _stop();
      return;
    }
    if (_phase == KFeaturedTrailerPhase.parked) {
      _resume();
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
    _prepared = false;
    _proven = false;
    _volume = 1;
    _phase = KFeaturedTrailerPhase.preparing;
    _timeout = Timer(prepareTimeout, () => _giveUp(index));
    try {
      // One platform call at a time: each of these blocks the UI thread, so
      // they never share a frame.
      await player.prepare();
      if (_disposed || generation != _generation) return;
      _prepared = true;
      // Parked while opening: [_resume] carries on from here.
      if (_phase == KFeaturedTrailerPhase.parked) return;
      await _begin(player, generation);
    } catch (_) {
      if (!_disposed && generation == _generation) _giveUp(index);
      return;
    }
  }

  /// Volume (only when it is not what the player has), then play.
  Future<void> _begin(KTrailerPlayer player, int generation) async {
    bool stale() =>
        _disposed || generation != _generation || _player != player || _phase == KFeaturedTrailerPhase.parked;
    await _applyVolume(player);
    if (stale()) return;
    player.playback.removeListener(_onPlayback);
    player.playback.addListener(_onPlayback);
    await player.play();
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
          KFeaturedTrailerPhase.leaving ||
          KFeaturedTrailerPhase.parked:
        break;
    }
  }

  /// The video has drawn: cross-fade to it.
  void _reveal() {
    _timeout?.cancel();
    _timeout = null;
    _proven = true;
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

  /// A gate closed: a timer or a request just stops; a player is paused and
  /// hidden (fading out first when it is on screen) and kept for
  /// [hiddenRelease] instead of being freed.
  void _park({required bool immediately}) {
    final player = _player;
    switch (_phase) {
      case KFeaturedTrailerPhase.idle:
        _cancelPending();
      case KFeaturedTrailerPhase.parked:
        break;
      case KFeaturedTrailerPhase.armed || KFeaturedTrailerPhase.resolving:
        _cancelPending();
        _phase = KFeaturedTrailerPhase.idle;
      case KFeaturedTrailerPhase.preparing:
        _timeout?.cancel();
        _timeout = null;
        if (_prepared && player != null) unawaited(_quietly(player.pause()));
        _enterParked();
      case KFeaturedTrailerPhase.showing:
        if (immediately) {
          if (player != null) unawaited(_quietly(player.pause()));
          _fade.stop();
          _fade.value = 0;
          _enterParked();
        } else {
          _leave(park: true);
        }
      case KFeaturedTrailerPhase.leaving:
        if (immediately) {
          if (_parkAfterLeave) {
            _fade.stop();
            _fade.value = 0;
            _enterParked();
          } else {
            _release();
          }
        }
    }
  }

  void _enterParked() {
    _parkAfterLeave = false;
    _phase = KFeaturedTrailerPhase.parked;
    _hiddenTimer?.cancel();
    _hiddenTimer = Timer(hiddenRelease, () {
      _hiddenTimer = null;
      if (!_disposed && _phase == KFeaturedTrailerPhase.parked) _release();
    });
    _notify();
  }

  /// The gates opened on the parked player's own card: it plays on, with no
  /// new decoder.
  void _resume() {
    final player = _player;
    if (player == null) return;
    _hiddenTimer?.cancel();
    _hiddenTimer = null;
    final generation = _generation;
    final playback = player.playback.value;
    if (playback.failed || playback.ended) {
      // It broke (or played out) while parked: nothing to show; start over.
      if (playback.failed && _playerIndex != null) _withoutTrailer.add(_playerIndex!);
      if (playback.ended) _endedIndex = _playerIndex;
      _release();
      return;
    }
    if (_prepared && _proven) {
      _phase = KFeaturedTrailerPhase.showing;
      _notify();
      unawaited(_fade.forward(from: 0));
    } else {
      _phase = KFeaturedTrailerPhase.preparing;
      _timeout = Timer(prepareTimeout, () => _giveUp(_playerIndex));
    }
    // Still opening: [_start] plays when it gets there.
    if (_prepared) unawaited(_quietly(_begin(player, generation)));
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
      case KFeaturedTrailerPhase.parked:
        _release();
    }
  }

  void _cancelPending() {
    _hiddenTimer?.cancel();
    _hiddenTimer = null;
    _startTimer?.cancel();
    _startTimer = null;
    _timeout?.cancel();
    _timeout = null;
    _generation++;
  }

  /// Fades the video out (silenced at once by pausing it); [_onFadeStatus]
  /// frees the player when it is gone, or parks it when [park].
  void _leave({bool park = false}) {
    final player = _player;
    if (player != null) unawaited(_quietly(player.pause()));
    _parkAfterLeave = park;
    _phase = KFeaturedTrailerPhase.leaving;
    _notify();
    unawaited(_fade.reverse());
  }

  void _onFadeStatus(AnimationStatus status) {
    if (_disposed) return;
    if (status == AnimationStatus.dismissed && _phase == KFeaturedTrailerPhase.leaving) {
      if (_parkAfterLeave) {
        _enterParked();
        // The row may have settled on another card (or opened up) meanwhile.
        if (_mayRun) _sync();
      } else {
        _release();
      }
    }
  }

  /// Drops the video from the tree at once and frees the player.
  void _release() {
    _cancelPending();
    final player = _player;
    _player = null;
    _playerIndex = null;
    final wasVisible = _phase == KFeaturedTrailerPhase.showing || _phase == KFeaturedTrailerPhase.leaving;
    _phase = KFeaturedTrailerPhase.idle;
    _prepared = false;
    _proven = false;
    _parkAfterLeave = false;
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
