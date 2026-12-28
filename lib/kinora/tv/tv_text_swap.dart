import 'package:flutter/widgets.dart';

import '../motion.dart';

/// Changes what it shows without ever drawing two texts over each other: the old [child] fades out, then the new
/// one fades in. A plain AnimatedSwitcher overlays both, and halfway two titles are readable at once.
///
/// The child is told apart by its key (or type), as in an AnimatedSwitcher. A child that arrives while the old one is
/// still leaving simply takes the place of the one that was waiting. Opacity only: nothing is laid out per frame.
class KTvTextSwap extends StatefulWidget {
  const KTvTextSwap({
    super.key,
    required this.child,
    this.outDuration = const Duration(milliseconds: 90),
    this.inDuration = const Duration(milliseconds: 220),
  });

  final Widget child;
  final Duration outDuration;
  final Duration inDuration;

  @override
  State<KTvTextSwap> createState() => _KTvTextSwapState();
}

class _KTvTextSwapState extends State<KTvTextSwap> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.inDuration,
    reverseDuration: widget.outDuration,
    value: 1,
  )..addStatusListener(_onStatus);
  late final CurvedAnimation _opacity = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeOut,
  );

  /// What is on screen: the old child until it has faded out.
  late Widget _shown = widget.child;

  @override
  void didUpdateWidget(KTvTextSwap old) {
    super.didUpdateWidget(old);
    _c
      ..duration = widget.inDuration
      ..reverseDuration = widget.outDuration;
    if (Widget.canUpdate(_shown, widget.child)) {
      _shown = widget.child;
      // Back to what was leaving: it comes back instead of finishing its way out.
      if (_c.status == AnimationStatus.reverse) _c.forward();
      return;
    }
    if (KMotion.reduced(context)) {
      _shown = widget.child;
      _c.value = 1;
      return;
    }
    if (_c.status != AnimationStatus.reverse) _c.reverse();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !mounted) return;
    setState(() => _shown = widget.child);
    _c.forward();
  }

  @override
  void dispose() {
    _opacity.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: _shown);
}
