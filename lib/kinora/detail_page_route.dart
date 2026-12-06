import 'package:flutter/material.dart';

import '../utils/platform_detector.dart';
import 'detail_route.dart';

/// Route for a detail-like page opened from a card (collection, artist,
/// catalog item…). On touch devices it is the Kinora card → detail route:
/// it grows out of the card the user just touched (when that card is wrapped
/// in a `KHeroSource`, otherwise it slides in) and can be dragged away. TV
/// and desktop keep the platform's [MaterialPageRoute].
PageRoute<T> kinoraDetailPageRoute<T>({required WidgetBuilder builder, RouteSettings? settings}) {
  if (!PlatformDetector.isTV() && !PlatformDetector.isDesktopOS()) {
    return KDetailRoute<T>.fromPendingCard(builder: builder, settings: settings);
  }
  return MaterialPageRoute<T>(builder: builder, settings: settings);
}
