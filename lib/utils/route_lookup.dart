import 'package:flutter/widgets.dart';

/// The route [context] is in, without subscribing [context] to it.
///
/// `ModalRoute.of(context)`, called anywhere in a page (a key handler, a
/// callback, `didChangeDependencies`), rebuilds the page whenever its route
/// stops or starts being the current one: on the first frame of every sheet,
/// player or page opened over it, and again on the way back. Every route puts
/// a [PageStorage] around its page; asking from there leaves only that wrapper
/// to rebuild, and its child does not change.
///
/// For code that only needs to read the route. A widget that draws something
/// different when it is covered still wants `ModalRoute.of(context)`, or a
/// `RouteStatusProbe`.
ModalRoute<dynamic>? routeOf(BuildContext context) {
  Element? storage;
  context.visitAncestorElements((element) {
    if (element.widget is! PageStorage) return true;
    storage = element;
    return false;
  });
  final wrapper = storage;
  return wrapper == null ? null : ModalRoute.of(wrapper);
}
