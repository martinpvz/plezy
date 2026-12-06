import 'package:flutter/widgets.dart';

import '../../utils/platform_detector.dart';

/// Whether the Kinora phone layout applies: the touch shell in portrait (the
/// floating glass tab bar). TV, desktop and the landscape navigation rail keep
/// Plezy's original layout.
bool kinoraPhoneLayout(BuildContext context) =>
    !PlatformDetector.shouldUseSideNavigation(context) && !PlatformDetector.shouldUseLandscapeNavigationRail(context);

/// Bottom padding that clears the floating glass tab bar.
// TODO(kinora-shell): replace with the shell's tab bar inset API once it exists.
double kinoraTabBarClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 100;
