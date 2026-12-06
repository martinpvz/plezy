import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// App-wide scroll behaviour: iOS rubber-band bounce on every platform
/// (top, bottom and horizontal rows), no Android glow/stretch, no scrollbars
/// on touch. Installed as `MaterialApp.scrollBehavior`.
class KinoraScrollBehavior extends MaterialScrollBehavior {
  const KinoraScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics(), decelerationRate: ScrollDecelerationRate.normal);

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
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
      child: CupertinoSliverRefreshControl(onRefresh: onRefresh, refreshTriggerPullDistance: 90, refreshIndicatorExtent: 56),
    );
  }
}
