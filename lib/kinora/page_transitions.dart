import 'package:flutter/cupertino.dart' show CupertinoPageRoute, CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'backdrop_keep.dart';
import 'detail_route.dart' show KDetailRoute, KUnderneath;
import 'glass.dart';
import 'motion.dart';

/// iOS-style push/pop (with the edge back swipe) for every plain page route on
/// phones, built so that no frame of the slide, and neither of the frames
/// around it, asks the GPU for a screen-sized render target it did not
/// already have.
///
/// The Cupertino transition moves two full pages at once. Both stay live:
///
/// * The page underneath is drawn exactly as it was before the push, its
///   glass (Home's tab bar) included. It is not turned into a texture: a
///   snapshot is rendered by the engine into a render target of its own that
///   never comes from the render-target cache (`DisplayListToTexture`), so
///   capturing a full page allocated a screen-sized 4x MSAA colour target and
///   its depth/stencil (two ~72 MB allocations at 1440x3120, plus the
///   texture itself) in the first frame of every push and again in the first
///   frame of every pop: a 57 ms and a 19 ms frame in a device trace. Its
///   layers are retained (the route's page is a repaint boundary under the
///   slide), so it is not painted again while it moves.
/// * The page that moves holds its glass back ([GlassHold]) until it has
///   landed, and from the moment it starts to leave. Two pages reading the
///   backdrop in one frame is either a second full-screen read, or the page
///   on top blurring what the app's backdrop group captured before that page
///   was painted.
///
/// So the frames of a slide have what the frame before it had: the glass of
/// the page underneath, on the target that frame was drawn with. A page with
/// no glass at all (settings) holds one filter that changes nothing while it
/// is at rest ([KBackdropKeep], in the app's backdrop group): without it the
/// engine frees that target a few frames after such a page lands and
/// allocates it again in the first frame of the way back.
class KinoraPageTransitionsBuilder extends PageTransitionsBuilder {
  const KinoraPageTransitionsBuilder();

  static const CupertinoPageTransitionsBuilder _cupertino = CupertinoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => _cupertino.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _cupertino.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => _cupertino.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Always there, so the page keeps the same widgets above it when a detail
    // page covers it (see KDetailRoute.delegatedTransition).
    return KUnderneath(
      route: route,
      child: _cupertino.buildTransitions<T>(
        route,
        context,
        animation,
        secondaryAnimation,
        KSlidePage(route: route, animation: animation, child: child),
      ),
    );
  }
}

/// A plain page route with the look's transition: the theme's
/// [KinoraPageTransitionsBuilder] where the theme has one (phones), and the
/// stock iOS slide everywhere else (TV and desktop, whose theme keeps the
/// platform's Material transition for its own routes).
PageRoute<T> kinoraPageRoute<T>(BuildContext context, WidgetBuilder builder, {RouteSettings? settings}) {
  final theme = Theme.of(context);
  if (theme.pageTransitionsTheme.builders[theme.platform] is KinoraPageTransitionsBuilder) {
    return MaterialPageRoute<T>(builder: builder, settings: settings);
  }
  return CupertinoPageRoute<T>(builder: builder, settings: settings);
}

/// The page of a route built with [KinoraPageTransitionsBuilder]: holds its
/// glass back while [animation] (the route's own: this page sliding in or
/// out) runs, and keeps the engine's backdrop target in use while the page is
/// at rest.
class KSlidePage extends StatefulWidget {
  const KSlidePage({super.key, required this.route, required this.animation, required this.child});

  final ModalRoute<dynamic> route;
  final Animation<double> animation;
  final Widget child;

  @override
  State<KSlidePage> createState() => _KSlidePageState();
}

class _KSlidePageState extends State<KSlidePage> {
  final ValueNotifier<bool> _keep = ValueNotifier<bool>(false);
  late ValueListenable<Object?> _cover = KUnderneath.coverOf(widget.route)..addListener(_onChange);
  bool _held = false;
  bool _reduced = false;
  bool _syncPending = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = KMotion.reduced(context);
    _held = _wantsHeld;
    _keep.value = _wantsKeep;
  }

  @override
  void didUpdateWidget(KSlidePage old) {
    super.didUpdateWidget(old);
    if (!identical(old.animation, widget.animation)) {
      old.animation.removeStatusListener(_onStatus);
      widget.animation.addStatusListener(_onStatus);
    }
    if (!identical(old.route, widget.route)) {
      _cover.removeListener(_onChange);
      _cover = KUnderneath.coverOf(widget.route)..addListener(_onChange);
    }
    _held = _wantsHeld;
    _keep.value = _wantsKeep;
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    _cover.removeListener(_onChange);
    _keep.dispose();
    super.dispose();
  }

  // Moving (a push, a pop, a back swipe under the finger): the page
  // underneath is in the frame, with its glass.
  bool get _wantsHeld => !_reduced && widget.animation.status.isAnimating;

  // At rest. Not under a detail page: that one draws this page from a
  // texture, and a backdrop filter in a texture's content is a backdrop
  // target of the texture's size, allocated when it is captured. It keeps
  // the target itself while it flies (KDetailRoute._warm).
  bool get _wantsKeep =>
      KDetailRoute.keepBackdropTargetWarm && !_reduced && widget.animation.status.isCompleted && _cover.value == null;

  void _onStatus(AnimationStatus status) => _onChange();

  void _onChange() {
    if (!mounted) return;
    // Told while the frame is being laid out or painted: after it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_syncPending) return;
      _syncPending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _syncPending = false;
        if (mounted) _sync();
      });
      SchedulerBinding.instance.ensureVisualUpdate();
      return;
    }
    _sync();
  }

  // Both switch in the frame the route's status changes in: the frame a page
  // lands in is the first one without the page underneath, and the frame a
  // pop starts in is the first one with it.
  void _sync() {
    _keep.value = _wantsKeep;
    final held = _wantsHeld;
    if (held != _held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    return GlassHold(
      held: _held,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          // Top centre: on screen wherever the slide has the page (it moves a
          // third of the screen to the side under another page).
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.topCenter,
                child: KBackdropKeep(on: _keep, backdropKey: BackdropGroup.of(context)?.backdropKey),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
