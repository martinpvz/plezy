import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';

/// Press feedback for surfaces that already own their gestures (cards with
/// tap, long-press, context menus and D-pad focus wrappers).
///
/// Unlike [Pressable] it never enters the gesture arena: it only listens to
/// raw pointer events, so the child's own [GestureDetector]s keep winning
/// taps and long-presses exactly as before. The card sinks on touch-down and
/// springs back on release, on cancel, or as soon as the finger starts to
/// scroll the row. The spring controller is created on the first press, so
/// a grid of idle cards costs nothing beyond a [ScaleTransition] at 1.0.
class KPressScale extends StatefulWidget {
  const KPressScale({super.key, required this.child, this.enabled = true, this.pressedScale = 0.96});

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<KPressScale> createState() => _KPressScaleState();
}

class _KPressScaleState extends State<KPressScale> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Offset? _downAt;

  AnimationController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final created = AnimationController.unbounded(vsync: this, value: 1);
    // ScaleTransition must start listening to the new controller.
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
    _to(widget.pressedScale);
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
    _to(1);
  }

  @override
  void dispose() {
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
      child: ScaleTransition(scale: _controller ?? kAlwaysCompleteAnimation, child: widget.child),
    );
  }
}
