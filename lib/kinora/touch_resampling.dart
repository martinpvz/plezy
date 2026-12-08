import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../utils/platform_detector.dart';

/// Touch resampling for high refresh rate Android phones.
///
/// Android hands Flutter a touch move when the panel has one, every 8-12 ms on
/// a 120 Hz phone and at no fixed phase of the display's vsync. A frame is
/// only produced for a move, so a vsync that falls between two moves draws
/// nothing: a dragged list stands still for 16 ms, then covers two frames of
/// finger travel at once. Measured on a Galaxy S25 Ultra: 6.3% of frames
/// skipped with the finger down against 3.3% in a fling, with builds at
/// 2.5 ms. The frames are cheap; they are simply not asked for.
///
/// With [GestureBinding.resamplingEnabled] the framework queues touch events
/// and, once per frame, dispatches a move at the position the finger had at
/// `frame time + samplingOffset`, interpolated between the two real events
/// around that time. As long as the finger moved there is a move for every
/// frame, and each covers exactly one frame of travel.
///
/// The price is latency, which is what [offsetFor] keeps small. The sampler
/// never extrapolates (`PointerEventResampler._positionAt` holds the last
/// event's position once the sample time is past it), so the sample time has
/// to be old enough to still have an event after it. It is taken right after
/// a frame (`_Resampler.sample` runs from a post-frame callback and reads
/// `currentSystemFrameTimeStamp`), when the newest event can be one input
/// interval old plus its delivery time: the framework's default of -38 ms is
/// two 60 Hz frames plus margin, far more than a 120 Hz panel needs. One and
/// a half display frames (-12.5 ms at 120 Hz) covers a 12 ms gap between
/// events with the sample taken ~3 ms into the frame; when a gap is longer
/// the frame still gets a move, only a shorter one.
///
/// Costs to know about:
///  * a drag follows the finger about 12 ms later than without resampling;
///  * a touch down is dispatched once the sample time reaches it, and while
///    nothing is animating the sample time advances on a 16.7 ms timer
///    (`_samplingInterval`), so press feedback on an idle screen starts
///    17-33 ms later. Up events are dispatched early (anything before the
///    next sample time), so a tap's action is not held back by more than a
///    frame.
///
/// Only touch is resampled (`_Resampler.addOrDispatch` passes mouse, stylus
/// and trackpad events straight through), and D-pad input is not a pointer
/// at all, so TV and desktop paths are not involved; the feature is still
/// kept to Android handhelds whose display runs at 90 Hz or more, where the
/// input and display rates are what make frames go missing.
///
/// Build with `--dart-define=KINORA_TOUCH_RESAMPLING=false` to leave it off.
abstract final class KTouchResampling {
  static const bool _allowed = bool.fromEnvironment('KINORA_TOUCH_RESAMPLING', defaultValue: true);

  /// Below this the display is slow enough for every vsync to have its move.
  static const double minRefreshRate = 90;

  /// The sampling offset for a display at [refreshRate] Hz: one and a half
  /// frames into the past. Null when the display should not be resampled.
  static Duration? offsetFor(double refreshRate) {
    if (!refreshRate.isFinite || refreshRate < minRefreshRate) return null;
    return Duration(microseconds: -(1.5e6 / refreshRate).round());
  }

  static _DisplayObserver? _observer;

  /// Turns resampling on for the display the app is on, and keeps following
  /// it: the display is not always known at startup, and a phone can drop to
  /// 60 Hz (battery saver) or return to 120 Hz while the app runs.
  static void install(WidgetsBinding binding) {
    if (!_allowed || kIsWeb || !Platform.isAndroid || _observer != null) return;
    binding.addObserver(_observer = _DisplayObserver(binding));
    apply(binding);
  }

  /// Sets [GestureBinding.resamplingEnabled] and its offset from the fastest
  /// display a view of [binding] is on.
  @visibleForTesting
  static void apply(GestureBinding binding, {bool? isTv}) {
    var refreshRate = 0.0;
    for (final view in binding.platformDispatcher.views) {
      try {
        final rate = view.display.refreshRate;
        if (rate > refreshRate) refreshRate = rate;
      } on Object {
        // The engine has not told us about this view's display yet.
      }
    }
    final offset = (isTv ?? PlatformDetector.isTVDevice()) ? null : offsetFor(refreshRate);
    if (offset == null) {
      binding.resamplingEnabled = false;
      return;
    }
    binding
      ..samplingOffset = offset
      ..resamplingEnabled = true;
  }
}

class _DisplayObserver with WidgetsBindingObserver {
  _DisplayObserver(this._binding);

  final WidgetsBinding _binding;

  @override
  void didChangeMetrics() => KTouchResampling.apply(_binding);
}
