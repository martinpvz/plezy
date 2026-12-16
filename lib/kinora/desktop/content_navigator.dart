import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../focus/key_event_utils.dart';
import '../../navigation/profile_navigation_scope.dart';

/// The Kinora desktop's content navigator: the shell body hosts its own
/// [Navigator], so the pages that open from the tabs (movie / show detail,
/// person, collection, genre…) are pushed *inside* it and the glass sidebar
/// stays beside them. Everything that must cover the sidebar (the player,
/// Now Playing, dialogs, sheets) is still pushed on the profile-session
/// navigator above: see [kinoraRootNavigator].
///
/// * Back (Esc, the mouse back button, a page's own back button) pops this
///   navigator first: [KinoraContentNavigator.maybePopCurrent].
/// * Choosing a sidebar item or a tab pops it back to the tab stack
///   ([KinoraContentNavigator.popToRoot]).
/// * RouteAware pages keep their refresh-on-return behaviour: a page below
///   the player (which is pushed on the navigator above) is told it was
///   covered / uncovered, and the shell's own [onCovered] / [onUncovered]
///   fire when a content page opens over the tab stack or leaves it.
class KinoraContentNavigator extends StatefulWidget {
  const KinoraContentNavigator({super.key, required this.home, this.onCovered, this.onUncovered});

  /// The tab stack: the navigator's first route.
  final Widget home;

  /// A page was pushed over [home] (the stack went from 1 to 2 routes).
  final VoidCallback? onCovered;

  /// The last page above [home] left.
  final VoidCallback? onUncovered;

  static KinoraContentNavigatorState? _current;

  /// The mounted content navigator, if any (desktop shell only).
  static NavigatorState? get current => _current?._navigatorKey.currentState;

  /// Whether a page is open above the tab stack.
  static bool get hasPages => current?.canPop() ?? false;

  /// Pops the topmost content page, if there is one. Returns whether it did.
  static Future<bool> maybePopCurrent() async {
    final navigator = current;
    if (navigator == null || !navigator.canPop()) return false;
    return navigator.maybePop();
  }

  /// Closes every page above the tab stack (a sidebar item was chosen).
  static void popToRoot() {
    final navigator = current;
    if (navigator == null || !navigator.canPop()) return;
    navigator.popUntil((route) => route.isFirst);
  }

  @override
  State<KinoraContentNavigator> createState() => KinoraContentNavigatorState();
}

class KinoraContentNavigatorState extends State<KinoraContentNavigator> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _observer = KinoraNestedRouteObserver();
  final _heroController = MaterialApp.createMaterialHeroController();
  late final _stackObserver = _DepthObserver(_onDepthChanged);
  Animation<double>? _covered;
  ValueListenable<TickerModeData>? _tickers;
  NavigatorState? _rootNavigator;

  @override
  void initState() {
    super.initState();
    KinoraContentNavigator._current = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rootNavigator = Navigator.of(context);
    // The route this shell lives in is covered by whatever the root navigator
    // pushes above it (the player): tell the page that is on top here.
    final covered = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(covered, _covered)) {
      _covered?.removeStatusListener(_onRootCovered);
      _covered = covered?..addStatusListener(_onRootCovered);
    }
    // Covered by a route on a navigator above the profile one (the profile
    // switcher): the secondary animation does not move, the tickers stop.
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickers)) {
      _tickers?.removeListener(_onTickerMode);
      _tickers = tickers..addListener(_onTickerMode);
    }
  }

  @override
  void dispose() {
    _covered?.removeStatusListener(_onRootCovered);
    _tickers?.removeListener(_onTickerMode);
    if (identical(KinoraContentNavigator._current, this)) KinoraContentNavigator._current = null;
    _heroController.dispose();
    super.dispose();
  }

  bool _rootCovered = false;

  void _onRootCovered(AnimationStatus status) => _updateCovered();

  void _onTickerMode() => _updateCovered();

  void _updateCovered() {
    final covered =
        (_covered?.status ?? AnimationStatus.dismissed) != AnimationStatus.dismissed ||
        !(_tickers?.value.enabled ?? true);
    if (covered == _rootCovered) return;
    _rootCovered = covered;
    _observer.notifyCovered(_navigatorKey.currentState, covered);
  }

  void _onDepthChanged(int previous, int now) {
    if (previous <= 1 && now > 1) widget.onCovered?.call();
    if (previous > 1 && now <= 1) widget.onUncovered?.call();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = _HomeScope(
      home: widget.home,
      child: HeroControllerScope(
        controller: _heroController,
        child: Navigator(
          key: _navigatorKey,
          observers: [_observer, _stackObserver, BackKeySuppressorObserver()],
          onGenerateInitialRoutes: (navigator, _) => [
            PageRouteBuilder<void>(
              settings: const RouteSettings(name: '/'),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (context, _, _) => _HomeScope.of(context),
            ),
          ],
        ),
      ),
    );
    // Pages in here subscribe to this navigator's observer, not the profile
    // session's (which only sees the routes above the whole shell).
    final scope = ProfileNavigationScope.maybeOf(context);
    if (scope != null) {
      child = ProfileNavigationScope(
        navigatorKey: scope.navigatorKey,
        routeObserver: _observer,
        mainScaffoldMessengerKey: scope.mainScaffoldMessengerKey,
        child: child,
      );
    }
    return KinoraContentScope(rootNavigator: _rootNavigator!, child: child);
  }
}

/// Hands the tab stack to the navigator's first route and rebuilds it when
/// the shell's body changes (the route's builder alone would keep the first).
class _HomeScope extends InheritedWidget {
  const _HomeScope({required this.home, required super.child});

  final Widget home;

  static Widget of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_HomeScope>()!.home;

  @override
  bool updateShouldNotify(_HomeScope oldWidget) => !identical(home, oldWidget.home);
}

/// Marks the subtree of the desktop content navigator and carries the
/// navigator above it (the profile session's), where full-screen routes go.
class KinoraContentScope extends InheritedWidget {
  const KinoraContentScope({super.key, required this.rootNavigator, required super.child});

  final NavigatorState rootNavigator;

  static KinoraContentScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KinoraContentScope>();

  @override
  bool updateShouldNotify(KinoraContentScope oldWidget) => rootNavigator != oldWidget.rootNavigator;
}

/// The navigator for routes that must cover the whole window, sidebar
/// included (the video player, Now Playing, sheets): `Navigator.of(context)`
/// everywhere but inside the desktop content navigator, where that would be
/// the nested one.
NavigatorState kinoraRootNavigator(BuildContext context) =>
    KinoraContentScope.maybeOf(context)?.rootNavigator ?? Navigator.of(context);

/// A [RouteObserver] for the pages inside the content navigator. Besides the
/// usual push / pop notifications it can tell the page on top that something
/// opened over the whole navigator ([notifyCovered]), which the nested
/// navigator cannot see: the player is pushed on the one above it.
class KinoraNestedRouteObserver extends RouteObserver<PageRoute<dynamic>> {
  final _watching = <PageRoute<dynamic>, Set<RouteAware>>{};

  @override
  void subscribe(RouteAware routeAware, PageRoute<dynamic> route) {
    super.subscribe(routeAware, route);
    (_watching[route] ??= {}).add(routeAware);
  }

  @override
  void unsubscribe(RouteAware routeAware) {
    super.unsubscribe(routeAware);
    _watching.forEach((_, aware) => aware.remove(routeAware));
    _watching.removeWhere((_, aware) => aware.isEmpty);
  }

  /// Tells the subscribers of [navigator]'s top page it was covered (or
  /// uncovered again) by a route of the navigator above.
  void notifyCovered(NavigatorState? navigator, bool covered) {
    if (navigator == null) return;
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    final aware = _watching[top];
    if (aware == null) return;
    for (final subscriber in List.of(aware)) {
      covered ? subscriber.didPushNext() : subscriber.didPopNext();
    }
  }
}

class _DepthObserver extends NavigatorObserver {
  _DepthObserver(this.onChanged);

  final void Function(int previous, int now) onChanged;
  int _depth = 0;

  void _set(int depth) {
    final previous = _depth;
    _depth = depth;
    if (previous != depth) onChanged(previous, depth);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_depth + 1);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_depth - 1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_depth - 1);
}
