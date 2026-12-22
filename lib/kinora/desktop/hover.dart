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

/// Hover + focus + press wiring shared by the desktop controls (the sidebar's
/// rows, the library toolbar's tabs and icons): pointer cursor, a `hovered`
/// flag for the builder, Enter / Space activation and a 1.5 px white ring in
/// the shape of the control while it has the keyboard focus.
class KDesktopHover extends StatefulWidget {
  const KDesktopHover({
    super.key,
    required this.builder,
    this.onTap,
    this.enabled = true,
    this.semanticLabel,
    this.selected = false,
    this.shape = const StadiumBorder(),
    this.focusNode,
    this.autofocus = false,
  });

  final Widget Function(bool hovered) builder;
  final VoidCallback? onTap;
  final bool enabled;
  final String? semanticLabel;
  final bool selected;

  /// The control's outline, which the focus ring follows.
  final OutlinedBorder shape;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<KDesktopHover> createState() => _KDesktopHoverState();
}

class _KDesktopHoverState extends State<KDesktopHover> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.onTap != null;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      child: FocusableActionDetector(
        enabled: enabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: _focused
                  ? widget.shape.copyWith(side: const BorderSide(color: Color(0xCCFFFFFF), width: 1.5))
                  : widget.shape,
            ),
            child: widget.builder(_hovered),
          ),
        ),
      ),
    );
  }
}
