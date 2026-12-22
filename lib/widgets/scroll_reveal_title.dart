import 'package:flutter/material.dart';

import '../kinora/phone_layout.dart';

/// Builds with how far (0–1) a header text has scrolled under the top bar: 0
/// while its top edge is below the bar, 1 once its first line is [distance] px
/// past it. [anchor] is the key of that text.
///
/// The text's place in the scrolled content is measured after layout (and again
/// whenever this rebuilds, so a new text scale or window size is picked up);
/// the scroll offset then moves it, so the answer is right in the same frame
/// as the scroll, before the render tree has caught up with it. Until the first
/// measurement the text counts as not yet scrolled away.
class ScrollRevealBuilder extends StatefulWidget {
  const ScrollRevealBuilder({
    super.key,
    required this.controller,
    required this.anchor,
    required this.builder,
    this.child,
    this.distance = 32,
  });

  final ScrollController controller;
  final GlobalKey anchor;
  final double distance;
  final Widget? child;
  final Widget Function(BuildContext context, double progress, Widget? child) builder;

  @override
  State<ScrollRevealBuilder> createState() => _ScrollRevealBuilderState();
}

class _ScrollRevealBuilderState extends State<ScrollRevealBuilder> {
  /// Distance of the text's top edge below the scroll view's top at offset 0.
  double? _contentTop;

  double get _offset =>
      widget.controller.hasClients && widget.controller.positions.length == 1 ? widget.controller.offset : 0.0;

  void _measure() {
    if (!mounted) return;
    final box = widget.anchor.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final double top;
    try {
      top = box.localToGlobal(Offset.zero).dy + _offset;
    } on AssertionError {
      // A page that is still flying in has boxes that are not laid out yet.
      return;
    }
    final known = _contentTop;
    if (known == null || (known - top).abs() > 0.5) setState(() => _contentTop = top);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      child: widget.child,
      builder: (context, child) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        final top = _contentTop;
        final barBottom = MediaQuery.paddingOf(context).top + kToolbarHeight;
        // [_contentTop] is measured from the top of the window, which is where
        // the scroll view starts under the pinned bar.
        final progress = top == null ? 0.0 : ((barBottom + 8 - (top - _offset)) / widget.distance).clamp(0.0, 1.0);
        return widget.builder(context, progress, child);
      },
    );
  }
}

/// App bar title for a page whose header already shows the same name: on the
/// Kinora look it stays hidden at rest and fades in once [controller] has
/// scrolled [start] px (the header text is under the bar by then), like the
/// collapsed title of the settings pages. Plezy's layouts keep the plain title.
///
/// With [anchor] (the key of the header's own title) it fades in as that text
/// slides under the bar instead of at a fixed offset, so a long title that
/// wraps onto several lines hands over as its first line leaves.
class ScrollRevealTitle extends StatelessWidget {
  const ScrollRevealTitle({
    super.key,
    required this.controller,
    required this.child,
    this.start = 60,
    this.distance = 40,
    this.anchor,
  });

  final ScrollController controller;
  final Widget child;

  /// Scroll offset where the title starts to appear (without [anchor]).
  final double start;

  /// Scroll distance over which it goes from hidden to fully visible.
  final double distance;

  /// Key of the header text that this title takes over from.
  final GlobalKey? anchor;

  @override
  Widget build(BuildContext context) {
    if (!kinoraPhoneLayout(context)) return child;
    final key = anchor;
    if (key != null) {
      return ScrollRevealBuilder(
        controller: controller,
        anchor: key,
        child: child,
        builder: (context, progress, child) => Opacity(opacity: progress, child: child),
      );
    }
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, child) {
        final offset = controller.hasClients && controller.positions.length == 1 ? controller.offset : 0.0;
        return Opacity(opacity: ((offset - start) / distance).clamp(0.0, 1.0), child: child);
      },
    );
  }
}
