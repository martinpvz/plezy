import 'package:flutter/widgets.dart';

import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';

/// THE test for "this is a phone, use the Kinora phone design": a touch
/// handheld (never TV, desktop or a car head unit) whose shortest side is
/// under 600 dp. Every screen and the shell ask this one function, so a
/// device never mixes Kinora and Plezy layouts.
///
/// Uses the shortest side, so rotating a phone does not change the answer
/// (no layout swap, no lost scroll position). Tablets keep Plezy's layouts.
bool kinoraPhoneLayout(BuildContext context) {
  if (!PlatformDetector.isMobile(context) || PlatformDetector.isAutomotive()) return false;
  return MediaQuery.sizeOf(context).shortestSide < ScreenBreakpoints.mobile;
}
