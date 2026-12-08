import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'detail_route.dart' show KUnderneath;
import 'motion.dart';

/// iOS-style push/pop (with the edge back swipe) for every plain page route on
/// phones, where the page that slides away underneath is drawn from a texture.
///
/// The Cupertino transition moves two full pages at once. The incoming page
/// has to stay live (its content is still arriving), but the page underneath
/// is settled: painting it again on every frame of the slide means its whole
/// layer tree and every glass control on it (the tab bar, back and avatar
/// circles: one backdrop read and blur each, per frame). As a snapshot it is a
/// single textured quad, whatever the page holds.
///
/// It goes live again the moment the slide ends, or earlier if the user
/// touches it while the page above is still on its way out (otherwise that
/// touch would scroll a list hidden under a frozen picture).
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
        KSlideUnderSnapshot(animation: secondaryAnimation, enabled: route.allowSnapshotting, child: child),
      ),
    );
  }
}

/// Draws [child] from a snapshot texture while [animation] (the secondary
/// animation of its route: another page sliding over it or off it) is running.
class KSlideUnderSnapshot extends StatefulWidget {
  const KSlideUnderSnapshot({super.key, required this.animation, required this.child, this.enabled = true});

  final Animation<double> animation;
  final bool enabled;
  final Widget child;

  @override
  State<KSlideUnderSnapshot> createState() => _KSlideUnderSnapshotState();
}

class _KSlideUnderSnapshotState extends State<KSlideUnderSnapshot> {
  final SnapshotController _controller = SnapshotController();
  bool _touched = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = KMotion.reduced(context);
    _sync();
  }

  @override
  void didUpdateWidget(KSlideUnderSnapshot old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation) {
      old.animation.removeStatusListener(_onStatus);
      widget.animation.addStatusListener(_onStatus);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (!status.isAnimating) _touched = false;
    _sync();
  }

  void _sync() {
    _controller.allowSnapshotting = widget.enabled && !_reduced && !_touched && widget.animation.status.isAnimating;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_touched || !_controller.allowSnapshotting) return;
    _touched = true;
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      child: SnapshotWidget(
        controller: _controller,
        mode: SnapshotMode.permissive,
        autoresize: true,
        painter: _painter,
        child: widget.child,
      ),
    );
  }

  static final _BilinearSnapshotPainter _painter = _BilinearSnapshotPainter();
}

/// Paints the snapshot 1:1 (it only slides); low filtering covers a
/// fractional device-pixel offset mid-slide.
class _BilinearSnapshotPainter extends SnapshotPainter {
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(PaintingContext context, Offset offset, Size size, PaintingContextCallback painter) {
    painter(context, offset);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(image, Offset.zero & sourceSize, offset & size, _paint);
  }

  @override
  bool shouldRepaint(_BilinearSnapshotPainter oldPainter) => false;
}
