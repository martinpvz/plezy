import 'package:flutter/widgets.dart';

import '../phone_layout.dart';

/// Geometry of the Kinora desktop app's floating glass sidebar.
///
/// The sidebar floats over the full-bleed content, [edge] from the window
/// edges. Inside the desktop shell `MediaQuery.padding.left` (and
/// `viewPadding.left`) carry [footprint], so padding-aware widgets
/// (`SafeArea`, `SliverPadding`…) and [kinoraSidebarInset] clear it while
/// heroes and backdrops stay full-bleed under it.
class KDesktop {
  KDesktop._();

  /// Gap between the sidebar and the window edges.
  static const double edge = 10;

  /// Width of the expanded sidebar.
  static const double width = 236;

  /// Width of the collapsed icon rail.
  static const double railWidth = 68;

  /// Corner radius of the sidebar's glass.
  static const double radius = 26;

  /// Row at the top of the sidebar that holds the macOS traffic lights.
  static const double lightsRow = 30;

  /// Windows narrower than this fold the sidebar to its rail on their own.
  static const double autoCollapseWidth = 960;

  /// How much of the window's start edge the sidebar covers.
  static double footprint({required bool collapsed}) => (collapsed ? railWidth : width) + 2 * edge;

  /// Distance from the start edge where the hero's text block is centred
  /// from, and lists start from, once their own [KSpace.screenH] is added.
  static double contentStart({required bool collapsed}) => footprint(collapsed: collapsed);
}

/// How far the desktop sidebar covers the start edge of the page at [context]
/// (0 on phones, tablets, TVs and outside the desktop shell, such as a pushed
/// detail page). Content that is not full-bleed starts after it.
double kinoraSidebarInset(BuildContext context) {
  if (!kinoraDesktop(context)) return 0;
  final padding = MediaQuery.paddingOf(context);
  return Directionality.of(context) == TextDirection.rtl ? padding.right : padding.left;
}
