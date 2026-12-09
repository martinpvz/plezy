import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'backdrop_freeze.dart';
import 'motion.dart';
import 'reveal_alpha.dart';
import 'sheet.dart' show KInsideSheet;
import 'tokens.dart';

/// Liquid Glass surface.
///
/// Performance rules (keep it fluid on mid-range Android):
/// * Uses [BackdropFilter.grouped]; a [BackdropGroup] is installed at the app
///   root (and one per detail page) so every glass element on screen shares
///   ONE backdrop read: one "flip" of the frame's render target (Impeller).
/// * Blur + saturation in a single composed [ui.ImageFilter], and a filter of
///   its own for every surface ([filterFor]'s `slot`): see [shareFilter] for
///   why glass must NOT hand the group identical filters.
/// * The specular rim is a cheap painted gradient stroke, not a shader.
/// * On the reduced performance tier / reduced motion it falls back to an
///   opaque-ish tint with no backdrop sampling at all.
/// * Never put glass inside a widget that rebuilds every frame; wrap the
///   moving content in a RepaintBoundary instead.
/// * Never sample the backdrop from inside scrolling content: a glass control
///   that scrolls re-reads (and re-blurs) what is behind it on every scroll
///   frame. Scrollables are wrapped in [FlatGlassScope], under which glass
///   paints a denser tint and the rim only. Real backdrop glass is for small
///   floating chrome (tab bar, search field, back/share circles, sheets,
///   player controls).
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(KRadii.capsule)),
    this.shape = BoxShape.rectangle,
    this.blur = 14,
    this.saturation = 2.1,
    this.tint = KColors.glassTint,
    this.rim = true,
    this.shadow = true,
    this.padding,
    this.backdrop = true,
    this.stableBackdropBounds = false,
    this.backdropCoverage,
  });

  /// More transparent variant used by the tab bar (canvas `.gn`).
  const GlassSurface.nav({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(KRadii.capsule)),
    this.shape = BoxShape.rectangle,
    this.padding,
    this.stableBackdropBounds = false,
    this.backdropCoverage,
  }) : blur = navBlur,
       saturation = navSaturation,
       tint = KColors.glassTintNav,
       rim = true,
       shadow = true,
       backdrop = true;

  /// The tab bar's glass (canvas `.gn`). Floating chrome that shares the
  /// screen with the tab bar uses the same values.
  static const double navBlur = 18;
  static const double navSaturation = 2.2;

  /// Whether every surface of a look hands its [BackdropGroup] the very same
  /// filter. Off, and it should stay off; `--dart-define=KINORA_GLASS_SHARED_FILTER=true`
  /// turns it back on to compare traces on a device.
  ///
  /// When all the filters of a backdrop group are equal, Impeller runs the
  /// filter once for the group, over the WHOLE backdrop and with no bounds
  /// (`Canvas::SaveLayer`, "shared_filter_snapshot"). For a plain blur that is
  /// free: the blur is done at 1/8 or 1/16 size without MSAA and its texture
  /// is used as it is. Glass is blur + saturation, and the colour matrix on
  /// top of the blur has no texture of its own, so the engine renders it into
  /// one: a full-resolution, 4x MSAA render target (colour + depth/stencil)
  /// the size of the screen plus the blur's radius on every side. On a
  /// 1440x3120 phone that is ~170 MB of render target filled on every frame
  /// with glass on screen, and allocated from scratch in the first such frame
  /// after a few frames without any: a detail page landing (its top bar's
  /// glass switches on) and Home coming back live after one has left; 60-70 ms
  /// of raster time each.
  ///
  /// With filters that differ the engine still reads the backdrop once for
  /// the group, but evaluates each surface's filter on its own: the blur again
  /// at 1/8 or 1/16 size without MSAA (well under a millisecond, also three
  /// times over), and the colour matrix drawn straight into a layer the size
  /// of the surface's clip. So every surface gets a filter that is not quite
  /// its neighbour's: its colour matrix adds a slot's worth of [_slotStep] to
  /// red, at most 1/64 of one 8-bit level. Nothing anyone can see, but the
  /// engine compares matrices bit for bit. (The blur is no place for this:
  /// sigmas within 0.001 of each other count as equal.)
  static const bool shareFilter = bool.fromEnvironment('KINORA_GLASS_SHARED_FILTER');

  static const int _slots = 1024;
  static const double _slotStep = 1 / 65536;
  static int _nextSlot = 0;

  static final Map<(double, double, int), ui.ImageFilter> _filters = {};

  /// How many filters have been made so far (one per look and slot, kept for
  /// good: nothing may make one per frame).
  @visibleForTesting
  static int get debugFilterCount => _filters.length;

  /// The backdrop filter for [blur] and [saturation]. Surfaces pass their own
  /// [slot] (see [shareFilter]); one instance per look and slot.
  static ui.ImageFilter filterFor(double blur, double saturation, {int slot = 0}) {
    final n = slot % _slots;
    return _filters.putIfAbsent(
      (blur, saturation, n),
      () => ui.ImageFilter.compose(
        outer: _saturate(saturation, redOffset: n * _slotStep),
        inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
      ),
    );
  }

  final Widget child;
  final BorderRadius borderRadius;
  final BoxShape shape;
  final double blur;
  final double saturation;
  final Color tint;
  final bool rim;
  final bool shadow;
  final EdgeInsetsGeometry? padding;

  /// Whether the surface blurs what is behind it. False where nothing Flutter
  /// draws is behind it (the Android player: the video is a native surface
  /// under a transparent Flutter view, so the filter would blur transparent
  /// pixels at the full price of a backdrop pass). The tint, rim and shadow
  /// are the same either way.
  final bool backdrop;

  /// Clips the backdrop with a [ClipPath] (the surface's own shape) instead of
  /// a [ClipRRect]/[ClipOval], so [backdropCoverage] can be applied. Off for
  /// every surface that does not animate its size. Keep it constant for the
  /// life of the surface: switching it swaps the clip widget and so rebuilds
  /// what is under it.
  final bool stableBackdropBounds;

  /// What the backdrop clip's bounds are stretched to, for a surface that
  /// moves or changes size while it is on screen; needs
  /// [stableBackdropBounds]. See [BackdropCoverage].
  ///
  /// Impeller sizes the intermediate textures of a backdrop blur from the
  /// bounds of the clip (`Canvas::ClipGeometry` takes `geometry.GetCoverage()`,
  /// which for a path is `DlPath::GetBounds()`, and `Canvas::SaveLayer` floods
  /// a backdrop filter's coverage to the clip's, then intersects it with the
  /// pass texture), and its render target cache only reuses a target of
  /// exactly the same size. A surface whose bounds on screen change on every
  /// frame so allocates a fresh pair of targets per frame. Null: the bounds
  /// are the shape's own.
  final BackdropCoverage? backdropCoverage;

  /// [redOffset] is in 8-bit levels (0..255), as [ui.ColorFilter.matrix] takes it.
  static ui.ColorFilter _saturate(double s, {double redOffset = 0}) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return ui.ColorFilter.matrix(<double>[
      r * i + s, g * i, b * i, 0, redOffset, //
      r * i, g * i + s, b * i, 0, 0,
      r * i, g * i, b * i + s, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  /// How long the tint takes to ease from flat back to the glass tint when a
  /// [GlassHold] lets go. Long enough for a big change (dark grey to bright,
  /// tinted glass over a saturated poster) to read as a fade, not a pop; the
  /// curve is an ease-out ([KMotion.standard]).
  static const Duration settleDuration = Duration(milliseconds: 320);

  /// Fill used instead of [tint] when there is no backdrop blur behind it
  /// ([FlatGlassScope]): denser, so controls stay legible over artwork.
  static Color flatTint(Color tint) => tint.withValues(alpha: (tint.a * 1.5 + 0.12).clamp(0.0, 0.85));

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> with SingleTickerProviderStateMixin {
  // Taken the first time this surface reads its backdrop, kept for its life.
  int? _slot;

  // Whether a [GlassHold] held this surface as of the last dependency change.
  bool _scopeHeld = false;

  // Whether a sheet is open over the page ([KBackdropFreeze]).
  bool _frozen = KBackdropFreeze.frozen.value;

  // Whether this surface is part of a sheet: the freeze is for the page under
  // it, so a surface in the sheet keeps its blur.
  bool _inSheet = false;

  bool get _held => _scopeHeld || (_frozen && !_inSheet);

  // 0 → 1 while the tint eases back after a hold (null: never held).
  AnimationController? _settle;

  /// The one filter this surface ever reads its backdrop through. It is never
  /// animated: a blur's sigma decides the size Impeller downsamples and pads
  /// to, so every step of an eased blur wanted intermediate textures of
  /// another size (fresh allocations, on the frames right after a page
  /// lands), and every step stayed in [GlassSurface._filters] for good.
  ui.ImageFilter get _filter {
    final GlassSurface(:blur, :saturation) = widget;
    if (GlassSurface.shareFilter) return GlassSurface.filterFor(blur, saturation);
    final slot = _slot ??= GlassSurface._nextSlot++ % GlassSurface._slots;
    return GlassSurface.filterFor(blur, saturation, slot: slot);
  }

  @override
  void initState() {
    super.initState();
    KBackdropFreeze.frozen.addListener(_onFreeze);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final was = _held;
    _scopeHeld = GlassHold.of(context);
    _inSheet = KInsideSheet.of(context);
    _easeBackIfReleased(was, !KMotion.reduced(context) && !FlatGlassScope.of(context));
  }

  // A sheet opened or finished closing. May fire while the tree is building
  // (a route's install/dispose), so the rebuild waits for the frame's end then.
  void _onFreeze() {
    void apply() {
      if (!mounted) return;
      final frozen = KBackdropFreeze.frozen.value;
      if (frozen == _frozen) return;
      final was = _held;
      final canBlur = !KMotion.reduced(context) && !FlatGlassScope.of(context);
      setState(() {
        _frozen = frozen;
        _easeBackIfReleased(was, canBlur);
      });
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks || phase == SchedulerPhase.transientCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  void _easeBackIfReleased(bool wasHeld, bool canBlur) {
    if (wasHeld && !_held && widget.backdrop && canBlur) {
      // Released (a sliding page has landed, a sheet has gone): the blur is
      // back at once and the tint eases from flat to the glass tint, instead
      // of both switching in one frame, which read as the glass changing
      // colour.
      final settle = _settle ??= AnimationController(vsync: this, duration: GlassSurface.settleDuration);
      settle
        ..removeListener(_onSettle)
        ..value = 0
        ..addListener(_onSettle)
        ..forward();
    }
  }

  void _onSettle() => setState(() {});

  @override
  void dispose() {
    KBackdropFreeze.frozen.removeListener(_onFreeze);
    _settle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GlassSurface(:child, :borderRadius, :shape, :tint, :rim, :shadow, :padding, :backdrop) = widget;
    final reduced = KMotion.reduced(context);
    final flat = !reduced && FlatGlassScope.of(context);
    final held = GlassHold.of(context) || (_frozen && !KInsideSheet.of(context));
    final blurs = !reduced && !flat && backdrop;
    // How far the tint is back: 0 while held (the surface wears the flat
    // tint, as glass that cannot blur does), 1 at rest.
    final settle = _settle;
    final double back = held
        ? 0
        : settle == null || !settle.isAnimating
        ? 1
        : KMotion.standard.transform(settle.value);
    // Inside a reveal the surface fades its own paint (see [KRevealAlpha]).
    final reveal = KRevealAlpha.of(context);
    final isCircle = shape == BoxShape.circle;
    Widget content = padding != null ? Padding(padding: padding, child: child) : child;

    content = DecoratedBox(
      decoration: BoxDecoration(
        color:
            (reduced
                    ? KColors.glassFallback
                    : flat
                    ? GlassSurface.flatTint(tint)
                    : blurs && back < 1
                    ? Color.lerp(GlassSurface.flatTint(tint), tint, back)!
                    : tint)
                .faded(reveal),
        shape: shape,
        borderRadius: isCircle ? null : borderRadius,
      ),
      position: DecorationPosition.background,
      child: rim
          ? CustomPaint(foregroundPainter: _RimPainter(isCircle ? null : borderRadius, reveal), child: content)
          : content,
    );

    if (blurs) {
      final filter = _filter;
      final hasGroup = BackdropGroup.of(context) != null;
      content = hasGroup
          ? BackdropFilter.grouped(filter: filter, enabled: !held, child: content)
          : BackdropFilter(filter: filter, enabled: !held, child: content);
      content = widget.stableBackdropBounds
          ? _BackdropClip(
              circle: isCircle,
              borderRadius: borderRadius,
              coverage: widget.backdropCoverage,
              child: content,
            )
          : isCircle
          ? ClipOval(child: content)
          : ClipRRect(borderRadius: borderRadius, child: content);
    }

    // No soft shadow on flat glass: it moves with the scroll, and over the
    // black page it would hardly show anyway.
    if (shadow && !flat) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: isCircle ? null : borderRadius,
          boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: content,
      );
    }
    return content;
  }
}

/// The bounds a glass surface's backdrop clip is stretched to (see
/// [GlassSurface.backdropCoverage]): the clip path is the visible shape plus
/// a zero-area subpath at each corner of the stretched rect, so nothing but
/// the shape is painted and the bounds are the rect's.
@immutable
class BackdropCoverage {
  const BackdropCoverage(this.local, {this.fullWidth = false, this.repaint});

  /// A rect in the surface's own coordinates that is constant on screen while
  /// the surface changes size (e.g. the union of every shape of a morph).
  final Rect local;

  /// Also keeps the bounds constant on screen when an ancestor moves the
  /// surface sideways (a page slide). The rect is then the full width of the
  /// view and the rows [local] covers on screen, snapped out to whole
  /// physical pixels, built at paint time from the surface's transform to the
  /// screen: the part of the bounds that is on screen is the same whatever
  /// the shift, as the shape never leaves those rows. [local] itself is not
  /// used for the columns. Wider than the surface, so ask for it only while
  /// it moves.
  final bool fullWidth;

  /// Repaints the clip when it fires: an ancestor's transform changes
  /// without repainting the surface (it is behind a repaint boundary), and
  /// the path depends on it. Needs [fullWidth].
  final Listenable? repaint;

  @override
  bool operator ==(Object other) =>
      other is BackdropCoverage && other.local == local && other.fullWidth == fullWidth && other.repaint == repaint;

  @override
  int get hashCode => Object.hash(local, fullWidth, repaint);
}

/// A clip to the shape of a glass surface ([ClipPath]'s paint and hit test)
/// with the bounds of [BackdropCoverage].
class _BackdropClip extends SingleChildRenderObjectWidget {
  const _BackdropClip({required this.circle, required this.borderRadius, required this.coverage, super.child});

  final bool circle;
  final BorderRadius borderRadius;
  final BackdropCoverage? coverage;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderBackdropClip(
    circle: circle,
    borderRadius: borderRadius,
    coverage: coverage,
    view: coverage?.fullWidth ?? false ? View.of(context) : null,
  );

  @override
  void updateRenderObject(BuildContext context, RenderBackdropClip renderObject) {
    renderObject
      ..circle = circle
      ..borderRadius = borderRadius
      ..coverage = coverage
      ..view = coverage?.fullWidth ?? false ? View.of(context) : null;
  }
}

/// See [_BackdropClip].
@visibleForTesting
class RenderBackdropClip extends RenderProxyBox {
  RenderBackdropClip({required this._circle, required this._borderRadius, required this._coverage, required this._view})
    : _repaint = _coverage?.repaint;

  bool _circle;
  set circle(bool v) {
    if (v == _circle) return;
    _circle = v;
    markNeedsPaint();
  }

  BorderRadius _borderRadius;
  set borderRadius(BorderRadius v) {
    if (v == _borderRadius) return;
    _borderRadius = v;
    markNeedsPaint();
  }

  BackdropCoverage? _coverage;
  set coverage(BackdropCoverage? v) {
    if (v == _coverage) return;
    final old = _coverage?.repaint;
    _coverage = v;
    if (attached && old != v?.repaint) {
      old?.removeListener(markNeedsPaint);
      v?.repaint?.addListener(markNeedsPaint);
    }
    _repaint = v?.repaint;
    markNeedsPaint();
  }

  Listenable? _repaint;

  ui.FlutterView? _view;
  set view(ui.FlutterView? v) {
    if (v == _view) return;
    _view = v;
    markNeedsPaint();
  }

  /// The clip path of the last paint, in this box's coordinates.
  Path? lastClip;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint?.removeListener(markNeedsPaint);
    super.detach();
  }

  Path _shape() {
    final rect = Offset.zero & size;
    final path = Path();
    if (_circle) {
      path.addOval(rect);
    } else {
      path.addRRect(_borderRadius.toRRect(rect));
    }
    return path;
  }

  /// The visible shape plus, with a [coverage], the zero-area points that
  /// stretch its bounds.
  @visibleForTesting
  Path computeClip() {
    final path = _shape();
    final coverage = _coverage;
    if (coverage == null) return path;
    // moveTo + lineTo to the same point: in the path's bounds, no area.
    void point(Offset p) => path
      ..moveTo(p.dx, p.dy)
      ..lineTo(p.dx, p.dy);
    final view = _view;
    final to = getTransformTo(null);
    final from = coverage.fullWidth && view != null ? Matrix4.tryInvert(to) : null;
    if (from == null) {
      for (final p in [
        coverage.local.topLeft,
        coverage.local.topRight,
        coverage.local.bottomRight,
        coverage.local.bottomLeft,
      ]) {
        point(p);
      }
      return path;
    }
    // On screen: the width of the view, between the rows of the local rect
    // snapped out to physical pixels (with a little slack, so float error in
    // the transform cannot round the bounds to a pixel more or less).
    final ratio = view!.devicePixelRatio;
    final rows = MatrixUtils.transformRect(to, coverage.local);
    final top = (rows.top * ratio + 1e-3).floorToDouble() / ratio - 0.5 / ratio;
    final bottom = (rows.bottom * ratio - 1e-3).ceilToDouble() / ratio + 0.5 / ratio;
    final left = -0.5 / ratio;
    final right = view.physicalSize.width / ratio + 0.5 / ratio;
    for (final p in [Offset(left, top), Offset(right, top), Offset(right, bottom), Offset(left, bottom)]) {
      point(MatrixUtils.transformPoint(from, p));
    }
    return path;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_shape().contains(position)) return false;
    return super.hitTest(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }
    final path = lastClip = computeClip();
    layer = context.pushClipPath(
      needsCompositing,
      offset,
      path.getBounds(),
      path,
      super.paint,
      oldLayer: layer as ClipPathLayer?,
    );
  }
}

/// Marks a subtree (a scrollable's content) where [GlassSurface] must not
/// read the backdrop: it paints a denser tint and its rim instead. Wrap every
/// scroll view that carries glass controls; keep the floating chrome above it
/// outside the scope.
class FlatGlassScope extends InheritedWidget {
  const FlatGlassScope({super.key, required super.child, this.flat = true});

  /// False re-enables backdrop glass below (e.g. a floating overlay inside).
  final bool flat;

  /// Whether glass at [context] must stay flat.
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FlatGlassScope>()?.flat ?? false;

  @override
  bool updateShouldNotify(FlatGlassScope oldWidget) => oldWidget.flat != flat;
}

/// Marks a subtree (a page sliding in or out) whose [GlassSurface]s leave the
/// backdrop alone for now: no blur behind them, and the denser flat tint
/// ([GlassSurface.flatTint]) so they read the same over sharp content. When
/// the hold lets go the blur is back at once (the filter is never animated)
/// and the tint eases back over [GlassSurface.settleDuration].
///
/// Unlike [FlatGlassScope] this is meant to be switched: the surface keeps
/// its widgets (the filter is only disabled), so what is inside a glass
/// control, a text field included, is not built again when the blur comes
/// back.
class GlassHold extends InheritedWidget {
  const GlassHold({super.key, required this.held, required super.child});

  final bool held;

  /// Whether glass at [context] must not read its backdrop right now.
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GlassHold>()?.held ?? false;

  @override
  bool updateShouldNotify(GlassHold oldWidget) => oldWidget.held != held;
}

/// Glass circle button (back, share, search…). [size] defaults to 44.
class GlassCircle extends StatelessWidget {
  const GlassCircle({
    super.key,
    required this.child,
    this.size = 44,
    this.nav = false,
    this.stableBackdropBounds = false,
    this.backdropCoverage,
  });
  final Widget child;
  final double size;
  final bool nav;

  /// See [GlassSurface.stableBackdropBounds] / [GlassSurface.backdropCoverage].
  final bool stableBackdropBounds;
  final BackdropCoverage? backdropCoverage;

  @override
  Widget build(BuildContext context) {
    final inner = SizedBox.square(
      dimension: size,
      child: Center(child: child),
    );
    return nav
        ? GlassSurface.nav(
            shape: BoxShape.circle,
            stableBackdropBounds: stableBackdropBounds,
            backdropCoverage: backdropCoverage,
            child: inner,
          )
        : GlassSurface(
            shape: BoxShape.circle,
            stableBackdropBounds: stableBackdropBounds,
            backdropCoverage: backdropCoverage,
            child: inner,
          );
  }
}

/// Glass capsule (chips, "MÁS", pill buttons).
class GlassCapsule extends StatelessWidget {
  const GlassCapsule({
    super.key,
    required this.child,
    this.height = 34,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });
  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
    child: SizedBox(
      height: height,
      child: Padding(
        padding: padding,
        child: Center(widthFactor: 1, child: child),
      ),
    ),
  );
}

/// Specular edge: bright top-left, faint bottom-right (canvas inset shadows).
class _RimPainter extends CustomPainter {
  _RimPainter(this.radius, [this.opacity = 1.0]);
  final BorderRadius? radius;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = radius == null
        ? RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide / 2))
        : radius!.toRRect(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      // The paint's alpha modulates the gradient.
      ..color = Color.fromRGBO(0, 0, 0, opacity)
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x66FFFFFF), Color(0x14FFFFFF), Color(0x0AFFFFFF), Color(0x24FFFFFF)],
        stops: [0, 0.35, 0.7, 1],
      ).createShader(rect);
    canvas.drawRRect(rr.deflate(0.5), paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.opacity != opacity;
}
