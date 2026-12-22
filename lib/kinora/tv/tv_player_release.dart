import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'tv_baked_art.dart';
import 'tv_layout.dart';
import 'tv_perf.dart';

/// The routes of one navigator in stack order, so that code which opens a
/// route over the others can tell which page sits directly under it. Attach it
/// to the navigator's `observers` and call [dispose] with the navigator.
class KTvRouteStack extends NavigatorObserver {
  KTvRouteStack() {
    _all.add(this);
  }

  static final Set<KTvRouteStack> _all = {};
  final List<Route<dynamic>> _routes = [];

  /// The route directly under [route] in the navigator that holds it, or null
  /// when it is the first one or no tracked navigator holds it.
  static Route<dynamic>? below(Route<dynamic> route) {
    for (final stack in _all) {
      final index = stack._routes.indexOf(route);
      if (index > 0) return stack._routes[index - 1];
      if (index == 0) return null;
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index < 0) {
      if (newRoute != null) _routes.add(newRoute);
      return;
    }
    if (newRoute == null) {
      _routes.removeAt(index);
    } else {
      _routes[index] = newRoute;
    }
  }

  void dispose() {
    _all.remove(this);
    _routes.clear();
  }
}

/// Gives memory back while a film plays on the reduced tier of a TV (a Fire TV
/// Stick 4K Max: a 32-bit process shared with the video decoder).
///
/// From the player's first frame on, everything it fully covers is let go:
///  * the image cache shrinks to [imageCacheBytes] and drops the entries
///    nothing on screen holds (the artwork of every page visited since the app
///    started);
///  * the baked backdrops of the pages under the player, EXCEPT the one
///    directly under it: Back from the player lands on that page, which must
///    stay as it was (no black flash, no re-bake). The pages further down
///    (Home behind a title page) are baked again once the player is gone.
///
/// [exit] restores the cache limits at once and the bakes a moment later (so a
/// player that replaces another, the next episode, does not bake them twice).
abstract final class KTvPlayerRelease {
  /// The image cache's budget while a film plays.
  static const int imageCacheBytes = 16 << 20;
  static const int imageCacheEntries = 100;

  /// How long after the player closed the released bakes are made again.
  static const Duration restoreDelay = Duration(milliseconds: 600);

  static bool _capped = false;
  static int? _savedBytes;
  static int? _savedEntries;
  static Timer? _restoreTimer;
  static final List<KTvBakedArtState> _released = [];

  /// Whether the cache is capped for a film now (tests).
  @visibleForTesting
  static bool get capped => _capped;

  /// The player (in [playerContext]) shows its first frame.
  static void enter(BuildContext playerContext) {
    if (!KTvPerf.tight || !kinoraTvLayout(playerContext)) return;
    _restoreTimer?.cancel();
    _restoreTimer = null;
    if (!_capped) {
      _capped = true;
      final cache = PaintingBinding.instance.imageCache;
      _savedBytes = cache.maximumSizeBytes;
      _savedEntries = cache.maximumSize;
      cache.maximumSizeBytes = math.min(cache.maximumSizeBytes, imageCacheBytes);
      cache.maximumSize = math.min(cache.maximumSize, imageCacheEntries);
      // Entries nothing holds; images on screen (live) survive.
      cache.clear();
    }
    final route = ModalRoute.of(playerContext);
    final below = route == null ? null : KTvRouteStack.below(route);
    // The stack is not known (or the player is the first route): keep every
    // bake rather than risk the page Back lands on.
    if (route == null || below == null) return;
    for (final state in KTvBakeRegistry.states.toList()) {
      if (!state.mounted || state.released) continue;
      final owner = state.route;
      if (owner == null || owner == route || owner == below || !owner.isActive) continue;
      state.releaseForPlayer();
      _released.add(state);
    }
  }

  /// The player is gone: the cache limits come back now, the bakes shortly.
  static void exit() {
    if (_capped) {
      _capped = false;
      final cache = PaintingBinding.instance.imageCache;
      if (_savedBytes != null) cache.maximumSizeBytes = _savedBytes!;
      if (_savedEntries != null) cache.maximumSize = _savedEntries!;
      _savedBytes = null;
      _savedEntries = null;
    }
    if (_released.isEmpty) return;
    _restoreTimer?.cancel();
    _restoreTimer = Timer(restoreDelay, restoreBakes);
  }

  /// Bakes again everything [enter] released.
  @visibleForTesting
  static void restoreBakes() {
    _restoreTimer?.cancel();
    _restoreTimer = null;
    final states = List<KTvBakedArtState>.of(_released);
    _released.clear();
    for (final state in states) {
      if (state.mounted) state.restoreAfterPlayer();
    }
  }

  @visibleForTesting
  static void debugReset() {
    _restoreTimer?.cancel();
    _restoreTimer = null;
    _released.clear();
    _capped = false;
    _savedBytes = null;
    _savedEntries = null;
  }
}
