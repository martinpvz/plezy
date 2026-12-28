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

  /// Set by the player when the viewer closed it while the stills were still on
  /// screen (Back or a D-pad press): the page that launched it takes focus back.
  bool leftEarly = false;

  /// Set by the page when the viewer pressed a key while the launch was still on
  /// its way to the player: the player must not open any more.
  bool cancelled = false;

  /// Closes the page that launched the player. Back while nothing of the film
  /// shows yet is Back on that page, as far as the viewer can see (its stills
  /// are the page): the player leaves and takes the page with it.
  VoidCallback? onLeavePage;

  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    backdrop.dispose();
    foreground.dispose();
  }
}

/// Total dissolve, from the first frame: the backdrop (artwork and scrims)
/// cross-fades to the film first, then the foreground (logo, text, buttons)
/// melts away over what is left, until only the film remains.
const Duration kPlayerIntroDissolve = Duration(milliseconds: 5000);

/// The backdrop is gone this long after the first frame (ease in-out).
const Duration kPlayerIntroBackdropFade = Duration(milliseconds: 1400);

/// The foreground starts to fade this long after the first frame and is gone
/// at [kPlayerIntroDissolve].
const Duration kPlayerIntroForegroundDelay = Duration(milliseconds: 1000);

/// Subtle drift of the foreground while it fades: scale grows by this much.
const double kPlayerIntroForegroundScale = 0.012;

/// Quick fade used when the stills must get out of the way (a failed open, or
/// the viewer pressed OK / play-pause).
const Duration kPlayerIntroQuickFade = Duration(milliseconds: 250);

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
    this.skip,
    this.onDissolved,
  });

  final PlayerIntro intro;

  /// True once the video shows its first frame.
  final ValueListenable<bool> ready;

  /// True once the player shows its failure surface: the stills fade at once
  /// so the error and its Retry button are never hidden behind them.
  final bool failed;
  final Duration dissolve;
  final Duration patience;

  /// Notifies when the viewer asks for the film now (OK, play / pause): the
  /// stills fade out quickly instead of running the slow dissolve.
  final Listenable? skip;

  /// Called once the stills are gone for good (dissolved, failed or skipped).
  final VoidCallback? onDissolved;

  @override
  State<PlayerIntroOverlay> createState() => _PlayerIntroOverlayState();
}

class _PlayerIntroOverlayState extends State<PlayerIntroOverlay> with SingleTickerProviderStateMixin {
  // `preserve`: keep the gradual dissolve visible even when system animations
  // are disabled; reduced motion only drops the scale/slide drift.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: widget.dissolve,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final Animation<double> _foregroundOpacity = _fade(
    _interval(widget.dissolve, kPlayerIntroForegroundDelay, widget.dissolve),
  );
  late final Animation<double> _backdropOpacity = _fade(
    _interval(widget.dissolve, Duration.zero, kPlayerIntroBackdropFade),
  );
  late final Animation<double> _foregroundScale = Tween<double>(
    begin: 1,
    end: 1 + kPlayerIntroForegroundScale,
  ).animate(CurvedAnimation(parent: _reveal, curve: Curves.easeInOut));
  late final Animation<Offset> _foregroundDrift = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(0, kPlayerIntroForegroundScale / 2),
  ).animate(CurvedAnimation(parent: _reveal, curve: Curves.easeInOut));
  bool _reduced = false;

  Animation<double> _fade(Curve curve) => ReverseAnimation(CurvedAnimation(parent: _reveal, curve: curve));

  static Interval _interval(Duration total, Duration from, Duration to) {
    final ms = total.inMilliseconds.clamp(1, 1 << 30);
    return Interval(
      (from.inMilliseconds / ms).clamp(0.0, 1.0),
      (to.inMilliseconds / ms).clamp(0.0, 1.0),
      curve: Curves.easeInOut,
    );
  }

  Timer? _patience;

  @override
  void initState() {
    super.initState();
    widget.ready.addListener(_onReady);
    widget.skip?.addListener(_onSkip);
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

  bool get _running => _reveal.isAnimating || _reveal.isCompleted;

  void _onReady() {
    if (!mounted || !widget.ready.value) return;
    _start();
  }

  /// The first frame is up: backdrop first, then the foreground, over the film.
  void _start() {
    _patience?.cancel();
    if (!mounted || _running) return;
    if (KMotion.reduced(context)) {
      // Reduced motion disables the scale/slide drift on the foreground,
      // not the gradual staggered opacity dissolve.
      setState(() => _reduced = true);
    }
    unawaited(_reveal.forward());
  }

  /// Open failed (no first frame is coming) or the viewer wants the film now:
  /// get out of the way quickly.
  void _fail() {
    _patience?.cancel();
    if (!mounted || _reveal.isCompleted) return;
    if (KMotion.reduced(context)) {
      _reveal.value = 1;
      return;
    }
    unawaited(_reveal.animateTo(1, duration: kPlayerIntroQuickFade, curve: Curves.easeOut));
  }

  void _onSkip() => _fail();

  void _onRevealStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    widget.onDissolved?.call();
    // Dissolved: the build below stops painting the stills on this frame, so
    // their textures can go right after it instead of living as long as the film.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.intro.dispose());
  }

  @override
  void dispose() {
    widget.ready.removeListener(_onReady);
    widget.skip?.removeListener(_onSkip);
    _patience?.cancel();
    _reveal.dispose();
    widget.intro.dispose();
    super.dispose();
  }

  Widget _still(ui.Image image, Animation<double> opacity) => FadeTransition(
    opacity: opacity,
    child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.low),
  );

  // A hair of life: the page settles back and down a touch as it melts.
  Widget _foreground(ui.Image image) {
    final still = _still(image, _foregroundOpacity);
    if (_reduced) return still;
    return SlideTransition(
      position: _foregroundDrift,
      child: ScaleTransition(scale: _foregroundScale, child: still),
    );
  }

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
                children: [_still(widget.intro.backdrop, _backdropOpacity), _foreground(widget.intro.foreground)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
