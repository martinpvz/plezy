import 'package:flutter/widgets.dart';

import '../phone_layout.dart';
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

  /// Horizontal inset of the bar from the edges of a [available]-wide area.
  /// Phones: [side]. Tablets: the capsule is capped at
  /// [KTablet.tabBarMaxWidth] and, with the Search circle beside it when
  /// [showSearch], the pair is centred.
  static double barInset(BuildContext context, double available, {required bool showSearch}) {
    if (!kinoraTablet(context)) return side;
    final extra = showSearch ? gap + barHeight : 0.0;
    final inner = (available - 2 * side).clamp(0.0, double.infinity);
    final capsule = (inner - extra).clamp(circle, KTablet.tabBarMaxWidth);
    final pair = (capsule + extra).clamp(0.0, inner);
    return side + (inner - pair) / 2;
  }

  /// Inset from the start edge of the Home / tab circle when the bar is
  /// collapsed (the same inset from the end edge for the Search circle).
  /// Phones: the plain [barInset], so a collapsed bar is where it always was.
  /// Tablets with [showSearch]: the two circles come together, [gap] apart and
  /// centred, instead of staying a screen apart at the ends of the expanded
  /// pair.
  static double collapsedInset(BuildContext context, double available, {required bool showSearch}) {
    final expanded = barInset(context, available, showSearch: showSearch);
    if (!kinoraTablet(context) || !showSearch) return expanded;
    final pair = circle + gap + circle;
    return ((available - pair) / 2).clamp(expanded, double.infinity).toDouble();
  }

  /// Width of the tab capsule inside an [available]-wide area.
  static double capsuleWidth(BuildContext context, double available, {required bool showSearch}) {
    final inner = (available - 2 * side).clamp(0.0, double.infinity);
    final extra = showSearch ? gap + barHeight : 0.0;
    final full = showSearch ? (inner - extra).clamp(circle, inner) : inner;
    return (kinoraTablet(context) ? full.clamp(circle, KTablet.tabBarMaxWidth) : full).toDouble();
  }

  /// Width of the Search screen's glass field inside an [available]-wide area.
  /// Phones: the rest of the row after the Home circle (end-anchored, so it
  /// stretches). Tablets: as wide as the tab capsule that the field replaces
  /// (so the morph between the two lines up), never wider than
  /// [KTablet.searchFieldMaxWidth].
  static double searchDockFieldWidth(BuildContext context, double available) {
    final inner = (available - 2 * side).clamp(0.0, double.infinity);
    final rest = (inner - (searchFieldStart - side)).clamp(0.0, double.infinity);
    if (!kinoraTablet(context)) return rest;
    // The capsule's width with the Search circle beside it, minus the circle
    // the field starts after.
    final capsule = capsuleWidth(context, available, showSearch: true);
    final replaced = capsule + gap + barHeight - (searchFieldStart - side);
    return replaced.clamp(0.0, KTablet.searchFieldMaxWidth).clamp(0.0, rest).toDouble();
  }

  /// Inset from the start edge of the Home circle in Search mode, which is
  /// where the Search screen's field starts from. Phones: [side]. Tablets: the
  /// Home circle + field pair is centred, like the capsule + Search circle
  /// pair of [barInset].
  static double searchDockInset(BuildContext context, double available) {
    if (!kinoraTablet(context)) return side;
    final inner = (available - 2 * side).clamp(0.0, double.infinity);
    final pair = (searchFieldStart - side + searchDockFieldWidth(context, available)).clamp(0.0, inner);
    return side + (inner - pair) / 2;
  }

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
