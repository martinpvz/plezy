import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../utils/platform_detector.dart';
import '../motion.dart';
import 'kinora_logo.dart';

/// Size of the launch mark in logical pixels. Matches the native splash
/// (`android/app/src/main/res/drawable/splash_icon.xml`: an 80dp-wide K
/// centred in the 288dp splash icon), so the hand-off is pixel-identical.
const double kLaunchLogoWidth = 80;
const double kLaunchLogoHeight = kLaunchLogoWidth / KinoraLogoPath.aspectRatio;

/// The launch mark centred on the screen, exactly where the native splash and
/// [KinoraLaunchReveal] draw it. Used by the startup frames shown before the
/// first real screen (bootstrap gate, [SetupScreen]).
class KinoraLaunchLogo extends StatelessWidget {
  const KinoraLaunchLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(child: KinoraLogo(height: kLaunchLogoHeight));
  }
}

/// Cold-start hand-off between the launch screen and the app (X/Twitter style).
///
/// Until [release] is called nothing is drawn: the startup screens show
/// [KinoraLaunchLogo] on black, continuing the native splash. On release the
/// overlay paints black everywhere except a K-shaped hole covered by the white
/// mark; the mark holds, dips to 0.88, then grows exponentially (constant
/// perceived speed) from inside its middle block while fading out during the
/// first third of the growth, so the hole reveals the app through the logo.
/// The app settles from 1.1 to 1.0 underneath. One [AnimationController]
/// drives everything; the overlay is removed from the tree when done.
///
/// Phone/tablet only and once per process; TV and desktop get [child] as is.
/// With reduced motion the overlay simply fades out.
class KinoraLaunchReveal extends StatefulWidget {
  const KinoraLaunchReveal({super.key, required this.child});

  final Widget child;

  static final ValueNotifier<bool> _released = ValueNotifier<bool>(false);
  static bool _played = false;

  /// Starts the reveal (no-op after the first call). Called when the first
  /// real screen is pushed, see [KinoraLaunchObserver].
  static void release() => _released.value = true;

  /// Re-arms the reveal so each test starts from a cold launch.
  @visibleForTesting
  static void debugReset() {
    _released.value = false;
    _played = false;
  }

  @override
  State<KinoraLaunchReveal> createState() => _KinoraLaunchRevealState();
}

/// Releases the launch reveal as soon as the root navigator pushes or replaces
/// a route over the startup screen (main screen, onboarding, profile picker,
/// or a startup dialog such as a PIN prompt).
class KinoraLaunchObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) KinoraLaunchReveal.release();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => KinoraLaunchReveal.release();
}

enum _Phase { waiting, revealing, done }

/// Timeline (ms after release), from docs/design/Arranque.dc.html.
abstract final class _S {
  static const double hold = 180;
  static const double dip = 290;
  static const double grow = 580;
  static const double settle = 940; // app 1.1 -> 1.0, starts with the growth
  static const double total = hold + dip + settle;
  static const double reducedTotal = 320;

  static const double dipScale = 0.88;
  static const double endScale = 80;
  static const double appStartScale = 1.1;
  static const Curve dipCurve = Cubic(0.4, 0, 0.6, 1);
  static const Curve settleCurve = Cubic(0.2, 0.7, 0.2, 1);
}

class _KinoraLaunchRevealState extends State<KinoraLaunchReveal> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool? _active;
  bool _reduced = false;
  _Phase _phase = _Phase.waiting;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_active != null) return;
    _active = !KinoraLaunchReveal._played && PlatformDetector.isMobile(context) && !PlatformDetector.isAutomotive();
    if (_active!) {
      KinoraLaunchReveal._released.addListener(_onRelease);
      if (KinoraLaunchReveal._released.value) WidgetsBinding.instance.addPostFrameCallback((_) => _onRelease());
    }
  }

  void _onRelease() {
    if (!mounted || _phase != _Phase.waiting || !KinoraLaunchReveal._released.value) return;
    KinoraLaunchReveal._released.removeListener(_onRelease);
    KinoraLaunchReveal._played = true;
    _reduced = KMotion.reduced(context);
    final total = _reduced ? _S.reducedTotal : _S.total;
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total.round()),
    );
    _controller = controller;
    setState(() => _phase = _Phase.revealing);
    controller.forward().whenCompleteOrCancel(() {
      if (mounted) setState(() => _phase = _Phase.done);
    });
  }

  @override
  void dispose() {
    KinoraLaunchReveal._released.removeListener(_onRelease);
    _controller?.dispose();
    super.dispose();
  }

  double get _ms => (_controller?.value ?? 0) * (_reduced ? _S.reducedTotal : _S.total);

  double _appScale() {
    if (_phase != _Phase.revealing || _reduced) return 1;
    final t = ((_ms - _S.hold - _S.dip) / _S.settle).clamp(0.0, 1.0);
    return ui.lerpDouble(_S.appStartScale, 1, _S.settleCurve.transform(t))!;
  }

  @override
  Widget build(BuildContext context) {
    if (_active != true) return widget.child;
    final controller = _controller;
    final revealing = _phase == _Phase.revealing && controller != null;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        IgnorePointer(
          ignoring: revealing,
          // Same widget shape before, during and after the reveal: swapping
          // the wrapper in when the controller appears would remount the
          // whole app under it at the moment it is revealed.
          child: AnimatedBuilder(
            animation: controller ?? kAlwaysCompleteAnimation,
            builder: (context, child) => Transform.scale(scale: _appScale(), child: child),
            child: widget.child,
          ),
        ),
        if (revealing)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _RevealPainter(controller, this))),
            ),
          ),
      ],
    );
  }
}

class _RevealPainter extends CustomPainter {
  _RevealPainter(this.animation, this.state) : super(repaint: animation);

  final Animation<double> animation;
  final _KinoraLaunchRevealState state;

  static final Paint _black = Paint()..color = const Color(0xFF000000);

  @override
  void paint(Canvas canvas, Size size) {
    final ms = state._ms;
    final screen = Offset.zero & size;
    final box = Rect.fromCenter(center: screen.center, width: kLaunchLogoWidth, height: kLaunchLogoHeight);

    if (state._reduced) {
      final opacity = 1 - (ms / _S.reducedTotal).clamp(0.0, 1.0);
      if (opacity <= 0) return;
      canvas.drawRect(screen, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
      canvas.drawPath(KinoraLogoPath.fitted(box), Paint()..color = Color.fromRGBO(255, 255, 255, opacity));
      return;
    }

    // Mark scale and opacity along the timeline.
    double scale;
    var logoOpacity = 1.0;
    final afterHold = ms - _S.hold;
    if (afterHold <= 0) {
      scale = 1;
    } else if (afterHold <= _S.dip) {
      final t = _S.dipCurve.transform(afterHold / _S.dip);
      scale = ui.lerpDouble(1, _S.dipScale, t)!;
    } else {
      final t = ((afterHold - _S.dip) / _S.grow).clamp(0.0, 1.0);
      if (t >= 1) return; // the hole covers the screen; the app is fully revealed
      // Exponential growth: equal ratios in equal times reads as constant speed.
      const ratio = _S.endScale / _S.dipScale;
      scale = _S.dipScale * math.pow(ratio, t);
      logoOpacity = (1 - t / 0.34).clamp(0.0, 1.0);
    }

    // Logo box -> screen transform, scaled about the origin in its middle block.
    final k = box.width / KinoraLogoPath.viewBox.width;
    final originScreen = Offset(
      box.left + box.width * KinoraLogoPath.revealOrigin.dx,
      box.top + box.height * KinoraLogoPath.revealOrigin.dy,
    );
    final originSvg = Offset(
      KinoraLogoPath.viewBox.left + KinoraLogoPath.viewBox.width * KinoraLogoPath.revealOrigin.dx,
      KinoraLogoPath.viewBox.top + KinoraLogoPath.viewBox.height * KinoraLogoPath.revealOrigin.dy,
    );
    final a = k * scale;
    final logo = KinoraLogoPath.path.transform(
      KinoraLogoPath.scaleMatrix(a, originScreen.dx - a * originSvg.dx, originScreen.dy - a * originSvg.dy),
    );

    // Black everywhere except the K: the app shows through the hole.
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(screen)
      ..addPath(logo, Offset.zero);
    canvas.drawPath(mask, _black);
    if (logoOpacity > 0) {
      canvas.drawPath(logo, Paint()..color = Color.fromRGBO(255, 255, 255, logoOpacity));
    }
  }

  @override
  bool shouldRepaint(_RevealPainter old) => old.animation != animation;
}

/// Fades [child] in after [delay]: startup status that only matters when the
/// launch takes longer than usual, so a normal cold start shows just the mark.
class LaunchDelayedFadeIn extends StatefulWidget {
  const LaunchDelayedFadeIn({super.key, required this.child, this.delay = const Duration(milliseconds: 1200)});

  final Widget child;
  final Duration delay;

  @override
  State<LaunchDelayedFadeIn> createState() => _LaunchDelayedFadeInState();
}

class _LaunchDelayedFadeInState extends State<LaunchDelayedFadeIn> {
  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: KMotion.normal,
      curve: KMotion.easeOut,
      child: widget.child,
    );
  }
}
