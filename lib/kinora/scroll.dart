import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import 'phone_layout.dart' show isKinoraDesktopApp;

/// App-wide scroll behaviour: iOS rubber-band bounce on every platform
/// (top, bottom and horizontal rows), no Android glow/stretch, no scrollbars
/// on touch. Installed as `MaterialApp.scrollBehavior`.
class KinoraScrollBehavior extends MaterialScrollBehavior {
  const KinoraScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
    decelerationRate: ScrollDecelerationRate.normal,
  );

  /// Desktop: a mouse drags rows and pages like a finger (the default leaves
  /// the mouse to the wheel and the scrollbar).
  @override
  Set<PointerDeviceKind> get dragDevices =>
      isKinoraDesktopApp ? {...super.dragDevices, PointerDeviceKind.mouse} : super.dragDevices;

  /// Desktop: no scrollbars over the full-bleed pages (the wheel, trackpad,
  /// drag and the keyboard scroll them), like the design.
  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) =>
      isKinoraDesktopApp ? child : super.buildScrollbar(context, child, details);

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

/// Scroll behaviour for lists inside a bottom sheet that is dragged away from
/// its content (`OverlaySheetHost` on phones): see [KSheetScrollPhysics].
class KinoraSheetScrollBehavior extends KinoraScrollBehavior {
  const KinoraSheetScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const KSheetScrollPhysics();
}

/// iOS bounce at the bottom of a sheet's list, a hard stop at its top, and no
/// scrolling at all when the content fits.
///
/// A pull down at the top of the list belongs to the sheet (drag to dismiss).
/// With the app-wide bounce the list rubber-bands under the finger while the
/// sheet moves with it, both give back on release, and the sheet is never
/// dismissed; a list too short to scroll swallows the drag the same way.
/// Stopped at the top, the list reports the pull as overscroll and the sheet
/// alone follows the finger.
class KSheetScrollPhysics extends BouncingScrollPhysics {
  const KSheetScrollPhysics({super.parent});

  @override
  KSheetScrollPhysics applyTo(ScrollPhysics? ancestor) => KSheetScrollPhysics(parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    // Already at the top and asked to go above it.
    if (value < position.pixels && position.pixels <= position.minScrollExtent) return value - position.pixels;
    // Would cross the top.
    if (value < position.minScrollExtent && position.minScrollExtent < position.pixels) {
      return value - position.minScrollExtent;
    }
    return 0;
  }

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    // Released at the top while pulling down: nothing to settle.
    if (position.pixels <= position.minScrollExtent && velocity <= 0) return null;
    return super.createBallisticSimulation(position, velocity);
  }
}

/// Physics to pass explicitly where a widget hard-codes its own physics.
const ScrollPhysics kBouncingPhysics = BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

/// Apple-style pull-to-refresh sliver (white spinner) for a CustomScrollView.
/// Put it as the first sliver; requires bouncing physics (the default).
class KinoraRefreshSliver extends StatelessWidget {
  const KinoraRefreshSliver({super.key, required this.onRefresh});
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return CupertinoTheme(
      data: const CupertinoThemeData(brightness: Brightness.dark, primaryColor: Colors.white),
      child: CupertinoSliverRefreshControl(
        onRefresh: onRefresh,
        refreshTriggerPullDistance: 90,
        refreshIndicatorExtent: 56,
      ),
    );
  }
}
