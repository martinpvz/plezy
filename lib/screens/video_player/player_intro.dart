import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../kinora/motion.dart';

/// Two stills of the page that launched the player, drawn above the video
/// until it has a first frame and then dissolved: [foreground] (logo, text,
/// buttons, transparent) first, [backdrop] (artwork and scrims) after it, so
/// the film appears to be playing behind the page and the page melts away.
///
/// Owns the images: [dispose] is idempotent and releases them.
class PlayerIntro {
  PlayerIntro({required this.backdrop, required this.foreground});

  final ui.Image backdrop;
  final ui.Image foreground;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    backdrop.dispose();
    foreground.dispose();
  }
}

/// How long the dissolve takes once the first frame is on screen.
const Duration kPlayerIntroDissolve = Duration(milliseconds: 2600);

/// Gives up waiting for the first frame after this long, so a stuck open can
/// never hide the player's own loading / failure surface behind the stills.
const Duration kPlayerIntroPatience = Duration(seconds: 20);

/// Covers the player with [PlayerIntro] until [ready] turns true, then fades it
/// out. Paints only; never takes focus or pointer events.
class PlayerIntroOverlay extends StatefulWidget {
  const PlayerIntroOverlay({
    super.key,
    required this.intro,
    required this.ready,
    this.failed = false,
    this.dissolve = kPlayerIntroDissolve,
    this.patience = kPlayerIntroPatience,
  });

  final PlayerIntro intro;

  /// True once the video shows its first frame.
  final ValueListenable<bool> ready;

  /// True once the player shows its failure surface: the stills fade at once
  /// so the error and its Retry button are never hidden behind them.
  final bool failed;
  final Duration dissolve;
  final Duration patience;

  @override
  State<PlayerIntroOverlay> createState() => _PlayerIntroOverlayState();
}

class _PlayerIntroOverlayState extends State<PlayerIntroOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(vsync: this, duration: widget.dissolve);
  late final Animation<double> _foregroundOpacity = ReverseAnimation(
    CurvedAnimation(
      parent: _reveal,
      curve: const Interval(0, 0.5, curve: Curves.easeInOut),
    ),
  );
  late final Animation<double> _backdropOpacity = ReverseAnimation(
    CurvedAnimation(
      parent: _reveal,
      curve: const Interval(0.3, 1, curve: Curves.easeInOut),
    ),
  );
  Timer? _patience;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    widget.ready.addListener(_onReady);
    _reveal.addStatusListener(_onRevealStatus);
    _patience = Timer(widget.patience, _start);
    // Both read KMotion (a MediaQuery lookup), which initState may not do.
    if (widget.failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fail());
    } else if (widget.ready.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onReady());
    }
  }

  @override
  void didUpdateWidget(PlayerIntroOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.failed && !oldWidget.failed) _fail();
  }

  void _onReady() {
    if (!mounted || !widget.ready.value || _settle != null || _reveal.isAnimating || _reveal.isCompleted) return;
    if (KMotion.reduced(context)) {
      _start();
      return;
    }
    // A beat on the first frame so the film is really there under the page.
    _settle = Timer(const Duration(milliseconds: 350), _start);
  }

  void _start() {
    _patience?.cancel();
    _settle?.cancel();
    if (!mounted || _reveal.isAnimating || _reveal.isCompleted) return;
    if (KMotion.reduced(context)) {
      _reveal.value = 1;
      return;
    }
    unawaited(_reveal.forward());
  }

  /// Open failed: get out of the way quickly (no first frame is coming).
  void _fail() {
    _patience?.cancel();
    _settle?.cancel();
    if (!mounted || _reveal.isCompleted) return;
    if (KMotion.reduced(context)) {
      _reveal.value = 1;
      return;
    }
    unawaited(_reveal.animateTo(1, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
  }

  void _onRevealStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    // Dissolved: the build below stops painting the stills on this frame, so
    // their textures can go right after it instead of living as long as the film.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.intro.dispose());
  }

  @override
  void dispose() {
    widget.ready.removeListener(_onReady);
    _patience?.cancel();
    _settle?.cancel();
    _reveal.dispose();
    widget.intro.dispose();
    super.dispose();
  }

  Widget _still(ui.Image image, Animation<double> opacity) => FadeTransition(
    opacity: opacity,
    child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.low),
  );

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _reveal,
          // Gone for good once it has dissolved: nothing left to paint.
          builder: (context, child) => _reveal.isCompleted ? const SizedBox.shrink() : child!,
          child: RepaintBoundary(
            child: SizedBox.expand(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _still(widget.intro.backdrop, _backdropOpacity),
                  _still(widget.intro.foreground, _foregroundOpacity),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
