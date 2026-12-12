import 'package:flutter/widgets.dart';

import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';

/// THE test for "use the Kinora phone design": a touch handheld (Android or
/// iOS, never TV, desktop or a car head unit), phone or tablet alike. Tablets
/// and unfolded foldables get the same design, effects and components as the
/// phone, tuned with the [KTablet] tokens (see [kinoraTablet]). Every screen
/// and the shell ask this one function, so a device never mixes Kinora and
/// Plezy layouts.
///
/// Independent of size and orientation, so rotating or folding a device never
/// swaps layouts (no lost scroll position, no flip-flop).
bool kinoraPhoneLayout(BuildContext context) {
  final override = debugKinoraPhoneLayoutOverride;
  if (override != null) return override;
  return PlatformDetector.isMobile(context) && !PlatformDetector.isAutomotive();
}

/// Test-only override for [kinoraPhoneLayout]: lets tests on a desktop host
/// force the phone layout (`true`) or Plezy's layout (`false`) at any size.
@visibleForTesting
bool? debugKinoraPhoneLayoutOverride;

/// Whether the Kinora phone layout applies on a tablet-sized window: shortest
/// side of at least [ScreenBreakpoints.mobile] (iPad, Android tablets,
/// unfolded foldables). Phones are never a tablet, so code behind this check
/// leaves phones pixel-identical. The shortest side does not change on
/// rotation, so the answer is stable.
bool kinoraTablet(BuildContext context) =>
    kinoraPhoneLayout(context) && MediaQuery.sizeOf(context).shortestSide >= ScreenBreakpoints.mobile;

/// [kinoraTablet] held landscape (width greater than height).
bool kinoraTabletLandscape(BuildContext context) =>
    kinoraTablet(context) && MediaQuery.orientationOf(context) == Orientation.landscape;

/// Tablet tuning tokens for the Kinora phone design. Phones never read these:
/// always guard with [kinoraTablet].
class KTablet {
  KTablet._();

  /// Scale applied to poster / card sizes on tablets.
  static const double cardScale = 1.25;

  /// Widest column for settings-like and form content, centred on the screen.
  static const double contentMaxWidth = 680;

  /// Widest tab capsule of the shell's bottom bar; the capsule and the Search
  /// circle beside it are centred as a pair.
  static const double tabBarMaxWidth = 520;

  /// Widest bottom sheet (the same cap every Kinora sheet gets on a wide
  /// viewport).
  static const double sheetMaxWidth = 700;

  /// Widest row of action buttons (Play, Add…) on the detail page.
  static const double actionRowMaxWidth = 520;

  /// Widest Search field.
  static const double searchFieldMaxWidth = 560;
}
