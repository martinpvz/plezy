import 'package:flutter/widgets.dart';

import '../../utils/platform_detector.dart';

/// Whether the Kinora phone layout applies: the touch shell in portrait (the
/// floating glass tab bar). TV, desktop and the landscape navigation rail keep
/// Plezy's original layout.
bool kinoraPhoneLayout(BuildContext context) =>
    !PlatformDetector.shouldUseSideNavigation(context) && !PlatformDetector.shouldUseLandscapeNavigationRail(context);

/// Bottom padding that clears the floating glass tab bar. Inside the main
/// tabs the shell already folds the bar's height into MediaQuery padding.
double kinoraTabBarClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;
