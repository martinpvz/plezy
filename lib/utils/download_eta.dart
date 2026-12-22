import 'dart:math' as math;

import '../models/download_models.dart';

/// Smoothed transfer speed per running download.
///
/// The speed a download reports jumps around from one event to the next, so
/// "time left" built from the last sample would change every second. This keeps
/// an exponential moving average (time constant [timeConstant]) and calls the
/// speed *steady* only after [minSamples] samples spread over [steadyAfter]:
/// until then [speed] is null and the UI shows no estimate.
///
/// Pure Dart: the caller passes the clock, so tests drive it without timers.
class DownloadSpeedTracker {
  DownloadSpeedTracker({
    this.timeConstant = const Duration(seconds: 10),
    this.steadyAfter = const Duration(seconds: 5),
    this.minSamples = 4,
    this.minSampleGap = const Duration(milliseconds: 250),
  });

  final Duration timeConstant;
  final Duration steadyAfter;
  final int minSamples;

  /// Events closer than this to the last accepted one are ignored: a burst of
  /// events would otherwise count as many samples of the same instant.
  final Duration minSampleGap;

  final Map<String, _SpeedState> _states = {};

  /// Feeds one progress event. Anything that is not [DownloadStatus.downloading]
  /// drops the key's history: a resumed download starts from scratch.
  void record(
    String key, {
    required DownloadStatus status,
    required int downloadedBytes,
    double reportedSpeed = 0,
    required DateTime now,
  }) {
    if (status != DownloadStatus.downloading) {
      _states.remove(key);
      return;
    }
    final state = _states[key];
    if (state == null || downloadedBytes < state.lastBytes) {
      // First sight, or the counter went back (a restart): no baseline yet.
      _states[key] = _SpeedState(now, downloadedBytes);
      return;
    }
    final gap = now.difference(state.lastAt);
    if (gap < minSampleGap) return;
    final seconds = gap.inMicroseconds / Duration.microsecondsPerSecond;
    final measured = reportedSpeed > 0 ? reportedSpeed : (downloadedBytes - state.lastBytes) / seconds;
    state
      ..lastAt = now
      ..lastBytes = downloadedBytes;
    if (state.average == null) {
      state.average = measured;
    } else {
      final alpha = 1 - math.exp(-gap.inMicroseconds / timeConstant.inMicroseconds);
      state.average = state.average! + alpha * (measured - state.average!);
    }
    state.samples++;
    state.steady = state.samples >= minSamples && now.difference(state.firstAt) >= steadyAfter && state.average! > 0;
  }

  /// Smoothed bytes per second, or null until the speed is steady.
  double? speed(String key) {
    final state = _states[key];
    return state != null && state.steady ? state.average : null;
  }

  void forget(String key) => _states.remove(key);

  void clear() => _states.clear();
}

class _SpeedState {
  _SpeedState(this.firstAt, this.lastBytes) : lastAt = firstAt;

  final DateTime firstAt;
  DateTime lastAt;
  int lastBytes;
  double? average;
  int samples = 0;
  bool steady = false;
}

/// Turns the raw time left into the one a person reads: whole minutes (five
/// minute steps from an hour up) that count down on their own and rise only
/// when the estimate is clearly worse, so the text never flickers.
class TimeLeftStabilizer {
  Duration? _shown;

  Duration? get shown => _shown;

  /// [raw] null (no steady speed, nothing left) clears the estimate.
  Duration? update(Duration? raw) {
    if (raw == null) return _shown = null;
    final quantized = quantize(raw);
    final current = _shown;
    if (current == null || quantized <= current) return _shown = quantized;
    final slack = math.max(1, (current.inMinutes * 0.25).ceil());
    if (quantized.inMinutes > current.inMinutes + slack) return _shown = quantized;
    return current;
  }

  void reset() => _shown = null;

  /// Whole minutes, at least one; five minute steps from an hour up.
  static Duration quantize(Duration raw) {
    var minutes = (raw.inSeconds / 60).ceil();
    if (minutes < 1) minutes = 1;
    if (minutes >= 60) minutes = ((minutes + 4) ~/ 5) * 5;
    return Duration(minutes: minutes);
  }
}
