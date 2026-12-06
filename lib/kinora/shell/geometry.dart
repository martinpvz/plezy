import 'package:flutter/widgets.dart';

import '../tokens.dart';

/// Geometry of the phone shell's floating Liquid Glass tab bar.
///
/// Contract shared with the Search screen: on the Search tab the bar collapses
/// to a [circle] at `start: side`, `bottom: barBottom` (system bottom inset +
/// [bottomGap]); the Search screen draws its own glass field to the right of
/// it, starting at [searchFieldStart], at the same bottom offset.
class KShellGeometry {
  KShellGeometry._();

  /// Horizontal inset of the bar from the screen edges.
  static const double side = 16;

  /// Size of the collapsed bar (scroll-minimised or the Home circle on Search).
  static const double circle = 56;

  /// Height of the expanded capsule and of the Search circle next to it.
  static const double barHeight = KSpace.tabBarHeight;

  /// Gap between the bottom system inset and the bar.
  static const double bottomGap = KSpace.tabBarBottom;

  /// Gap between the tab capsule and the Search circle.
  static const double gap = 12;

  /// Where the Search screen's field starts (from the start edge) when the bar
  /// is the Home circle: [side] + [circle] + 10.
  static const double searchFieldStart = side + circle + 10;

  /// Suggested height of the Search screen's field, matching [circle].
  static const double searchFieldHeight = circle;

  /// Gap between the bar and an accessory above it (offline reconnect pill).
  static const double accessoryGap = 10;

  /// Bottom offset of the bar inside the tab content: the system bottom inset
  /// plus [bottomGap]. Falls back to the view padding outside the shell.
  static double barBottom(BuildContext context) =>
      KinoraShellInsets.maybeOf(context)?.barBottom ?? MediaQuery.viewPaddingOf(context).bottom + bottomGap;
}

/// What the shell's floating bar occupies at the bottom of the tab content.
@immutable
class KShellInsetsData {
  const KShellInsetsData({required this.bottom, required this.barBottom});

  /// No bar (TV, desktop, pushed routes).
  static const zero = KShellInsetsData(bottom: 0, barBottom: 0);

  /// Distance from the bottom edge of the tab content to the top of the bar
  /// (and of its accessory, when shown). Pad scroll content by this much so
  /// its last item can scroll clear of the bar. Already included in
  /// `MediaQuery.paddingOf(context).bottom` inside the shell — don't add both.
  final double bottom;

  /// Distance from the bottom edge of the tab content to the bottom of the
  /// bar: the system bottom inset + [KShellGeometry.bottomGap].
  final double barBottom;

  @override
  bool operator ==(Object other) => other is KShellInsetsData && other.bottom == bottom && other.barBottom == barBottom;

  @override
  int get hashCode => Object.hash(bottom, barBottom);
}

/// Exposes [KShellInsetsData] to the tab content of the phone shell.
///
/// `KinoraShellInsets.of(context).bottom` is 0 outside the shell.
class KinoraShellInsets extends InheritedWidget {
  const KinoraShellInsets({super.key, required this.data, required super.child});

  final KShellInsetsData data;

  static KShellInsetsData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KinoraShellInsets>()?.data;

  static KShellInsetsData of(BuildContext context) => maybeOf(context) ?? KShellInsetsData.zero;

  @override
  bool updateShouldNotify(KinoraShellInsets oldWidget) => data != oldWidget.data;
}
