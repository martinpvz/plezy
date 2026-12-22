import 'dart:async';

import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';

/// Watches a server stream that has been waiting for data for a while and
/// tells when its server answers again after having been unreachable.
///
/// While playing, the only request to the server is the timeline report, which
/// never marks the server offline, so a server that restarts mid-film gives the
/// app nothing to follow: the stream sits on ffmpeg's reconnect waits, which
/// grow to minutes. After [stallDelay] of buffering this probes the server's
/// health, repeating with [backoff] (the last step repeats) while the stall
/// lasts. [onServerBack] fires only on an unreachable → online change: a slow
/// buffer on a server that always answers never reloads anything.
///
/// [serverUnreachable] is true from the first failed probe until the stall
/// ends; the player reads it to queue the last position when it exits.
class StallRecoveryMonitor {
  StallRecoveryMonitor({
    required this._checkHealth,
    required this._onServerBack,
    this.onUnreachableChanged,
    this.stallDelay = const Duration(seconds: 5),
    this.backoff = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
  });

  final Future<HealthStatus> Function() _checkHealth;
  final Future<void> Function() _onServerBack;

  /// Called when [serverUnreachable] changes while the monitor lives (not on
  /// [dispose]), so an owner can keep the flag past the monitor's teardown.
  final void Function(bool unreachable)? onUnreachableChanged;
  final Duration stallDelay;
  final List<Duration> backoff;

  Timer? _timer;
  int _generation = 0;
  bool _stalled = false;
  bool _unreachable = false;
  bool _disposed = false;

  /// A probe of this stall found the server not answering and none has seen it
  /// answer since.
  bool get serverUnreachable => _unreachable;

  /// The player's buffering state changed.
  void onBuffering(bool isBuffering) {
    if (_disposed) return;
    if (!isBuffering) {
      _end();
      return;
    }
    if (_stalled) return;
    _stalled = true;
    final generation = ++_generation;
    _timer = Timer(stallDelay, () => unawaited(_probe(generation, 0)));
  }

  void _setUnreachable(bool value) {
    if (_unreachable == value) return;
    _unreachable = value;
    if (!_disposed) onUnreachableChanged?.call(value);
  }

  void _end() {
    _stalled = false;
    _setUnreachable(false);
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _probe(int generation, int step) async {
    HealthStatus health;
    try {
      health = await _checkHealth();
    } catch (_) {
      health = HealthStatus.offline;
    }
    if (_disposed || generation != _generation) return;

    if (health == HealthStatus.offline) {
      if (!_unreachable) appLogger.i('Stalled stream: its server does not answer');
      _setUnreachable(true);
    } else if (health == HealthStatus.online && _unreachable) {
      _setUnreachable(false);
      appLogger.i('Stalled stream: its server answers again');
      try {
        await _onServerBack();
      } catch (error, stackTrace) {
        appLogger.w('Stalled stream recovery failed', error: error, stackTrace: stackTrace);
      }
      if (_disposed || generation != _generation) return;
    }

    final delay = backoff.isEmpty ? stallDelay : backoff[step < backoff.length ? step : backoff.length - 1];
    _timer = Timer(delay, () => unawaited(_probe(generation, step + 1)));
  }

  void dispose() {
    _disposed = true;
    _end();
  }
}
