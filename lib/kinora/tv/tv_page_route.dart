import 'package:flutter/material.dart';

import '../motion.dart';

/// The TV page transition: the page fades in while it settles from a slightly
/// smaller size (and back out the same way on pop). Opacity plus a scale
/// transform on one repaint boundary: no blur, cheap on a low-RAM stick. Plain
/// (instant) when the OS or the user asks for reduced motion; the RAM tier does
/// not, see [KMotion.reduced].
///
/// A [selfRevealing] page (the title detail) gets no wrapper at all: opacity
/// plus scale over a whole page is a full-screen offscreen layer, re-composited
/// on every frame of the transition while the page is being built, which a
/// stick GPU cannot keep up with. The page reads the route's progress from
/// [KTvRouteRevealScope] and fades only its cheap parts (its opaque
/// background and its baked backdrop, by paint alpha), and brings its text and
/// buttons in when the route has landed.
class KTvPageRoute<T> extends PageRoute<T> {
  KTvPageRoute({required this.builder, super.settings, this.opaqueRoute = true, this.selfRevealing = false});

  final WidgetBuilder builder;
  final bool opaqueRoute;

  /// The page animates itself from [KTvRouteRevealScope]; see the class comment.
  final bool selfRevealing;

  static const Duration forward = Duration(milliseconds: 300);
  static const Duration back = Duration(milliseconds: 220);

  @override
  bool get opaque => opaqueRoute;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  bool get _reduced {
    final nav = navigator;
    return nav != null && KMotion.reduced(nav.context);
  }

  @override
  Duration get transitionDuration => _reduced ? Duration.zero : forward;

  @override
  Duration get reverseTransitionDuration => _reduced ? Duration.zero : back;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      Semantics(scopesRoute: true, explicitChildNodes: true, child: builder(context));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (selfRevealing) return KTvRouteReveal(animation: animation, child: child);
    return KTvFadeScale(
      animation: animation,
      from: 0.96,
      child: RepaintBoundary(child: child),
    );
  }
}

/// The progress of the route a page is in, for pages that reveal themselves
/// (see [KTvPageRoute.selfRevealing]): [reveal] is the eased 0..1 (back to 0 on
/// pop), [route] the raw animation (status, completion).
class KTvRouteRevealScope extends InheritedWidget {
  const KTvRouteRevealScope({super.key, required this.reveal, required this.route, required super.child});

  final Animation<double> reveal;
  final Animation<double> route;

  static KTvRouteRevealScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KTvRouteRevealScope>();

  @override
  bool updateShouldNotify(KTvRouteRevealScope oldWidget) => reveal != oldWidget.reveal || route != oldWidget.route;
}

/// Hosts a [KTvRouteRevealScope] for [animation]. Owns the eased animation so a
/// rebuild of the transition never stacks listeners on the route's.
class KTvRouteReveal extends StatefulWidget {
  const KTvRouteReveal({super.key, required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<KTvRouteReveal> createState() => _KTvRouteRevealState();
}

class _KTvRouteRevealState extends State<KTvRouteReveal> {
  late CurvedAnimation _curved = _curve(widget.animation);

  CurvedAnimation _curve(Animation<double> parent) =>
      CurvedAnimation(parent: parent, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(KTvRouteReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curved.dispose();
      _curved = _curve(widget.animation);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KTvRouteRevealScope(reveal: _curved, route: widget.animation, child: widget.child);
}

/// A flat colour that fades in and out with the route by paint alpha (no
/// layer): the page background of a self-revealing page, so the page beneath
/// is crossfaded without an offscreen opacity layer. Without a route reveal
/// above it, simply opaque.
class KTvRevealBackground extends StatelessWidget {
  const KTvRevealBackground({super.key, required this.color, this.child});

  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final reveal = KTvRouteRevealScope.maybeOf(context)?.reveal;
    if (reveal == null) return ColoredBox(color: color, child: child);
    return AnimatedBuilder(
      animation: reveal,
      child: child,
      builder: (context, child) => ColoredBox(
        color: color.withValues(alpha: color.a * reveal.value.clamp(0.0, 1.0)),
        child: child,
      ),
    );
  }
}

/// Fade plus a settle from [from] to full size, eased out on the way in and in
/// on the way out. Owns its [CurvedAnimation] so a rebuild of the transition
/// never stacks new listeners on the route's animation.
class KTvFadeScale extends StatefulWidget {
  const KTvFadeScale({super.key, required this.animation, required this.from, required this.child});

  final Animation<double> animation;
  final double from;
  final Widget child;

  @override
  State<KTvFadeScale> createState() => _KTvFadeScaleState();
}

class _KTvFadeScaleState extends State<KTvFadeScale> {
  late CurvedAnimation _curved = _curve(widget.animation);
  late Animation<double> _scale = _scaleOf(_curved);

  CurvedAnimation _curve(Animation<double> parent) =>
      CurvedAnimation(parent: parent, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  Animation<double> _scaleOf(Animation<double> curved) => Tween<double>(begin: widget.from, end: 1).animate(curved);

  @override
  void didUpdateWidget(KTvFadeScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curved.dispose();
      _curved = _curve(widget.animation);
      _scale = _scaleOf(_curved);
    } else if (oldWidget.from != widget.from) {
      _scale = _scaleOf(_curved);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curved,
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}
