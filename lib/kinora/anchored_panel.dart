import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'glass.dart';

/// Where the desktop's anchored glass panel goes: above the button that opened it (below when there is no room
/// above), its right edge on the button group's right edge (or its left edge on the button's own left edge),
/// kept 12 px inside the window and never taller than the window less 24 px.
class KAnchoredPanelLayout {
  const KAnchoredPanelLayout({required this.anchor, this.alignEnd = true});

  /// The opening button (or button group), in the layer's own coordinates.
  final Rect anchor;

  /// True: the panel's right edge is the anchor's right edge. False: its left edge is the anchor's left edge.
  final bool alignEnd;

  static const double width = 360;
  static const double margin = 12;
  static const double gap = 10;

  double panelWidth(Size window) => math.min(width, math.max(0, window.width - 2 * margin));

  bool _above(Size window) {
    final above = anchor.top - gap - margin;
    final below = window.height - anchor.bottom - gap - margin;
    return above >= math.min(below, 320) || above >= below;
  }

  /// The tallest the panel may be: the room on its side of the button, and never more than the window less 24 px.
  double maxHeight(Size window) {
    final room = _above(window) ? anchor.top - gap - margin : window.height - anchor.bottom - gap - margin;
    return math.max(0, math.min(window.height - 2 * margin, room));
  }

  Offset position(Size window, Size panel) {
    final left = alignEnd ? anchor.right - panel.width : anchor.left;
    final x = left.clamp(margin, math.max(margin, window.width - margin - panel.width)).toDouble();
    final y = _above(window) ? anchor.top - gap - panel.height : anchor.bottom + gap;
    return Offset(x, y.clamp(margin, math.max(margin, window.height - margin - panel.height)).toDouble());
  }

  /// Where the panel grows from, for its scale-in.
  Alignment origin(Size window) {
    final above = _above(window);
    return Alignment(alignEnd ? 1 : -1, above ? 1 : -1);
  }
}

class KAnchoredPanelDelegate extends SingleChildLayoutDelegate {
  const KAnchoredPanelDelegate(this.layout);

  final KAnchoredPanelLayout layout;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final w = layout.panelWidth(constraints.biggest);
    return BoxConstraints(minWidth: w, maxWidth: w, maxHeight: layout.maxHeight(constraints.biggest));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => layout.position(size, childSize);

  @override
  bool shouldRelayout(KAnchoredPanelDelegate old) =>
      old.layout.anchor != layout.anchor || old.layout.alignEnd != layout.alignEnd;
}

/// The panel's grey glass: one backdrop filter, a rim and a soft shadow around it. The pages inside draw their own
/// grouped rows on top.
class KAnchoredPanelSurface extends StatelessWidget {
  const KAnchoredPanelSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      tint: const Color(0xB31C1C20),
      child: ClipRRect(borderRadius: const BorderRadius.all(Radius.circular(22)), child: child),
    );
  }
}
