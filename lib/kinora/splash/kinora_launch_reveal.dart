import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../utils/platform_detector.dart';
import '../motion.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_perf.dart';
import 'font_warmup.dart';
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
/// Three steps:
///
/// * **Waiting.** Nothing is drawn: the startup screens show
///   [KinoraLaunchLogo] on black, continuing the native splash.
/// * **Covering.** When the first real screen is pushed ([arm], through
///   [KinoraLaunchObserver]) the overlay paints the very same picture, opaque:
///   black and the white mark. The screen builds, lays out and paints
///   underneath for as long as it needs (its first frames are the heaviest of
///   the session: every glyph of Home enters the glyph atlas, every image is
///   decoded and uploaded). The mark is still, so a long frame here is
///   invisible. It ends once the route's own transition is over, whoever asked
///   for time ([holdForContent]) is done or [contentCap] has passed, and
///   [quietFrames] frames in a row came on time.
/// * **Revealing.** The mark holds, dips to 0.88, then grows exponentially
///   (constant perceived speed) from inside its middle block while fading out
///   during the first third of the growth, so the hole reveals the app
///   through the logo. The app settles from 1.1 to 1.0 underneath. One
///   [AnimationController] (a ticker: one step per vsync) drives everything;
///   the overlay is removed from the tree when done.
///
/// The app is scaled as a bitmap while it settles (a matrix image filter: it
/// is rasterised at its real size and the picture is scaled). A plain
/// transform would rasterise every glyph on the screen again at each new
/// scale, some fifty times over the settle on a 2.8x panel: that overflows
/// the glyph atlas and stalls the raster thread in the middle of the
/// animation, and again later each time the bloated atlas has to be rebuilt.
///
/// Phone/tablet and Android TV / Fire TV (the Splash TV mockup is the same
/// choreography), once per process; desktop gets [child] as is.
/// With reduced motion the overlay simply fades out.
class KinoraLaunchReveal extends StatefulWidget {
  const KinoraLaunchReveal({super.key, required this.child});

  final Widget child;

  /// How long the cover waits for [holdForContent] holders.
  static const Duration contentCap = Duration(milliseconds: 1200);

  /// The cover never outlasts this, whatever the frames look like.
  static const Duration coverCap = Duration(milliseconds: 2200);

  /// Frames in a row that must come on time before the reveal starts.
  static const int quietFrames = 3;

  /// Two frame timestamps further apart than this mean a frame was late.
  static const Duration lateFrame = Duration(milliseconds: 34);

  static final ValueNotifier<bool> _armed = ValueNotifier<bool>(false);
  static Route<dynamic>? _route;
  static int _holds = 0;
  static bool _started = false;
  static bool _played = false;

  /// Covers the screen and starts the reveal as soon as what is underneath is
  /// ready (no-op after the first call). [route] is the screen being shown:
  /// the reveal waits for its transition to finish.
  static void arm([Route<dynamic>? route]) {
    if (_armed.value || _played) return;
    _route = route;
    _armed.value = true;
  }

  /// Same as [arm] without a route.
  static void release() => arm();

  /// Whether the launch reveal has yet to play on this device: the screen
  /// pushed next is covered until it is ready, so it needs no transition of
  /// its own.
  static bool willPlay(BuildContext context) =>
      !_played &&
      !_started &&
      ((PlatformDetector.isMobile(context) && !PlatformDetector.isAutomotive()) || kinoraTvLayout(context));

  /// Asks the cover to stay until the returned callback is called (the first
  /// content is on screen) or [contentCap] passes. The first screen calls it
  /// when it mounts; a call after the reveal has started does nothing.
  static VoidCallback holdForContent() {
    if (_played || _started) return () {};
    _holds++;
    var held = true;
    return () {
      if (!held) return;
      held = false;
      if (_holds > 0) _holds--;
    };
  }

  @visibleForTesting
  static int get debugHolds => _holds;

  /// Re-arms the reveal so each test starts from a cold launch.
  @visibleForTesting
  static void debugReset() {
    _armed.value = false;
    _route = null;
    _holds = 0;
    _started = false;
    _played = false;
  }

  @override
  State<KinoraLaunchReveal> createState() => _KinoraLaunchRevealState();
}

/// Arms the launch reveal as soon as the root navigator pushes or replaces
/// a route over the startup screen (main screen, onboarding, profile picker,
/// or a startup dialog such as a PIN prompt).
class KinoraLaunchObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) KinoraLaunchReveal.arm(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => KinoraLaunchReveal.arm(newRoute);
}

enum _Phase { waiting, covering, revealing, done }

/// Timeline (ms after the reveal starts), from docs/design/Arranque.dc.html.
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
  // Created up front (an idle controller costs nothing) so the tree under the
  // builder never changes shape.
  late final AnimationController _controller = AnimationController(vsync: this);
  bool? _active;
  bool _reduced = false;

  /// A TV on the reduced effects tier: the app is not scaled under the mark.
  /// Scaling needs the whole app drawn offscreen and composited scaled every
  /// frame (about 25-30 ms a frame there); the mark's mask still opens over it.
  bool _flatApp = false;
  _Phase _phase = _Phase.waiting;

  // Covering: frames seen, when the cover went up and how many frames in a
  // row were on time. Frame timestamps, so tests need no wall clock.
  int _coverFrames = 0;
  int _quiet = 0;
  Duration? _coverSince;
  Duration? _lastFrame;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_active != null) return;
    _active = KinoraLaunchReveal.willPlay(context);
    if (_active!) {
      // Once the first frame (the still mark) is out: open the font files and
      // build the font instances the app will ask for, while a long frame
      // cannot be seen.
      final tv = kinoraTvLayout(context);
      _flatApp = tv && KTvPerf.tight;
      WidgetsBinding.instance.addPostFrameCallback((_) => KFontWarmup.run(tv: tv));
      KinoraLaunchReveal._armed.addListener(_onArmed);
      if (KinoraLaunchReveal._armed.value) WidgetsBinding.instance.addPostFrameCallback((_) => _onArmed());
    }
  }

  void _onArmed() {
    if (!mounted || _phase != _Phase.waiting || !KinoraLaunchReveal._armed.value) return;
    KinoraLaunchReveal._armed.removeListener(_onArmed);
    _reduced = KMotion.reduced(context);
    // A navigator may tell its observers while the tree is being built.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _phase == _Phase.waiting) _cover();
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    } else {
      _cover();
    }
  }

  void _cover() {
    setState(() => _phase = _Phase.covering);
    _awaitCoverFrame();
  }

  void _awaitCoverFrame() {
    WidgetsBinding.instance.addPostFrameCallback(_onCoverFrame);
    // Nothing under a still cover has to ask for frames: keep them coming,
    // they are how the cover learns that the screen underneath has calmed
    // down.
    SchedulerBinding.instance.scheduleFrame();
  }

  bool get _routeSettled {
    final route = KinoraLaunchReveal._route;
    if (route is! TransitionRoute<dynamic> || !route.isActive) return true;
    final animation = route.animation;
    return animation == null || animation.isCompleted || animation.isDismissed;
  }

  void _onCoverFrame(Duration _) {
    if (!mounted || _phase != _Phase.covering) return;
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final since = _coverSince ??= now;
    final last = _lastFrame;
    _lastFrame = now;
    _coverFrames++;
    final elapsed = now - since;
    final onTime = last == null || now - last <= KinoraLaunchReveal.lateFrame;
    // Two frames first: the screen under the cover mounts in the first one
    // (and takes its hold there).
    final ready =
        _coverFrames >= 2 &&
        _routeSettled &&
        (KinoraLaunchReveal._holds == 0 || elapsed >= KinoraLaunchReveal.contentCap);
    _quiet = ready && onTime ? _quiet + 1 : 0;
    if (_quiet >= KinoraLaunchReveal.quietFrames || elapsed >= KinoraLaunchReveal.coverCap) {
      _reveal();
    } else {
      _awaitCoverFrame();
    }
  }

  void _reveal() {
    KinoraLaunchReveal._started = true;
    KinoraLaunchReveal._played = true;
    KinoraLaunchReveal._route = null;
    final total = _reduced ? _S.reducedTotal : _S.total;
    _controller.duration = Duration(milliseconds: total.round());
    setState(() => _phase = _Phase.revealing);
    _controller.forward().whenCompleteOrCancel(() {
      if (mounted) setState(() => _phase = _Phase.done);
    });
  }

  @override
  void dispose() {
    KinoraLaunchReveal._armed.removeListener(_onArmed);
    _controller.dispose();
    super.dispose();
  }

  double get _ms => _controller.value * (_reduced ? _S.reducedTotal : _S.total);

  double _appScale() {
    if (_phase != _Phase.revealing || _reduced || _flatApp) return 1;
    final afterDip = _ms - _S.hold - _S.dip;
    // Until the mark starts to grow the app is fully covered: leave it alone.
    if (afterDip < 0) return 1;
    final t = (afterDip / _S.settle).clamp(0.0, 1.0);
    return ui.lerpDouble(_S.appStartScale, 1, _S.settleCurve.transform(t))!;
  }

  @override
  Widget build(BuildContext context) {
    if (_active != true) return widget.child;
    final covered = _phase == _Phase.covering || _phase == _Phase.revealing;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        IgnorePointer(
          ignoring: covered,
          // Same widget shape before, during and after the reveal: swapping
          // the wrapper in for the animation would remount the whole app
          // under it at the moment it is revealed.
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final scale = _appScale();
              return Transform.scale(
                scale: scale,
                // As a bitmap while it moves (see the class comment); a plain
                // transform, and no layer at all, once it is at rest.
                filterQuality: scale == 1 ? null : FilterQuality.low,
                child: child,
              );
            },
            child: widget.child,
          ),
        ),
        if (covered)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _RevealPainter(_controller, this))),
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
    // While covering: the still picture of the launch screen, which is also
    // the first frame of the timeline.
    final ms = state._phase == _Phase.revealing ? state._ms : 0.0;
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
