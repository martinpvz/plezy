import 'package:flutter/widgets.dart';

import 'motion.dart';
import 'phone_layout.dart';
import 'motion/bitmap_scale.dart';

/// Tap target that sinks slightly while pressed and springs back (iOS feel).
/// Interruptible: each press/release starts a spring from the current value.
///
/// The child is scaled as a bitmap ([KBitmapScale]), so its text is not
/// rasterised again at every scale of the spring. A child that contains real
/// glass keeps the plain transform: it has to go on reading what is behind it.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.hoverScale = 1,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;

  /// Desktop only: scale while the pointer is over the child (1: none).
  final double hoverScale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);
  bool _bitmap = false;
  bool _hovered = false;

  void _to(double v) {
    if (KMotion.reduced(context)) {
      _c.value = 1;
      return;
    }
    KMotion.animateTo(_c, v, spring: KMotion.snappy, velocity: _c.velocity);
  }

  void _press() {
    // Looked up once per press, while the child is still at rest.
    _bitmap = !kReadsBackdrop(context.findRenderObject());
    _to(widget.pressedScale);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null || widget.onLongPress != null;
    final button = _buildButton(context);
    // Desktop: the pointer cursor over a tappable.
    if (tappable && kinoraDesktop(context)) {
      if (widget.hoverScale == 1) return MouseRegion(cursor: SystemMouseCursors.click, child: button);
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedScale(
          scale: _hovered ? widget.hoverScale : 1,
          duration: KMotion.d(context, const Duration(milliseconds: 140)),
          curve: Curves.easeOut,
          child: button,
        ),
      );
    }
    return button;
  }

  Widget _buildButton(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(),
      onTapUp: (_) => _to(1),
      onTapCancel: () => _to(1),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => KBitmapScale(scale: kRestingScale(_c), bitmap: _bitmap, child: child),
        child: widget.child,
      ),
    );
  }
}
