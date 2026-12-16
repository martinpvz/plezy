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
    return KTvFadeScale(
      animation: animation,
      from: 0.96,
      child: RepaintBoundary(child: child),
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
