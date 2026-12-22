import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../utils/owned_routes.dart';
import 'desktop/content_navigator.dart';
import 'motion.dart';
import 'motion/directional_drag.dart';
import 'tokens.dart';
import 'tv/tv_layout.dart';
import 'tv/tv_side_panel.dart';

/// Shared motion + look of Kinora bottom sheets ("MÁS", audio, subtitles,
/// info, options). Used by [showKSheet] and by Plezy's hosted sheets
/// (`OverlaySheetHost`) on phones.
class KSheet {
  KSheet._();

  /// How far a sheet can be pulled above its resting place (rubber band) and
  /// how much it may overshoot when it lands. The surface paints this much
  /// extra below itself so the overshoot never shows a gap.
  static const double overdrag = 64;

  /// How many [KSheetRoute]s are on the navigator (open or animating), for
  /// [KBackdropFreeze].
  static final ValueNotifier<int> openRoutes = ValueNotifier<int>(0);

  /// Scrim behind an open sheet (fades with the sheet's progress).
  static const double scrimOpacity = 0.45;

  /// Release speed (px/s, downward) that dismisses regardless of distance.
  static const double dismissVelocity = 700;

  // In units of sheet height: 0.002 of a 300 px sheet is under a pixel.
  static const Tolerance _tolerance = Tolerance(distance: 0.002, velocity: 0.05);

  /// Spring that brings a sheet up to rest (lands with a light bounce).
  static Simulation open(double from, {double velocity = 0, bool reduced = false}) => SpringSimulation(
    reduced ? KMotion.smooth : KMotion.bouncy,
    from,
    1,
    velocity,
    snapToEnd: true,
    tolerance: _tolerance,
  );

  /// Spring that takes a sheet away, keeping the release velocity. Snappy: a
  /// dismissal should get out of the way (its small overshoot is off screen).
  static Simulation close(double from, {double velocity = 0}) => _UntilGone(
    SpringSimulation(KMotion.snappy, from, 0, math.min(0, velocity), snapToEnd: true, tolerance: _tolerance),
  );

  /// iOS rubber band: the further past the limit, the less it moves.
  static double rubberBand(double overshoot, {double limit = overdrag}) {
    if (overshoot <= 0) return 0;
    return limit * (1 - 1 / (overshoot * 0.55 / limit + 1));
  }

  /// Inverse of [rubberBand].
  static double unRubberBand(double displayed, {double limit = overdrag}) {
    if (displayed <= 0) return 0;
    final f = (displayed / limit).clamp(0.0, 0.999);
    return (1 / (1 - f) - 1) * limit / 0.55;
  }

  /// Distance a release needs to dismiss a sheet of [height]: a quarter of it,
  /// at least 96 px (so a stray nudge never closes a short sheet) and at most
  /// 60 % of it (so a one-row menu can still be pulled away).
  static double dismissDistance(double height) => math.min(math.max(height * 0.25, 96.0), height * 0.6);

  /// Scrim colour for a sheet at [progress] (0 hidden, 1 at rest).
  static Color scrim(double progress) => Color.fromRGBO(0, 0, 0, scrimOpacity * progress.clamp(0.0, 1.0));
}

/// Slides a sheet down by `(1 - progress)` of its own height: 0 is fully below
/// its resting place, 1 at rest, above 1 a bounce upward.
///
/// The height is the child's own, from the layout of the same frame. So the
/// sheet is exactly off screen at 0 whatever it measures (a height looked up
/// before the build knows nothing in a sheet's first frame, and is the
/// previous sheet's when one replaces another), and each frame of the spring
/// only repaints: nothing is rebuilt and no render object is looked up.
class KSheetSlide extends SingleChildRenderObjectWidget {
  const KSheetSlide({super.key, required this.progress, super.child});

  final Animation<double> progress;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKSheetSlide(progress);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderKSheetSlide).progress = progress;
  }
}

class _RenderKSheetSlide extends RenderProxyBox {
  _RenderKSheetSlide(this._progress);

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (identical(value, _progress)) return;
    if (attached) _progress.removeListener(markNeedsPaint);
    _progress = value;
    if (attached) _progress.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  // From the last layout: hit tests between frames never read a size that a
  // pending layout is about to change.
  double _height = 0;

  double get _dy => (1 - _progress.value) * _height;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _height = size.height;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + Offset(0, _dy));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(0, _dy, 0, 1);

  // Like RenderTransform: the child is hit where it is painted, whatever
  // this box's own (resting) bounds are.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => hitTestChildren(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset(0, _dy),
    position: position,
    hitTest: (result, position) => super.hitTestChildren(result, position: position),
  );
}

/// Ends a closing spring the moment the sheet is fully off screen (progress
/// 0) instead of waiting out an overshoot nobody can see, so the scrim and
/// the barrier go away as soon as the sheet has.
class _UntilGone extends Simulation {
  _UntilGone(this._inner) : super(tolerance: _inner.tolerance);
  final Simulation _inner;

  @override
  double x(double time) => math.max(0, _inner.x(time));

  @override
  double dx(double time) => _inner.dx(time);

  @override
  bool isDone(double time) => _inner.x(time) <= 0 || _inner.isDone(time);
}

/// Marks everything below a [KSheetSurface]: it is part of a sheet, not of the
/// page the sheet covers. [KBackdropFreeze] applies to the page under a sheet
/// only, so a [GlassSurface] in a sheet keeps its real blur.
class KInsideSheet extends InheritedWidget {
  const KInsideSheet({super.key, required super.child});

  /// Whether [context] is inside a sheet.
  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<KInsideSheet>() != null;

  @override
  bool updateShouldNotify(KInsideSheet oldWidget) => false;
}

/// Dark sheet surface (no backdrop blur, see [_solid]): 38 px top corners, grabber, specular top
/// rim, and [KSheet.overdrag] of extra surface painted below so a bounce or a
/// rubber-band pull never reveals a gap at the bottom of the screen.
class KSheetSurface extends StatelessWidget {
  const KSheetSurface({super.key, required this.child, this.grabber = true, this.radius = KRadii.sheet});

  final Widget child;
  final bool grabber;
  final double radius;

  // Opaque: a sheet is as wide as the screen and up to nearly as tall, and it
  // moves (spring, drag). A backdrop blur behind it would re-read and re-blur
  // most of the screen on every frame of the slide (measured: ~77 ms raster
  // spikes on a 1440p panel). The scrim above the page does the separating.
  static const Color _solid = Color(0xFF1C1C1F);
  // Plezy still offers light themes; keep their sheet content readable.
  static const Color _lightSolid = Color(0xFFF2F2F7);

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final solid = light ? _lightSolid : _solid;
    final shape = BorderRadius.vertical(top: Radius.circular(radius));

    // Own group: glass inside the sheet must sample the sheet, not the
    // page-level backdrop captured before the sheet was painted.
    Widget body = Material(
      type: MaterialType.transparency,
      child: KInsideSheet(child: BackdropGroup(child: child)),
    );
    if (grabber) {
      body = Stack(
        children: [
          body,
          Positioned(
            top: 6,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(child: KSheetGrabber(light: light)),
            ),
          ),
        ],
      );
    }
    // The fill is painted as a rounded rect and only the content is clipped
    // (hard edge: the antialiased corner comes from the fill), so there is no
    // antialiased clip layer over a moving, screen-wide surface.
    body = DecoratedBox(
      decoration: BoxDecoration(color: solid, borderRadius: shape),
      child: CustomPaint(
        foregroundPainter: _TopRimPainter(radius),
        child: ClipRRect(borderRadius: shape, clipBehavior: Clip.hardEdge, child: body),
      ),
    );
    return CustomPaint(painter: _BelowFillPainter(solid), child: body);
  }
}

/// The 36×5 capsule at the top of a sheet.
class KSheetGrabber extends StatelessWidget {
  const KSheetGrabber({super.key, this.light = false});

  /// On a light surface (Plezy light themes).
  final bool light;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: light ? const Color(0x40000000) : const Color(0x59FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(2.5)),
        ),
      ),
    );
  }
}

class _BelowFillPainter extends CustomPainter {
  const _BelowFillPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Rect.fromLTWH(0, size.height - 1, size.width, KSheet.overdrag + 1), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BelowFillPainter old) => old.color != color;
}

class _TopRimPainter extends CustomPainter {
  const _TopRimPainter(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & Size(size.width, math.min(size.height, radius * 2));
    final rrect = RRect.fromRectAndCorners(rect, topLeft: Radius.circular(radius), topRight: Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
      ).createShader(rect);
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRRect(rrect.deflate(0.5), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TopRimPainter old) => old.radius != radius;
}

/// Presents [builder] as a Kinora sheet: springs up ([KMotion.bouncy]),
/// follows the finger, dismisses on a long enough or fast enough downward
/// drag, rubber-bands when pulled up, and fades its scrim with progress.
///
/// [useSafeArea] keeps the sheet clear of side/top insets. [scrollsUnderInset] leaves the bottom inset (the home
/// indicator) to the page's lists, which scroll under it and pad their own end ([KSheetPage] & co); for a sheet
/// that is a header and a list, not one with a fixed footer.
/// [constraints] bound the sheet's content (default: 75 % of the height, or
/// up to the top safe area with [isScrollControlled]; 700 px wide at most on
/// wide screens).
Future<T?> showKSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  BoxConstraints? constraints,
  bool isDismissible = true,
  bool enableDrag = true,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool scrollsUnderInset = false,
  bool useRootNavigator = false,
  RouteSettings? settings,
}) {
  // A TV has no bottom sheets: the same content is the right side panel.
  if (kinoraTvLayout(context)) {
    return showKTvSidePanel<T>(
      context,
      builder: builder,
      dismissible: isDismissible,
      useRootNavigator: useRootNavigator,
    );
  }
  // Kinora desktop: sheets cover the sidebar too (it floats over the content navigator).
  final navigator = useRootNavigator ? Navigator.of(context, rootNavigator: true) : kinoraRootNavigator(context);
  final localizations = MaterialLocalizations.of(context);
  return pushOwnedRoute(
    context,
    navigator,
    KSheetRoute<T>(
      builder: builder,
      constraints: constraints,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      scrollsUnderInset: scrollsUnderInset,
      barrierLabel: localizations.scrimLabel,
      settings: settings,
    ),
  );
}

/// Route behind [showKSheet]. The route's animation value is the sheet's
/// progress: 0 hidden, 1 at rest, above 1 while overshooting or pulled up.
class KSheetRoute<T> extends PopupRoute<T> {
  KSheetRoute({
    required this.builder,
    this.constraints,
    this.isDismissible = true,
    this.enableDrag = true,
    this.isScrollControlled = false,
    this.useSafeArea = false,
    this.scrollsUnderInset = false,
    this.barrierLabel,
    super.settings,
  });

  final WidgetBuilder builder;
  final BoxConstraints? constraints;
  final bool isDismissible;
  final bool enableDrag;
  final bool isScrollControlled;

  /// Keep the sheet inside the side/top safe area (like
  /// `showModalBottomSheet(useSafeArea: true)`), e.g. beside a vertical bar.
  final bool useSafeArea;

  /// The page keeps the bottom inset in its MediaQuery instead of staying above it.
  final bool scrollsUnderInset;

  @override
  final String? barrierLabel;

  double _closeVelocity = 0;
  bool _reduced = false;

  AnimationController get _progress => controller!;

  @override
  Color? get barrierColor => null; // the scrim is ours: it fades with the drag too

  @override
  bool get barrierDismissible => isDismissible;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 500);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 420);

  @override
  AnimationController createAnimationController() {
    return AnimationController(
      value: 0,
      upperBound: 3, // room for the landing overshoot and the rubber band
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      debugLabel: 'KSheetRoute',
      vsync: navigator!,
    );
  }

  bool _counted = false;

  @override
  void install() {
    super.install();
    _counted = true;
    KSheet.openRoutes.value++;
  }

  @override
  void dispose() {
    if (_counted) KSheet.openRoutes.value--;
    _counted = false;
    super.dispose();
  }

  @override
  TickerFuture didPush() {
    final nav = navigator;
    if (nav != null) _reduced = KMotion.reduced(nav.context);
    return super.didPush();
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final value = controller!.value;
    if (forward) return KSheet.open(value, reduced: _reduced);
    final sim = KSheet.close(value, velocity: _closeVelocity);
    _closeVelocity = 0;
    return sim;
  }

  BoxConstraints _constraintsFor(BuildContext context) {
    final explicit = constraints;
    if (explicit != null) return explicit;
    final media = MediaQuery.of(context);
    final size = media.size;
    final maxHeight = isScrollControlled ? size.height - media.padding.top : size.height * 0.75;
    return BoxConstraints(maxWidth: size.width > 600 ? 700 : double.infinity, maxHeight: maxHeight);
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: SafeArea(
        top: false,
        bottom: !scrollsUnderInset,
        child: Builder(builder: builder),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _KSheetFrame(route: this, constraints: _constraintsFor(context), child: child);
  }
}

class _KSheetFrame extends StatefulWidget {
  const _KSheetFrame({required this.route, required this.constraints, required this.child});

  final KSheetRoute<dynamic> route;
  final BoxConstraints constraints;
  final Widget child;

  @override
  State<_KSheetFrame> createState() => _KSheetFrameState();
}

class _KSheetFrameState extends State<_KSheetFrame> {
  final GlobalKey _sheetKey = GlobalKey();
  late final KDirectionalDragRecognizer _pullDown;
  late final KDirectionalDragRecognizer _pullUp;
  late final KDirectionalDragRecognizer _anyVertical;
  KDirectionalDragRecognizer? _owner;

  bool _atTop = true;
  bool _canScroll = false;
  double _rawDrag = 0; // finger travel in px from rest (+ down)

  AnimationController get _controller => widget.route._progress;

  @override
  void initState() {
    super.initState();
    // Added before the content's own recognizers: pull down at the top of
    // the content, and pull up when there is nothing to scroll.
    _pullDown = _wire(KDirectionalDragRecognizer(accepts: (d) => d.dy > d.dx.abs(), debugOwner: this));
    _pullUp = _wire(KDirectionalDragRecognizer(accepts: (d) => -d.dy > d.dx.abs(), debugOwner: this));
    // Added after them: any vertical drag on parts that do not scroll (header).
    _anyVertical = _wire(KDirectionalDragRecognizer(accepts: (d) => d.dy.abs() > d.dx.abs(), debugOwner: this));
  }

  KDirectionalDragRecognizer _wire(KDirectionalDragRecognizer r) {
    return r
      ..onStart = (_) {
        if (_owner != null) return;
        _owner = r;
        _dragStart();
      }
      ..onUpdate = (d) {
        if (_owner == r) _dragUpdate(d.delta.dy);
      }
      ..onEnd = (d) {
        if (_owner != r) return;
        _owner = null;
        _dragEnd(d.velocity.pixelsPerSecond.dy);
      }
      ..onCancel = () {
        if (_owner != r) return;
        _owner = null;
        _dragEnd(0);
      };
  }

  @override
  void dispose() {
    _pullDown.dispose();
    _pullUp.dispose();
    _anyVertical.dispose();
    super.dispose();
  }

  bool get _canDrag =>
      widget.route.enableDrag && widget.route.isCurrent && _controller.status != AnimationStatus.reverse;

  double get _height => _heightOrNull ?? 300;

  /// The sheet's height from the last layout, if it has one.
  double? get _heightOrNull {
    final box = _sheetKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.height > 0 ? box.size.height : null;
  }

  void _dragStart() {
    final h = _height;
    _controller.stop();
    final displayed = (1 - _controller.value) * h; // + below rest, - above
    _rawDrag = displayed >= 0 ? displayed : -KSheet.unRubberBand(-displayed);
  }

  void _dragUpdate(double dy) {
    _rawDrag += dy;
    final displayed = _rawDrag >= 0 ? _rawDrag : -KSheet.rubberBand(-_rawDrag);
    _controller.value = 1 - displayed / _height;
  }

  void _dragEnd(double velocity) {
    final h = _height;
    final displayed = (1 - _controller.value) * h;
    final dismiss = (displayed > KSheet.dismissDistance(h) && velocity > -300) || velocity > KSheet.dismissVelocity;
    if (dismiss && widget.route.isCurrent && widget.route.isDismissible) {
      widget.route._closeVelocity = -velocity / h;
      widget.route.navigator?.pop();
    } else {
      _controller.animateWith(KSheet.open(_controller.value, velocity: -velocity / h, reduced: widget.route._reduced));
    }
  }

  void _handleEarlyPointerDown(PointerDownEvent event) {
    if (!_canDrag) return;
    if (_atTop) _pullDown.addPointer(event);
    if (!_canScroll) _pullUp.addPointer(event);
  }

  void _handleLatePointerDown(PointerDownEvent event) {
    if (_canDrag) _anyVertical.addPointer(event);
  }

  bool _track(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      _atTop = metrics.pixels <= metrics.minScrollExtent + 0.5;
      _canScroll = metrics.maxScrollExtent > metrics.minScrollExtent + 0.5;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final animation = _controller;
    final reduced = route._reduced;

    Widget sheet = KSheetSurface(
      child: ConstrainedBox(
        constraints: widget.constraints,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _track(n.metrics, n.depth),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => _track(n.metrics, n.depth),
            child: widget.child,
          ),
        ),
      ),
    );
    // Full width up to the width cap, like Material's modal sheet.
    sheet = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.constraints.maxWidth),
      child: SizedBox(width: double.infinity, child: sheet),
    );
    sheet = Listener(
      key: _sheetKey,
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleLatePointerDown,
      child: Stack(
        children: [
          sheet,
          Positioned.fill(
            child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: _handleEarlyPointerDown),
          ),
        ],
      ),
    );

    final viewInsets = MediaQuery.viewInsetsOf(context);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) => ColoredBox(color: KSheet.scrim(animation.value)),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: _maybeSafeArea(
            Padding(
              padding: EdgeInsets.only(bottom: viewInsets.bottom),
              // Reduced motion: fade only (a drag down fades it out).
              child: reduced
                  ? AnimatedBuilder(
                      animation: animation,
                      builder: (context, child) => Opacity(opacity: animation.value.clamp(0.0, 1.0), child: child),
                      child: RepaintBoundary(child: sheet),
                    )
                  : KSheetSlide(
                      progress: animation,
                      child: RepaintBoundary(child: sheet),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _maybeSafeArea(Widget child) => widget.route.useSafeArea ? SafeArea(bottom: false, child: child) : child;
}
