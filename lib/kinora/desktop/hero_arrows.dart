import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'geometry.dart';

/// Previous / next glass rings of the home hero carousel, shown on desktop
/// while the pointer is over the hero. They page [controller] (wrapping at
/// both ends) and clear the sidebar on the start side.
class KHeroArrows extends StatefulWidget {
  const KHeroArrows({super.key, required this.controller, required this.itemCount});

  final PageController controller;
  final int itemCount;

  @override
  State<KHeroArrows> createState() => _KHeroArrowsState();
}

class _KHeroArrowsState extends State<KHeroArrows> {
  bool _hovered = false;

  void _go(int delta) {
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final current = (controller.page ?? 0).round();
    final target = (current + delta) % widget.itemCount;
    controller.animateToPage(
      target < 0 ? target + widget.itemCount : target,
      duration: KMotion.slow,
      curve: Curves.easeInOutCubicEmphasized,
    );
  }

  Widget _ring(IconData icon, String label, int delta) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      onTap: () => _go(delta),
      child: GlassCircle(size: 44, child: AppIcon(icon, size: 22, fill: 0, weight: 700, color: KColors.text)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final inset = kinoraSidebarInset(context);
    return Positioned.fill(
      child: MouseRegion(
        opaque: false,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedOpacity(
          opacity: _hovered ? 1 : 0,
          duration: KMotion.fast,
          child: IgnorePointer(
            ignoring: !_hovered,
            child: Stack(
              children: [
                PositionedDirectional(
                  start: inset + 16,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _ring(
                      Symbols.chevron_left_rounded,
                      MaterialLocalizations.of(context).previousPageTooltip,
                      -1,
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: 24,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _ring(Symbols.chevron_right_rounded, MaterialLocalizations.of(context).nextPageTooltip, 1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
