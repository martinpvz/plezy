import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../motion/bitmap_scale.dart';

/// Press feedback for surfaces that already own their gestures (cards with
/// tap, long-press, context menus and D-pad focus wrappers).
///
/// Unlike [Pressable] it never enters the gesture arena: it only listens to
/// raw pointer events, so the child's own [GestureDetector]s keep winning
/// taps and long-presses exactly as before. The card sinks once the finger has
/// rested on it for [pressDelay] and springs back on release, on cancel, or as
/// soon as the finger starts to scroll the row. The spring controller is
/// created on the first press, so a grid of idle cards costs nothing beyond a
/// transform at 1.0.
///
/// The delay (as iOS delays highlights inside scroll views) keeps scrolling
/// free of it: nearly every scroll starts with a finger on a card, and
/// sinking it for the few frames before the drag is recognised ran a scale
/// spring on that card for the first ~300 ms of the scroll. Besides the
/// animation itself, scaled text is rasterised again at every new scale, so
/// each scroll also left a few hundred one-off glyphs in the glyph atlas.
///
/// For the same reason a card that does sink is scaled as a bitmap
/// ([KBitmapScale]): its title, caption and badges are not rasterised again at
/// each scale of the spring. A child with real glass in it (the avatar ring)
/// keeps the plain transform, so it goes on reading what is behind it.
class KPressScale extends StatefulWidget {
  const KPressScale({super.key, required this.child, this.enabled = true, this.pressedScale = 0.96});

  /// How long the finger rests before the card sinks. Scrolls and quick taps
  /// (which leave the screen anyway) end before it.
  static const Duration pressDelay = Duration(milliseconds: 90);

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<KPressScale> createState() => _KPressScaleState();
}

class _KPressScaleState extends State<KPressScale> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _bitmap = false;
  Offset? _downAt;
  Timer? _pressTimer;

  AnimationController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final created = AnimationController.unbounded(vsync: this, value: 1);
    // The builder must start listening to the new controller.
    setState(() => _controller = created);
    return created;
  }

  void _to(double target) {
    if (KMotion.reduced(context)) {
      _controller?.value = 1;
      return;
    }
    final c = _ensureController();
    KMotion.animateTo(c, target, spring: KMotion.snappy, velocity: c.velocity);
  }

  void _onDown(PointerDownEvent event) {
    if (!widget.enabled || (event.buttons & kPrimaryButton) == 0) return;
    _downAt = event.position;
    _pressTimer?.cancel();
    _pressTimer = Timer(KPressScale.pressDelay, () {
      _pressTimer = null;
      if (!mounted || _downAt == null) return;
      // Looked up once per press, while the card is still at rest.
      _bitmap = !kReadsBackdrop(context.findRenderObject());
      _to(widget.pressedScale);
    });
  }

  void _onMove(PointerMoveEvent event) {
    final down = _downAt;
    if (down == null) return;
    // A drag is a scroll, not a press: release immediately.
    if ((event.position - down).distance > kTouchSlop) _release();
  }

  void _release() {
    if (_downAt == null) return;
    _downAt = null;
    final pending = _pressTimer;
    _pressTimer = null;
    if (pending != null) {
      // Never sank: nothing to spring back.
      pending.cancel();
      return;
    }
    _to(1);
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      // Same widget shape with or without a controller: the card keeps its
      // state when the first press creates it.
      child: AnimatedBuilder(
        animation: _controller ?? kAlwaysCompleteAnimation,
        builder: (context, child) {
          final controller = _controller;
          return KBitmapScale(scale: controller == null ? 1 : kRestingScale(controller), bitmap: _bitmap, child: child);
        },
        child: widget.child,
      ),
    );
  }
}
