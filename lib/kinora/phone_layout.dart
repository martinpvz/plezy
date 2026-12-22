import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';

/// THE test for "use the Kinora phone design": a touch handheld (Android or
/// iOS, never TV or a car head unit), phone or tablet alike, and the desktop
/// app ([kinoraDesktop]), which wears the tablet design with a glass sidebar. Tablets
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
  if (kinoraDesktop(context)) return true;
  return PlatformDetector.isMobile(context) && !PlatformDetector.isAutomotive();
}

/// Test-only override for [kinoraPhoneLayout]: lets tests on a desktop host
/// force the phone layout (`true`) or Plezy's layout (`false`) at any size.
@visibleForTesting
bool? debugKinoraPhoneLayoutOverride;

/// Whether this is the Kinora desktop app: a macOS, Windows or Linux window
/// (never a TV). The desktop reuses the Kinora touch design tuned like a
/// tablet, with a floating glass sidebar instead of the tab bar and mouse /
/// keyboard affordances on top. Code behind this check never runs on phones,
/// tablets or TVs, so those stay pixel-identical.
///
/// Context-free twin of [kinoraDesktop], for the theme palette.
bool get isKinoraDesktopApp {
  final override = debugKinoraDesktopOverride;
  if (override != null) return override;
  // A test host is a desktop OS too: the suites written for Plezy's desktop
  // layout keep it unless a test opts in with [debugKinoraDesktopOverride].
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  return PlatformDetector.isDesktopOS() && !PlatformDetector.isTV();
}

/// See [isKinoraDesktopApp].
bool kinoraDesktop(BuildContext context) => isKinoraDesktopApp;

/// Test-only override for [kinoraDesktop].
@visibleForTesting
bool? debugKinoraDesktopOverride;

/// Whether the Kinora phone layout applies on a tablet-sized window: shortest
/// side of at least [ScreenBreakpoints.mobile] (iPad, Android tablets,
/// unfolded foldables, desktop windows). Phones are never a tablet, so code behind this check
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

/// Side padding of the poster grid of a second-level page (hub, collection,
/// actor, downloads): the Kinora look puts the posters on the 20 px page margin
/// (the cards pad themselves by 3, as in the Películas and Series grids), Plezy
/// keeps its own [plezy] inset.
double kinoraGridSideInset(BuildContext context, {double plezy = 8}) => kinoraPhoneLayout(context) ? 17 : plezy;
