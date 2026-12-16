import 'package:flutter/material.dart';

import '../motion.dart';

/// The TV page transition: the page fades in while it settles from a slightly
/// smaller size (and back out the same way on pop). Opacity plus a scale
/// transform on one repaint boundary: no blur, no saveLayer beyond the fade,
/// cheap on a low-RAM stick. Plain (instant) when the OS or the user asks for
/// reduced motion; the RAM tier does not, see [KMotion.reduced].
class KTvPageRoute<T> extends PageRoute<T> {
  KTvPageRoute({required this.builder, super.settings, this.opaqueRoute = true});

  final WidgetBuilder builder;
  final bool opaqueRoute;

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
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
        child: RepaintBoundary(child: child),
      ),
    );
  }
}
