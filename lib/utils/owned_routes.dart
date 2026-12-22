import 'package:flutter/widgets.dart';

import 'route_lookup.dart';

final _owners = <Route<dynamic>, Set<Route<dynamic>>>{};

/// Pushes [route] (a dialog, sheet or side panel) on [navigator] and remembers
/// that the page [context] belongs to opened it, so [dismissDialogsOwnedBy]
/// can close it when that page is replaced. Ownership is captured when the
/// route is pushed, before its builder runs.
Future<T?> pushOwnedRoute<T>(BuildContext context, NavigatorState navigator, Route<T> route) {
  final owner = routeOf(context);
  if (owner != null) {
    // Snapshot ancestry so descendants remain owned even if their parent dialog
    // completes first and its registration is removed.
    _owners[route] = {owner, ...?_owners[owner]};
  }
  return navigator.push(route).whenComplete(() => _owners.remove(route));
}

/// Cancels only the dialogs and sheets opened by [owner], including nested ones.
///
/// Remove exact routes rather than popping the navigator: another dialog or
/// page may now be above them, and a pending dialog may not have built yet.
void dismissDialogsOwnedBy(Route<dynamic> owner) {
  final routes = _owners.entries.where((entry) => entry.value.contains(owner)).map((entry) => entry.key).toList();
  for (final route in routes.reversed) {
    _owners.remove(route);
    if (route.isActive) {
      route.navigator!.removeRoute(route);
    }
  }
}
