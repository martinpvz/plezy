import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../kinora.dart';
import '../shell/geometry.dart';

/// Geometry of the Search field beside the collapsed tab bar (a single glass
/// circle at the bottom-start). Derived from [KShellGeometry], which owns it.
class KSearchDockMetrics {
  KSearchDockMetrics._();
  static const double edge = KShellGeometry.side;
  static const double circle = KShellGeometry.circle;
  static const double gap = KShellGeometry.searchFieldStart - KShellGeometry.side - KShellGeometry.circle;
  static const double height = KShellGeometry.searchFieldHeight;
  static const double bottom = KShellGeometry.bottomGap;

  static const double left = KShellGeometry.searchFieldStart;
}

/// iOS 26 Apple TV style bottom search field: a glass capsule beside the
/// collapsed tab bar circle. It grows out of the circle's side when the Search
/// tab becomes active (clip reveal on a spring, the canvas `kfield`
/// animation) and rides on top of the keyboard with a spring.
///
/// Must be placed in a [Stack] that fills the screen body; it positions
/// itself.
class KSearchDockField extends StatefulWidget {
  const KSearchDockField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final ValueChanged<String>? onSubmitted;

  @override
  State<KSearchDockField> createState() => _KSearchDockFieldState();
}

class _KSearchDockFieldState extends State<KSearchDockField> with TickerProviderStateMixin {
  /// 0 = collapsed into the dock circle, 1 = fully expanded.
  late final AnimationController _reveal = AnimationController.unbounded(vsync: this, value: 0);

  /// Distance of the field's bottom edge from the bottom of the body.
  late final AnimationController _lift = AnimationController.unbounded(vsync: this, value: -1);

  bool _wasActive = false;
  double _liftTarget = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = KMotion.reduced(context);

    // TickerMode flips when the main shell shows/hides this tab: replay the
    // reveal each time the tab becomes active (interruptible spring).
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_wasActive) {
      if (reduced) {
        _reveal.value = 1;
      } else {
        _reveal.value = 0;
        KMotion.animateTo(_reveal, 1, spring: KMotion.bouncy);
      }
    } else if (!active && _wasActive) {
      _reveal.stop();
      _reveal.value = 0;
    }
    _wasActive = active;

    final target = _computeLiftTarget(context);
    if (target != _liftTarget) {
      final first = _liftTarget < 0;
      _liftTarget = target;
      // A keyboard the system animates moves the inset a little every frame:
      // follow it exactly so the field stays level with the shell's circle.
      // A jump (keyboard shown/hidden at once) springs.
      final step = (target - _lift.value).abs();
      if (first || reduced || !active || (step < 60 && !_lift.isAnimating)) {
        _lift.value = target;
      } else {
        KMotion.animateTo(_lift, target, spring: KMotion.smooth, velocity: _lift.velocity);
      }
    }
  }

  /// Same bottom offset as the shell's circle (the shell folds the keyboard
  /// into it), so the field and the circle always share a baseline.
  double _computeLiftTarget(BuildContext context) => KShellGeometry.barBottom(context);

  @override
  void dispose() {
    _reveal.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.clear();
    widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final field = RepaintBoundary(
      child: SizedBox(
        height: KSearchDockMetrics.height,
        child: GlassSurface.nav(
          child: Padding(
            padding: const EdgeInsets.only(left: 18, right: 6),
            child: Row(
              children: [
                const Icon(Symbols.search_rounded, size: 22, weight: 600, color: Color(0xBFFFFFFF)),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    textInputAction: TextInputAction.search,
                    onSubmitted: widget.onSubmitted,
                    cursorColor: KColors.text,
                    style: KText.body.copyWith(fontSize: 17, height: 1.2),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      hintText: widget.hintText,
                      hintStyle: KText.body.copyWith(fontSize: 17, height: 1.2, color: KColors.textTertiary),
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (context, value, _) {
                    final hasText = value.text.isNotEmpty;
                    return AnimatedSwitcher(
                      duration: KMotion.d(context, KMotion.fast),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: hasText
                          ? Semantics(
                              key: const ValueKey('clear'),
                              button: true,
                              label: MaterialLocalizations.of(context).deleteButtonTooltip,
                              child: Pressable(
                                onTap: _clear,
                                child: const SizedBox.square(
                                  dimension: 44,
                                  child: Center(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(color: Color(0x40FFFFFF), shape: BoxShape.circle),
                                      child: Padding(
                                        padding: EdgeInsets.all(3),
                                        child: Icon(Symbols.close_rounded, size: 14, weight: 700, color: KColors.text),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox(key: ValueKey('empty'), width: 12),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Side cutouts of a rotated phone, like the shell's bar.
    final sides = MediaQuery.viewPaddingOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sideStart = rtl ? sides.right : sides.left;
    final sideEnd = rtl ? sides.left : sides.right;
    return AnimatedBuilder(
      animation: Listenable.merge([_reveal, _lift]),
      builder: (context, child) {
        final v = _reveal.value;
        final clamped = v.clamp(0.0, 1.0);
        final stretched = Transform(
          alignment: Alignment.centerRight,
          // A spring overshoot reads as a slight stretch toward the dock.
          transform: Matrix4.diagonal3Values(v > 1 ? 1 + (v - 1) * 0.05 : 1, 1, 1),
          child: child,
        );
        return PositionedDirectional(
          start: KSearchDockMetrics.left + sideStart,
          end: KSearchDockMetrics.edge + sideEnd,
          bottom: _lift.value,
          height: KSearchDockMetrics.height,
          child: Opacity(
            opacity: 0.6 + 0.4 * clamped,
            // Unclipped once settled so the glass shadow can spill out.
            child: clamped >= 0.999 ? stretched : ClipRRect(clipper: _RevealClipper(clamped), child: stretched),
          ),
        );
      },
      child: field,
    );
  }
}

/// Reveals the field from its right edge (a circle-sized capsule) to full
/// width, keeping the capsule's rounded ends (canvas `clip-path ... round`).
class _RevealClipper extends CustomClipper<RRect> {
  _RevealClipper(this.t);
  final double t;

  @override
  RRect getClip(Size size) {
    final collapsed = (size.width - size.height).clamp(0.0, size.width);
    return RRect.fromLTRBR(collapsed * (1 - t), 0, size.width, size.height, Radius.circular(size.height / 2));
  }

  @override
  bool shouldReclip(_RevealClipper old) => old.t != t;
}
