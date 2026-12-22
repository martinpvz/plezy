import 'package:flutter/material.dart';
import '../desktop/geometry.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../kinora.dart';
import '../phone_layout.dart';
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

class _KSearchDockFieldState extends State<KSearchDockField> with SingleTickerProviderStateMixin {
  /// 0 = collapsed into the dock circle, 1 = fully expanded.
  late final AnimationController _reveal = AnimationController.unbounded(vsync: this, value: 0);

  bool _wasActive = false;

  /// The tab went inactive because a page was pushed above it (its route is no
  /// longer the current one), not because another tab was selected.
  bool _coveredByPage = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = KMotion.reduced(context);

    // TickerMode flips when the main shell shows/hides this tab: replay the
    // reveal each time another tab hands it over (interruptible spring). It
    // also flips when a page is pushed above the shell and popped again; the
    // field was on screen under that page all along and must not grow back
    // out of the circle on return.
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_wasActive) {
      if (_coveredByPage && (_reveal.value - 1).abs() < 0.001) {
        // Back from a page above: as it was.
      } else if (reduced) {
        _reveal.value = 1;
      } else {
        _reveal.value = 0;
        KMotion.animateTo(_reveal, 1, spring: KMotion.bouncy);
      }
      _coveredByPage = false;
    } else if (!active && _wasActive) {
      _coveredByPage = !(ModalRoute.of(context)?.isCurrent ?? true);
      if (!_coveredByPage) {
        _reveal.stop();
        _reveal.value = 0;
      }
    }
    _wasActive = active;
  }

  @override
  void dispose() {
    _reveal.dispose();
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
    final barBottom = KShellGeometry.barBottom(context);
    // Phones: the field fills the rest of the row, from [KSearchDockMetrics.left]
    // to [KSearchDockMetrics.edge]. Tablets: a capped field, with the Home
    // circle beside it, centred as a pair (the same place the tab capsule and
    // its Search circle sit, so the morph lines up).
    var start = KSearchDockMetrics.left;
    var end = KSearchDockMetrics.edge;
    double? sideStartOverride;
    if (kinoraDesktop(context)) {
      // No tab bar to morph from: a capped field centred in what the sidebar
      // leaves, at the bottom.
      final inset = kinoraSidebarInset(context);
      final available = MediaQuery.sizeOf(context).width - inset - sides.right;
      final width = (available - 2 * KSpace.screenH).clamp(0.0, KTablet.searchFieldMaxWidth);
      start = (available - width) / 2;
      end = start;
      sideStartOverride = inset;
    } else if (kinoraTablet(context)) {
      final available = MediaQuery.sizeOf(context).width - sides.left - sides.right;
      final inset = KShellGeometry.searchDockInset(context, available);
      start = inset + KSearchDockMetrics.circle + KSearchDockMetrics.gap;
      end = inset;
    }
    return AnimatedBuilder(
      animation: _reveal,
      builder: (context, child) {
        final v = _reveal.value;
        final clamped = v.clamp(0.0, 1.0);
        final stretched = Transform(
          alignment: Alignment.centerRight,
          // A spring overshoot reads as a slight stretch toward the dock.
          transform: Matrix4.diagonal3Values(v > 1 ? 1 + (v - 1) * 0.05 : 1, 1, 1),
          // While the reveal moves, the field's glass is the flat fill: its
          // blurred area would change size on every frame (and with it the
          // render targets the engine reuses only at an exact size). At rest
          // the real glass is back, easing in from the flat tint.
          child: GlassHold(held: (v - 1).abs() > 0.001 || _reveal.isAnimating, child: child!),
        );
        return PositionedDirectional(
          start: start + (sideStartOverride ?? sideStart),
          end: end + sideEnd,
          bottom: barBottom,
          height: KSearchDockMetrics.height,
          // Keep ClipRRect permanently mounted so TextField never unmounts when
          // the spring crosses 1.0 (unmounting closes Android IME mid-rise).
          child: ClipRRect(
            clipper: _RevealClipper(clamped),
            clipBehavior: clamped >= 0.999 ? Clip.none : Clip.antiAlias,
            child: stretched,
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
