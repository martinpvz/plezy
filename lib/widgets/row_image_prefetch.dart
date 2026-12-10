import 'package:flutter/widgets.dart';

/// Decode-only look-ahead for a horizontal row of cards that keeps
/// `ScrollCacheExtent.pixels(0)` (no off-screen card is ever built): without
/// it a poster only starts loading the frame its card scrolls in, so the
/// placeholder and fade-in show during a swipe.
///
/// Fire-and-forget [precacheImage] with the provider the card itself will ask
/// for (same URL, cache key and decode size), at most once per index until
/// [reset]. Nothing here builds, lays out or paints a widget.
class RowImagePrefetcher {
  RowImagePrefetcher({this.ahead = 3, this.minItems = 5});

  /// How many cards past the visible edge to warm.
  final int ahead;

  /// Rows with fewer items than this have nothing worth warming.
  final int minItems;

  final Set<int> _requested = <int>{};
  double? _lastPixels;
  int _direction = 1;
  int _lastFirst = -1;
  int _lastLast = -1;

  /// Receives every provider this issues; null in production. Tests use it
  /// instead of loading from the network.
  @visibleForTesting
  static void Function(ImageProvider provider)? debugOnPrecache;

  /// Forget what was requested (new items, new card size).
  void reset() {
    _requested.clear();
    _lastPixels = null;
    _lastFirst = -1;
    _lastLast = -1;
  }

  /// A scroll position change. [firstVisible]/[lastVisible] are the indices
  /// on screen. Cheap: returns at once unless the window moved to other
  /// indices.
  void onScroll(
    BuildContext context, {
    required double pixels,
    required int firstVisible,
    required int lastVisible,
    required int itemCount,
    required ImageProvider? Function(BuildContext context, int index) providerFor,
  }) {
    final last = _lastPixels;
    _lastPixels = pixels;
    if (last != null && pixels != last) _direction = pixels > last ? 1 : -1;
    if (firstVisible == _lastFirst && lastVisible == _lastLast) return;
    _lastFirst = firstVisible;
    _lastLast = lastVisible;
    _forgetFar(firstVisible, lastVisible);
    _issue(context, firstVisible, lastVisible, itemCount, _direction, providerFor);
  }

  /// Warm the cards just off the trailing edge of the current window
  /// ([firstVisible] is 0 for a row at rest).
  void warmInitial(
    BuildContext context, {
    int firstVisible = 0,
    required int lastVisible,
    required int itemCount,
    required ImageProvider? Function(BuildContext context, int index) providerFor,
  }) => _issue(context, firstVisible, lastVisible, itemCount, 1, providerFor);

  /// Drop requested indices well outside the window: the ImageCache may have
  /// evicted them, so scrolling back must be able to request them again. Runs
  /// only when the visible window changes indices, not per frame.
  void _forgetFar(int firstVisible, int lastVisible) {
    if (_requested.isEmpty) return;
    final low = firstVisible - ahead * 2;
    final high = lastVisible + ahead * 2;
    _requested.removeWhere((i) => i < low || i > high);
  }

  void _issue(
    BuildContext context,
    int firstVisible,
    int lastVisible,
    int itemCount,
    int direction,
    ImageProvider? Function(BuildContext context, int index) providerFor,
  ) {
    if (itemCount < minItems) return;
    for (var step = 1; step <= ahead; step++) {
      final index = direction > 0 ? lastVisible + step : firstVisible - step;
      if (index < 0 || index >= itemCount || !_requested.add(index)) continue;
      final provider = providerFor(context, index);
      if (provider == null) continue;
      final debug = debugOnPrecache;
      if (debug != null) {
        debug(provider);
      } else {
        precacheImage(provider, context, onError: (_, _) {}).ignore();
      }
    }
  }
}
