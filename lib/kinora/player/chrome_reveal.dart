import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../motion/bitmap_scale.dart';
import 'player_glass.dart';

/// Show/hide transition for the touch player chrome.
///
/// Drop-in for the `AnimatedOpacity` the controls used: [visible] flips the
/// target and [onEnd] fires once a fade actually completes (never for an
/// interrupted one), which the owner uses to unmount the chrome — so a hidden
/// chrome leaves the tree and no glass keeps sampling the video backdrop.
///
/// Two channels, both interruptible (they restart from the current value and
/// velocity on every flip):
/// * opacity — a short eased fade whose length gates [onEnd];
/// * reveal — a spring exposed to descendants through [PlayerChromeReveal.of],
///   which groups use for a slight slide/scale ([PlayerRevealMotion]).
class PlayerChromeFade extends StatefulWidget {
  const PlayerChromeFade({
    super.key,
    required this.visible,
    required this.child,
    this.onEnd,
    this.fadeIn = const Duration(milliseconds: 200),
    this.fadeOut = const Duration(milliseconds: 200),
  });

  final bool visible;
  final VoidCallback? onEnd;
  final Duration fadeIn;
  final Duration fadeOut;
  final Widget child;

  @override
  State<PlayerChromeFade> createState() => _PlayerChromeFadeState();
}

class _PlayerChromeFadeState extends State<PlayerChromeFade> with TickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(vsync: this, value: widget.visible ? 1 : 0);
  late final AnimationController _reveal = AnimationController.unbounded(vsync: this, value: widget.visible ? 1 : 0);
  int _generation = 0;

  @override
  void didUpdateWidget(PlayerChromeFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    final generation = ++_generation;
    final reduced = KMotion.reduced(context);

    _fade
        .animateTo(
          target,
          duration: widget.visible ? widget.fadeIn : widget.fadeOut,
          curve: widget.visible ? KMotion.easeOut : Curves.easeOut,
        )
        .then((_) {
          // TickerFuture only completes for an animation that ran to its end;
          // a flip mid-fade cancels it, and the generation guards re-entry.
          if (mounted && generation == _generation) widget.onEnd?.call();
        });

    if (reduced) {
      _reveal.value = target;
    } else {
      KMotion.animateTo(
        _reveal,
        target,
        spring: widget.visible ? KMotion.snappy : KMotion.smooth,
        velocity: _reveal.velocity,
      );
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PlayerChromeReveal(
      animation: _reveal,
      child: FadeTransition(opacity: _fade, child: widget.child),
    );
  }
}

/// Exposes the chrome reveal spring (0 hidden → 1 shown, may overshoot).
class PlayerChromeReveal extends InheritedWidget {
  const PlayerChromeReveal({super.key, required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerChromeReveal>()?.animation ?? kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(PlayerChromeReveal oldWidget) => oldWidget.animation != animation;
}

/// Slides by [offset] and scales from [scale] while the chrome is hidden,
/// settling at identity as the reveal spring reaches 1.
class PlayerRevealMotion extends StatelessWidget {
  const PlayerRevealMotion({super.key, this.offset = Offset.zero, this.scale = 1, required this.child});

  final Offset offset;
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reveal = PlayerChromeReveal.of(context);
    return AnimatedBuilder(
      animation: reveal,
      child: child,
      builder: (context, child) {
        // Always the same two wrappers so the child never re-parents; an
        // identity/translation-only Transform paints without a layer.
        final hidden = 1 - reveal.value;
        // Exactly 1 next to rest: the spring stops within its tolerance.
        final raw = 1 + (scale - 1) * hidden;
        final s = (raw - 1).abs() < 0.001 ? 1.0 : raw;
        return Transform.translate(
          offset: offset * hidden,
          // As a bitmap while it moves (it is inside the chrome's fade layer
          // anyway), so labels and icons are not rasterised at every scale
          // of the spring each time the chrome shows or hides. Not where the
          // glass reads the video behind it: the filter's layer has none.
          child: KBitmapScale(scale: s, bitmap: !kPlayerGlassReadsVideo, child: child),
        );
      },
    );
  }
}
