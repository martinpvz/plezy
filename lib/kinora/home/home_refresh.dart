import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Pull-to-refresh for Home, whose hero is full-bleed under the status bar.
///
/// Same control as `KinoraRefreshSliver` (white Cupertino spinner, 90pt
/// trigger), but the spinner hugs the bottom of the revealed gap, right above
/// the hero, and the refreshing extent includes the top safe inset, so the
/// spinner is never hidden behind the status bar or the logo. Put it as the
/// first sliver; requires bouncing physics (the app default).
class KinoraHomeRefreshSliver extends StatelessWidget {
  const KinoraHomeRefreshSliver({super.key, required this.onRefresh});
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return CupertinoTheme(
      data: const CupertinoThemeData(brightness: Brightness.dark, primaryColor: Colors.white),
      child: CupertinoSliverRefreshControl(
        onRefresh: onRefresh,
        refreshTriggerPullDistance: 90 + top,
        refreshIndicatorExtent: 52 + top,
        builder: _buildIndicator,
      ),
    );
  }

  static Widget _buildIndicator(
    BuildContext context,
    RefreshIndicatorMode mode,
    double pulledExtent,
    double triggerDistance,
    double indicatorExtent,
  ) {
    final progress = (pulledExtent / triggerDistance).clamp(0.0, 1.0);
    final Widget indicator = switch (mode) {
      RefreshIndicatorMode.inactive => const SizedBox.shrink(),
      RefreshIndicatorMode.drag => Opacity(
        opacity: Curves.easeInOut.transform((progress * 1.4).clamp(0.0, 1.0)),
        child: CupertinoActivityIndicator.partiallyRevealed(radius: 13, progress: progress),
      ),
      RefreshIndicatorMode.armed || RefreshIndicatorMode.refresh => const CupertinoActivityIndicator(radius: 13),
      RefreshIndicatorMode.done => const CupertinoActivityIndicator(radius: 13 * 0.9),
    };
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(padding: const EdgeInsets.only(bottom: 14), child: indicator),
    );
  }
}
