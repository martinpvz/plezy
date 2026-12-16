import 'package:flutter/material.dart';

import '../motion.dart';
import '../phone_layout.dart';

/// Desktop hover feedback for a card: scales up to [scale] with a soft shadow
/// while the pointer is over it, and shows the pointer cursor.
///
/// Cheap by design: one [MouseRegion], a transform (no layer) and a box
/// shadow; the shadow is only built while hovered. On phones, tablets and TVs
/// (no [kinoraDesktop]) it is [child] itself.
class KHoverLift extends StatefulWidget {
  const KHoverLift({super.key, required this.child, this.scale = 1.05, this.radius = 14});

  final Widget child;
  final double scale;
  final double radius;

  @override
  State<KHoverLift> createState() => _KHoverLiftState();
}

class _KHoverLiftState extends State<KHoverLift> {
  bool _hovered = false;

  void _set(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!kinoraDesktop(context)) return widget.child;
    final reduced = KMotion.reduced(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _set(true),
      onExit: (_) => _set(false),
      child: AnimatedScale(
        scale: _hovered ? widget.scale : 1,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 250),
        curve: const Cubic(.2, .8, .2, 1),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: _hovered
                ? const [BoxShadow(color: Color(0x99000000), blurRadius: 36, offset: Offset(0, 16))]
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
