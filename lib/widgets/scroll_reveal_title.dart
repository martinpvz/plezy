import 'package:flutter/widgets.dart';

import '../kinora/phone_layout.dart';

/// App bar title for a page whose header already shows the same name: on the
/// Kinora look it stays hidden at rest and fades in once [controller] has
/// scrolled [start] px (the header text is under the bar by then), like the
/// collapsed title of the settings pages. Plezy's layouts keep the plain title.
class ScrollRevealTitle extends StatelessWidget {
  const ScrollRevealTitle({
    super.key,
    required this.controller,
    required this.child,
    this.start = 60,
    this.distance = 40,
  });

  final ScrollController controller;
  final Widget child;

  /// Scroll offset where the title starts to appear.
  final double start;

  /// Scroll distance over which it goes from hidden to fully visible.
  final double distance;

  @override
  Widget build(BuildContext context) {
    if (!kinoraPhoneLayout(context)) return child;
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, child) {
        final offset = controller.hasClients && controller.positions.length == 1 ? controller.offset : 0.0;
        final progress = ((offset - start) / distance).clamp(0.0, 1.0);
        return Opacity(opacity: progress, child: child);
      },
    );
  }
}
