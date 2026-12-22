import 'package:flutter/material.dart';

import '../utils/platform_detector.dart';
import 'detail_route.dart';
import 'tv/tv_page_route.dart' show kinoraTvAwareRoute;

/// Route for a detail-like page opened from a card (collection, artist,
/// catalog item…). On touch devices it is the Kinora card → detail route:
/// it grows out of the card the user just touched (when that card is wrapped
/// in a `KHeroSource`, otherwise it slides in) and can be dragged away. TV
/// and desktop keep the platform's [MaterialPageRoute].
///
/// [heroIds]: the ids (`KHeroSource.id`) of the cards the page may grow out
/// of, normally its item's. Pass them wherever the item is known: a card
/// touched for something else is then never mistaken for this page's.
PageRoute<T> kinoraDetailPageRoute<T>({
  required WidgetBuilder builder,
  Iterable<Object>? heroIds,
  RouteSettings? settings,
}) {
  if (!PlatformDetector.isTV() && !PlatformDetector.isDesktopOS()) {
    return KDetailRoute<T>.fromPendingCard(builder: builder, heroIds: heroIds, settings: settings);
  }
  return kinoraTvAwareRoute<T>(builder: builder, settings: settings);
}
