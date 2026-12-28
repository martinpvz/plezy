import 'package:flutter/material.dart';

import '../../utils/platform_detector.dart';
import '../motion.dart';
import 'tv_art_hint.dart';
import 'tv_layout.dart';

/// The route of a secondary page on the Kinora TV: [KTvPageRoute] there, the
/// platform's [MaterialPageRoute] everywhere else (phones, tablets, desktop and
/// the Plezy TV look keep their own transition).
PageRoute<T> kinoraTvAwareRoute<T>({required WidgetBuilder builder, RouteSettings? settings}) {
  if (isKinoraTvLook && PlatformDetector.isTV()) {
    return KTvPageRoute<T>(builder: builder, settings: settings);
  }
  return MaterialPageRoute<T>(builder: builder, settings: settings);
}

/// The TV page route. A page it opens has no transition of its own (the route
/// takes no time, so the page below stops painting at once) and is drawn under
/// a flat black cover that fades out by paint alpha over [coverDuration]
/// ([KTvRouteCover]): one flat fill, never an opacity or scale layer over the
/// whole page, which a stick GPU has to draw offscreen and composite every
/// frame while the page is being built (Android's stock 450 ms transition kept
/// two such layers, the old page and the new one). Back is instant. Plain (no
/// cover) when the OS or the user asks for reduced motion; the RAM tier does
/// not, see [KMotion.reduced].
///
/// [legacyFade] keeps the old fade plus a settle from 0.96 for the Plezy TV
/// look (tvOS), which the Kinora budget does not apply to.
///
/// A [selfRevealing] page (the title detail) gets no wrapper at all: opacity
/// plus scale over a whole page is a full-screen offscreen layer, re-composited
/// on every frame of the transition while the page is being built, which a
/// stick GPU cannot keep up with. The page reads the route's progress from
/// [KTvRouteRevealScope] and fades only its cheap parts (its opaque
/// background and its baked backdrop, by paint alpha), and brings its text and
/// buttons in when the route has landed.
class KTvPageRoute<T> extends PageRoute<T> {
  KTvPageRoute({
    required this.builder,
    super.settings,
    this.opaqueRoute = true,
    this.selfRevealing = false,
    this.legacyFade = false,
    this.artHint,
  });

  final WidgetBuilder builder;
  final bool opaqueRoute;

  /// The page animates itself from [KTvRouteRevealScope]; see the class comment.
  final bool selfRevealing;

  /// The old fade + scale over the whole page (see the class comment).
  final bool legacyFade;

  /// The picture a [selfRevealing] page opens on until its own artwork is here
  /// (see [KTvArtHint]). The route owns it.
  final KTvArtHint? artHint;

  static const Duration forward = Duration(milliseconds: 300);
  static const Duration back = Duration(milliseconds: 220);

  /// How long the black cover takes to fade out over a newly opened page.
  static const Duration coverDuration = Duration(milliseconds: 180);

  bool get _usesCover => !selfRevealing && !legacyFade;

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
  Duration get transitionDuration => _usesCover || _reduced ? Duration.zero : forward;

  @override
  Duration get reverseTransitionDuration => _usesCover || _reduced ? Duration.zero : back;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final page = builder(context);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: _usesCover ? KTvRouteCover(child: page) : page,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (selfRevealing) return KTvRouteReveal(animation: animation, artHint: artHint, child: child);
    if (!legacyFade) return child;
    return KTvFadeScale(
      animation: animation,
      from: 0.96,
      child: RepaintBoundary(child: child),
    );
  }

  @override
  void dispose() {
    artHint?.dispose();
    super.dispose();
  }
}

/// [child] under a flat black cover that fades out over
/// [KTvPageRoute.coverDuration] and then leaves the tree. The cover is one flat
/// fill painted with its alpha (no layer), over a page that is already fully
/// drawn, so a frame of the fade costs the page plus one fill. It takes no
/// input and no focus, and the page keeps its place in the tree when the cover
/// goes. No cover at all when motion is reduced.
class KTvRouteCover extends StatefulWidget {
  const KTvRouteCover({super.key, required this.child});

  final Widget child;

  @override
  State<KTvRouteCover> createState() => _KTvRouteCoverState();
}

class _KTvRouteCoverState extends State<KTvRouteCover> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: KTvPageRoute.coverDuration);
  late final CurvedAnimation _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
  bool _covering = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (KMotion.reduced(context)) {
      _covering = false;
      return;
    }
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) setState(() => _covering = false);
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        if (_covering)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeFocus(
                child: AnimatedBuilder(
                  animation: _curve,
                  builder: (context, _) => ColoredBox(color: Color.fromRGBO(0, 0, 0, 1 - _curve.value)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The progress of the route a page is in, for pages that reveal themselves
/// (see [KTvPageRoute.selfRevealing]): [reveal] is the eased 0..1 (back to 0 on
/// pop), [route] the raw animation (status, completion), [artHint] the picture
/// the page opens on.
class KTvRouteRevealScope extends InheritedWidget {
  const KTvRouteRevealScope({super.key, required this.reveal, required this.route, this.artHint, required super.child});

  final Animation<double> reveal;
  final Animation<double> route;
  final KTvArtHint? artHint;

  static KTvRouteRevealScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KTvRouteRevealScope>();

  @override
  bool updateShouldNotify(KTvRouteRevealScope oldWidget) => reveal != oldWidget.reveal || route != oldWidget.route;
}

/// Hosts a [KTvRouteRevealScope] for [animation]. Owns the eased animation so a
/// rebuild of the transition never stacks listeners on the route's.
class KTvRouteReveal extends StatefulWidget {
  const KTvRouteReveal({super.key, required this.animation, this.artHint, required this.child});

  final Animation<double> animation;
  final KTvArtHint? artHint;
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
      KTvRouteRevealScope(reveal: _curved, route: widget.animation, artHint: widget.artHint, child: widget.child);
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
