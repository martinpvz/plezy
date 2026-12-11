import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/theme_audio_source.dart';
import '../../utils/app_logger.dart';
import 'theme_music_player.dart';

/// What a page asks the [ThemeMusicController] to play.
@immutable
class ThemeMusicDemand {
  const ThemeMusicDemand({required this.key, required this.resolve});

  /// Identifies the item whose theme this is; the same key is the same tune.
  final String key;

  /// Asks the server for the theme (null: it has none). Called once the page
  /// has been at rest for the start delay, never before.
  final Future<ThemeAudioSource?> Function() resolve;
}

enum ThemeMusicPhase {
  /// Nothing exists: no timer, no player.
  idle,

  /// Waiting out the start delay.
  armed,

  /// Asking the server for the theme.
  resolving,

  /// The player exists and is opening the stream.
  preparing,

  fadingIn,
  playing,
}

/// The one owner of series theme music for the whole app: a single player at
/// most plays at any time, whichever page asks.
///
/// A page calls [setDemand] with its item's theme while it is eligible (a
/// show or season page, at rest, on top, app in the foreground, ...) and with
/// null as soon as it is not. After [startDelay] the controller resolves the
/// theme, creates the player (never before a theme exists), fades it in to
/// [volume] and lets it play once to the end. Every way out fades it out over
/// [fadeOutDuration] and disposes the player.
class ThemeMusicController {
  ThemeMusicController({
    ThemeMusicPlayerFactory? playerFactory,
    this.startDelay = const Duration(milliseconds: 800),
    this.fadeInDuration = const Duration(milliseconds: 1500),
    this.fadeOutDuration = const Duration(milliseconds: 600),
    this.volume = 0.35,
    this.prepareTimeout = const Duration(seconds: 10),
  }) : _factory = playerFactory ?? VideoPlayerThemeMusicPlayer.create;

  /// The app-wide instance.
  static final ThemeMusicController instance = ThemeMusicController();

  static const Duration _fadeStep = Duration(milliseconds: 50);

  final ThemeMusicPlayerFactory _factory;
  final Duration startDelay;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final double volume;
  final Duration prepareTimeout;

  final ValueNotifier<ThemeMusicPhase> _phase = ValueNotifier<ThemeMusicPhase>(ThemeMusicPhase.idle);
  ValueListenable<ThemeMusicPhase> get phase => _phase;

  Object? _owner;
  ThemeMusicDemand? _demand;

  /// The key whose tune already ended (or failed, or has none): not asked for
  /// again while the same demand stays.
  String? _doneKey;

  bool _enabled = true;
  bool _videoPlaying = false;

  /// Bumped whenever what is in flight is abandoned.
  int _generation = 0;
  Timer? _delay;
  _Voice? _current;
  _Voice? _retiring;

  /// Whether the "Series theme music" setting allows theme music.
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    _sync();
  }

  /// Whether a player exists right now (current or fading out).
  int get livePlayers => (_current == null ? 0 : 1) + (_retiring == null ? 0 : 1);

  bool get _mayPlay => _enabled && !_videoPlaying && _demand != null;

  /// A page [owner] wants [demand] played, or (null) no longer does.
  ///
  /// Idempotent: the same key from the same owner changes nothing. A new
  /// owner takes over from the previous one (its tune fades out). With
  /// [immediate] a withdrawal stops without a fade (the app is leaving the
  /// foreground).
  void setDemand(Object owner, ThemeMusicDemand? demand, {bool immediate = false}) {
    if (demand == null) {
      if (!identical(owner, _owner)) return;
      _owner = null;
      _demand = null;
      _doneKey = null;
      _release(immediate: immediate);
      return;
    }
    if (identical(owner, _owner) && _demand?.key == demand.key) {
      _demand = demand;
      return;
    }
    // A different page or item: the old tune goes, the new one starts afresh.
    _release(immediate: immediate);
    _owner = owner;
    _demand = demand;
    _doneKey = null;
    _sync();
  }

  /// Some video began playing (the player, a trailer made audible, ...): the
  /// theme fades out and stays off until [noteVideoStopped].
  void noteVideoStarted() {
    if (_videoPlaying) return;
    _videoPlaying = true;
    _release();
  }

  void noteVideoStopped() {
    if (!_videoPlaying) return;
    _videoPlaying = false;
    _sync();
  }

  /// Stops everything now, without a fade.
  void stopNow() {
    _owner = null;
    _demand = null;
    _doneKey = null;
    _release(immediate: true);
  }

  /// Brings the machine in line with the inputs.
  void _sync() {
    if (!_mayPlay) {
      _release();
      return;
    }
    if (_phase.value != ThemeMusicPhase.idle || _doneKey == _demand!.key) return;
    _phase.value = ThemeMusicPhase.armed;
    final generation = _generation;
    _delay = Timer(startDelay, () => unawaited(_begin(generation)));
  }

  bool _stale(int generation) => generation != _generation;

  Future<void> _begin(int generation) async {
    _delay = null;
    final demand = _demand;
    if (_stale(generation) || demand == null || !_mayPlay) return;
    _phase.value = ThemeMusicPhase.resolving;
    ThemeAudioSource? source;
    try {
      source = await demand.resolve();
    } catch (e) {
      appLogger.d('Theme music unavailable', error: e);
    }
    if (_stale(generation)) return;
    if (source == null) {
      _finish(demand.key);
      return;
    }
    // Only now, with a theme in hand, does a player exist.
    final ThemeMusicPlayer player;
    try {
      player = _factory(source);
    } catch (e) {
      appLogger.d('Theme music player unavailable', error: e);
      _finish(demand.key);
      return;
    }
    final voice = _Voice(player, demand.key);
    _current = voice;
    _phase.value = ThemeMusicPhase.preparing;
    try {
      await player.prepare().timeout(prepareTimeout);
      if (_stale(generation)) return;
      await player.setVolume(0);
      if (_stale(generation)) return;
      voice.endedWatch = player.playback;
      voice.onPlayback = () => _onPlayback(generation, voice);
      voice.endedWatch!.addListener(voice.onPlayback!);
      await player.play();
    } catch (e) {
      appLogger.d('Theme music failed to start', error: e);
      if (_stale(generation)) return;
      _finish(demand.key);
      return;
    }
    if (_stale(generation)) return;
    _phase.value = ThemeMusicPhase.fadingIn;
    _fade(
      voice,
      to: volume,
      duration: fadeInDuration,
      onDone: () {
        if (_stale(generation)) return;
        _phase.value = ThemeMusicPhase.playing;
      },
    );
  }

  void _onPlayback(int generation, _Voice voice) {
    if (_stale(generation) || !identical(voice, _current)) return;
    final state = voice.player.playback.value;
    if (state.ended || state.failed) _finish(voice.key);
  }

  /// The tune ended, failed or has none: nothing plays until the demand
  /// changes.
  void _finish(String key) {
    _doneKey = key;
    _generation++;
    _delay?.cancel();
    _delay = null;
    final voice = _current;
    _current = null;
    if (voice != null) _dispose(voice);
    _phase.value = ThemeMusicPhase.idle;
  }

  /// Abandons what is in flight; a playing tune fades out (or stops at once).
  void _release({bool immediate = false}) {
    _generation++;
    _delay?.cancel();
    _delay = null;
    final voice = _current;
    _current = null;
    _phase.value = ThemeMusicPhase.idle;
    if (immediate) {
      final old = _retiring;
      _retiring = null;
      if (old != null) _dispose(old);
    }
    if (voice == null) return;
    // Not heard yet (still opening, or silent at the start of its fade-in):
    // nothing to fade, so it goes at once instead of ticking a fade on a
    // player that may not even be initialised.
    if (immediate || voice.level <= 0) {
      _dispose(voice);
      return;
    }
    // Two tunes never overlap: one already fading out goes now.
    final old = _retiring;
    if (old != null) _dispose(old);
    _retiring = voice;
    _fade(
      voice,
      to: 0,
      duration: fadeOutDuration,
      onDone: () {
        if (identical(_retiring, voice)) _retiring = null;
        _dispose(voice);
      },
    );
  }

  void _fade(_Voice voice, {required double to, required Duration duration, required VoidCallback onDone}) {
    voice.fade?.cancel();
    final from = voice.level;
    final steps = (duration.inMilliseconds / _fadeStep.inMilliseconds).ceil().clamp(1, 1000);
    var step = 0;
    voice.fade = Timer.periodic(_fadeStep, (timer) {
      step++;
      final t = step / steps;
      voice.level = from + (to - from) * t.clamp(0.0, 1.0);
      unawaited(_quietly(voice.player.setVolume(voice.level)));
      if (step >= steps) {
        timer.cancel();
        voice.fade = null;
        onDone();
      }
    });
  }

  void _dispose(_Voice voice) {
    if (voice.disposed) return;
    voice.disposed = true;
    voice.fade?.cancel();
    voice.fade = null;
    final onPlayback = voice.onPlayback;
    if (onPlayback != null) voice.endedWatch?.removeListener(onPlayback);
    voice.onPlayback = null;
    if (identical(_retiring, voice)) _retiring = null;
    unawaited(_quietly(voice.player.dispose()));
  }
}

class _Voice {
  _Voice(this.player, this.key);

  final ThemeMusicPlayer player;
  final String key;
  ValueListenable<ThemeMusicPlayback>? endedWatch;
  VoidCallback? onPlayback;
  Timer? fade;
  double level = 0;
  bool disposed = false;
}

Future<void> _quietly(Future<void> future) async {
  try {
    await future;
  } catch (_) {
    // Background music never reports its failures.
  }
}
