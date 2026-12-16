import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../services/device_performance.dart';

/// Apple-style motion vocabulary. Prefer springs over fixed-duration tweens;
/// everything must be interruptible (start the next spring from the current
/// value and velocity instead of waiting for the previous one to finish).
class KMotion {
  KMotion._();

  /// Default UI spring: quick start, settles without visible bounce.
  static final SpringDescription smooth = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 420),
    bounce: 0.0,
  );

  /// Snappy spring for small elements (pills, toggles, press release).
  static final SpringDescription snappy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 300),
    bounce: 0.12,
  );

  /// Light bounce for things that land (card returning to its slot, sheets).
  static final SpringDescription bouncy = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 500),
    bounce: 0.22,
  );

  /// Curve approximations for places that need a Curve (AnimatedFoo widgets).
  static const Curve easeOut = Cubic(0.2, 0.9, 0.25, 1.0);
  static const Curve springOut = Cubic(0.3, 1.25, 0.5, 1.0); // slight overshoot
  static const Curve standard = Curves.easeOutCubic;

  static const Duration fast = Duration(milliseconds: 180);
  static const Duration normal = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 480);

  /// True when the OS asks for reduced motion or the user forces the "reduced"
  /// visual-effects setting. Replace movement with plain fades then. The
  /// RAM-based auto tier does NOT reduce movement (a low-RAM stick animates a
  /// translate/fade fine); use [lite] for heavy GPU/memory effects.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true || DevicePerformance.isMotionReduced;

  /// True when heavy effects (backdrop blur, trailer video, animated poster
  /// walls) must stay off: reduced motion, or the reduced performance tier
  /// (forced or low-end hardware). Cost gate, not a movement gate.
  static bool lite(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true || DevicePerformance.isReduced;

  static Duration d(BuildContext context, Duration full) => reduced(context) ? Duration.zero : full;

  /// Scrolls [controller] to [offset] over [duration]. A zero duration (the
  /// reduced tier of [d]) jumps instead: ScrollPosition.animateTo needs a
  /// positive duration and otherwise leaves the page where it was.
  static Future<void> scrollTo(
    ScrollController controller,
    double offset, {
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
  }) {
    if (duration <= Duration.zero) {
      controller.jumpTo(offset);
      return Future<void>.value();
    }
    return controller.animateTo(offset, duration: duration, curve: curve);
  }

  /// [scrollTo] for a [PageView]: a zero duration jumps to [page].
  static Future<void> toPage(
    PageController controller,
    int page, {
    required Duration duration,
    Curve curve = Curves.easeInOut,
  }) {
    if (duration <= Duration.zero) {
      controller.jumpToPage(page);
      return Future<void>.value();
    }
    return controller.animateToPage(page, duration: duration, curve: curve);
  }

  /// Drive [controller] to [target] with [spring], keeping current velocity.
  ///
  /// [tolerance] ends the spring once it is that close (and that slow): a
  /// critically damped spring spends its last few hundred milliseconds moving
  /// by fractions of a pixel, each of them a full frame of work.
  static TickerFuture animateTo(
    AnimationController controller,
    double target, {
    SpringDescription? spring,
    double velocity = 0,
    Tolerance tolerance = Tolerance.defaultTolerance,
  }) {
    final sim = SpringSimulation(spring ?? smooth, controller.value, target, velocity, tolerance: tolerance);
    return controller.animateWith(sim);
  }
}
