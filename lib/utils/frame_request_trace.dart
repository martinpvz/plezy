import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Profile builds only: records who asks for a frame while nothing animates.
///
/// A device trace shows frames presented at a steady few per second on
/// screens where nothing moves, with both threads idle: something calls
/// `setState` (or marks a render object dirty) from a timer or a stream. The
/// trace cannot say what. This adds one `FrameRequest` instant event to the
/// timeline for each frame requested while no ticker is running, with the top
/// of the Dart stack that asked for it, so the next trace names the caller.
///
/// Frames requested while a ticker runs (animations, scrolling) are not
/// recorded, so the cost stays off the frames being measured. Debug and
/// release builds are untouched.
mixin FrameRequestTrace on SchedulerBinding {
  static const int _frames = 12;

  @override
  void scheduleFrame() {
    if (kProfileMode && !hasScheduledFrame && transientCallbackCount == 0) {
      final lines = StackTrace.current.toString().split('\n');
      // Skip this method and the binding's own plumbing.
      final callers = lines.skip(1).take(_frames).join('\n');
      developer.Timeline.instantSync('FrameRequest', arguments: <String, Object?>{'by': callers});
    }
    super.scheduleFrame();
  }
}
