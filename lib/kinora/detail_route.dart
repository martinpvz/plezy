import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'hero_source.dart';
import 'motion.dart';
import 'motion/directional_drag.dart';
import 'tokens.dart';

/// How the page leaves the screen once a pop has started.
enum _KClose {
  /// Spring into the card it came from (the card's *current* rect).
  card,

  /// Shrink toward the centre and fade (the card is gone or off screen).
  fade,

  /// iOS-style slide out to the trailing edge (no card, plain back).
  slide,

  /// Reduced motion: fade only.
  plain,
}

/// Geometry of the detail page for one frame, in route coordinates.
class _KGeom {
  const _KGeom(this.frame, this.radius, this.art, this.opacity);
  final Rect frame;
  final double radius;
  final double art; // the card artwork over the (opaque) page
  final double opacity; // the whole frame
}

/// The signature card → detail transition (Movimiento board, demo 1).
///
/// * Open: if a [KHeroSnapshot] is given (see [KHeroRegistry.takePending]),
///   the page grows out of the card with [KMotion.smooth]: a rounded frame
///   springs from the card rect to full screen. With [artworkOnOpen] it shows
///   the card artwork, which cross-fades (on a clock, see `_artOut`) into the
///   always opaque page and is gone before the frame reaches full size;
///   without, it shows the page itself from the first frame. Without a snapshot the page
///   slides in from the trailing edge. The page underneath scales to ~0.94 and
///   dims (through [delegatedTransition]).
/// * Interactive dismiss: drag toward the trailing edge from anywhere nothing
///   horizontal is scrolling (edge swipes always win), or drag down while the
///   page is scrolled to the top. The page follows the finger, shrinks toward
///   0.7 and rounds its corners to 38. Released past [dismissDistance] or
///   [dismissVelocity] it springs ([KMotion.bouncy]) into the card's current
///   rect and cross-fades back to the card artwork; otherwise it springs back,
///   keeping the release velocity. A drag can grab the page mid-animation.
/// * `Navigator.pop(result)`, the back button and system back run the same
///   shrink-into-card animation and still return the result.
/// * [KMotion.reduced]: plain fades.
///
/// The frame's corners stay rounded for the whole flight (they only square
/// off against the screen edges) and land on the card's own radius, in the
/// same frame the real card is shown again.
///
/// Per frame only a transform, a clip, the artwork's paint alpha and a dim
/// colour change; the page itself is laid out once at full size, is never
/// rebuilt per frame and is never put in an opacity layer (except the rare
/// card-less fade exits and reduced motion). Whatever is scaled while it
/// moves is drawn as a picture, never as live content under a transform: the
/// page underneath (for the whole flight) and this page while it is dragged
/// or leaving come from a snapshot texture; this page on its way in, which
/// is still changing, goes through a matrix image filter (rasterised at full
/// size, then scaled). Scaling live content instead re-rasterises every glyph
/// at every new scale, which fills the glyph atlas until it has to be rebuilt,
/// and re-runs the tab bar's backdrop blur on each frame.
class KDetailRoute<T> extends PageRoute<T> {
  KDetailRoute({
    required this.builder,
    this.hero,
    this.artworkOnOpen = true,
    this.bitmapScaleOnOpen = true,
    super.settings,
  });

  /// Grows out of the card the user just touched, if any ([KHeroRegistry.takePending]).
  ///
  /// [heroIds] names the items whose card this page may grow out of (its own
  /// item, and the item the user touched when that differs: an episode card
  /// opening its show). A card touched for anything else is not used, and the
  /// page slides in. Null accepts whichever card was touched last.
  factory KDetailRoute.fromPendingCard({
    required WidgetBuilder builder,
    bool artworkOnOpen = true,
    bool bitmapScaleOnOpen = true,
    Iterable<Object>? heroIds,
    RouteSettings? settings,
  }) => KDetailRoute<T>(
    builder: builder,
    hero: KHeroRegistry.takePending(ids: heroIds),
    artworkOnOpen: artworkOnOpen,
    bitmapScaleOnOpen: bitmapScaleOnOpen,
    settings: settings,
  );

  final WidgetBuilder builder;

  /// Whether the card's artwork covers the page as it grows out of the card
  /// and fades away during the flight (see `_artOut`).
  ///
  /// False for a page that shows its own, different artwork from its first
  /// frame (the media detail page and its backdrop): the growing frame then
  /// shows the page itself from the start, so the user never sees the card's
  /// picture turn into another one. The way back still lands on the card's
  /// artwork either way.
  final bool artworkOnOpen;

  /// Whether the live incoming page is scaled through a bitmap filter
  /// (`Transform.filterQuality`) while growing into place.
  ///
  /// True by default so pages with live text do not re-rasterise glyphs at
  /// every intermediate scale. Set to false for pages that paint only artwork
  /// during the opening flight (such as the media detail screen, whose text
  /// and rows are withheld until landing) to avoid a full-screen offscreen
  /// `ImageFilterLayer` pass on every opening frame.
  final bool bitmapScaleOnOpen;

  /// The card this page grew out of, if any (usually [KHeroRegistry.takePending]).
  final KHeroSnapshot? hero;

  /// Result for pops that carry none: drag dismissals, system back and the
  /// iOS-style swipe. Lets a page that reports "something changed" through its
  /// pop result keep doing so however the user leaves. Set it through [of].
  T? dismissResult;

  /// The [KDetailRoute] hosting [context], if any.
  static KDetailRoute<dynamic>? of(BuildContext context) {
    final route = ModalRoute.of(context);
    return route is KDetailRoute ? route : null;
  }

  /// Finger travel past which a release dismisses the page.
  static const double dismissDistance = 110;

  /// Release speed (px/s, away from the start) that dismisses regardless of distance.
  static const double dismissVelocity = 800;

  /// Width of the leading-edge strip where a back swipe beats inner scrollables.
  static const double edgeWidth = 24;

  static const double _minDragScale = 0.7;
  static const double _scaleDistance = 340; // travel that reaches _minDragScale
  static const double _dragRadius = 38;
  static const double _underScale = 0.06; // page underneath: 1 → 0.94
  static const double _underDim = 0.3;
  static const Tolerance _tolerance = Tolerance(distance: 0.0005, velocity: 0.005);

  /// Landing in the card: done once it is within a fraction of a pixel, so
  /// the real card (and touch) is back without waiting out the spring's tail.
  static const Tolerance _landTolerance = Tolerance(distance: 0.001, velocity: 0.02);

  /// The card artwork leaving the page on open / covering it on the way back.
  /// Clock-driven: the springs cover most of their travel in the first 100 ms,
  /// so a fade tied to the frame's position would be a hard cut.
  static const Duration _artOut = Duration(milliseconds: 280);
  static const Duration _artIn = Duration(milliseconds: 150);
  static const Curve _artOutCurve = Interval(0.15, 1, curve: Curves.easeInOut);

  /// Share of the travel, next to the full-size frame, over which the corners
  /// go between the flight radius and the frame's own (square) corners.
  static const double _edgeTravel = 0.18;

  /// Route value from which a page on its way in is drawn at its full size.
  ///
  /// The opening spring covers 98.5 % of its travel in ~415 ms and needs
  /// another ~250 ms for the rest: a few pixels at the frame's edges. A page
  /// that builds its content when it "lands" would build it under a frame that
  /// is still clipped and scaled by about a percent, changing on every frame
  /// (text appearing while it is being stretched, and a late frame there shows
  /// as a jump of the frame). So the frame reaches the screen here, and the
  /// spring's tail runs over a page that no longer moves. Pages take this as
  /// their landing mark.
  static const double landedAt = 0.985;

  /// Where the frame of a page on its way in is, for route value [t].
  static double _openProgress(double t) => t >= landedAt ? 1.0 : t / landedAt;

  // Drag: visual offset = _dragDelta * _dragK. While the finger is down
  // _dragK is 1 and _dragDelta tracks the finger; the spring back animates
  // _dragK to 0 so a new grab can pick up from wherever it is.
  AnimationController? _dragK;
  final ValueNotifier<Offset> _dragDelta = ValueNotifier<Offset>(Offset.zero);
  Offset _dragOrigin = Offset.zero;
  bool _dragActive = false;
  Listenable? _visual;

  // Opacity of the card artwork over the page (see [_artOut]).
  AnimationController? _art;

  // The card's decoded artwork, held from the push to the route's end.
  //
  // The way back covers the page with it. Asking the image cache for it again
  // at that point is not safe: while this page is up the card stops listening
  // to its image (its route is not ticking), so the cache may have evicted the
  // entry to make room for this page's own artwork (a series page loads a
  // backdrop, episode stills, cast and related posters). The lookup then
  // starts a fresh load, and until it completes there is nothing to paint but
  // a dark placeholder over the shrinking page: the "black on the way out".
  ImageStream? _heroStream;
  ImageStreamListener? _heroListener;
  ImageInfo? _heroArt;
  final ValueNotifier<ui.Image?> _heroArtImage = ValueNotifier<ui.Image?>(null);

  void _holdHeroArt() {
    final image = hero?.image;
    final nav = navigator;
    if (image == null || nav == null || _heroStream != null) return;
    final listener = ImageStreamListener((info, _) {
      final old = _heroArt;
      _heroArt = info;
      // The card's image is usually still in the image cache and arrives
      // inside this very call; when it is not (evicted, or the card was still
      // loading it) it arrives frames later, and whoever shows it has to hear.
      _heroArtImage.value = info.image;
      old?.dispose();
    }, onError: (_, _) {});
    _heroListener = listener;
    _heroStream = image.resolve(createLocalImageConfiguration(nav.context))..addListener(listener);
  }

  /// The card's decoded artwork, for the page to derive a stand-in from while
  /// its own artwork loads (owned by the route: do not dispose). Null until
  /// it is decoded, which may be after the page's first frame: listen.
  ValueListenable<ui.Image?> get heroArt => _heroArtImage;

  /// [heroArt]'s current value.
  ui.Image? get heroArtImage => _heroArt?.image;

  void _dropHeroArt() {
    final listener = _heroListener;
    if (listener != null) _heroStream?.removeListener(listener);
    _heroStream = null;
    _heroListener = null;
    _heroArtImage.value = null;
    _heroArt?.dispose();
    _heroArt = null;
  }

  // Frozen textures of the page underneath and of this page (see the class
  // comment). Never both live and scaled.
  final SnapshotController _underSnapshot = SnapshotController();
  final SnapshotController _pageSnapshot = SnapshotController();

  /// Whether the frames of a flight keep the engine's backdrop target in use
  /// (see [_warm]). `--dart-define=KINORA_NO_BACKDROP_WARM=true` turns it off,
  /// to compare traces on a device.
  static const bool keepBackdropTargetWarm = !bool.fromEnvironment('KINORA_NO_BACKDROP_WARM');

  // On while this page or the one underneath is drawn from a texture: those
  // frames then hold one backdrop filter, over a 2x2 corner, that changes
  // nothing ([_KBackdropWarm], in an overlay entry of its own: see
  // [createOverlayEntries]).
  //
  // A frame with glass in it (any backdrop filter) is not drawn straight to
  // the screen: Impeller draws it into an offscreen target the size of the
  // screen, which the filter reads from (4x MSAA colour + depth/stencil,
  // ~150 MB at 1440x3120). It keeps that target between frames, but only for
  // a handful of frames without glass. The frames of a flight have none (both
  // pages are textures, or flat glass), so the target was freed a few frames
  // after the tap and allocated again in the first frame with glass: the page
  // landing with its top bar, Home coming back live with its tab bar. The
  // allocation, and the kernel zeroing its pages, held the raster thread for
  // tens of milliseconds, exactly where the motion ends.
  //
  // With one filter in every frame in between, the target that the frame
  // before the flight was drawn with is the one the frame after it reuses.
  // Each flight frame pays for it with one extra pass (the frame so far is
  // drawn offscreen, then copied to the screen): what every frame of Home
  // with its tab bar pays anyway.
  final ValueNotifier<bool> _warm = ValueNotifier<bool>(false);
  bool _warmOffPending = false;
  bool _disposed = false;

  void _setWarm(bool on, {bool now = false}) {
    if (on) {
      _warmOffPending = false;
      _warm.value = true;
      return;
    }
    if (now) {
      // The page underneath goes live in this very frame (a close that has
      // arrived, or a touch on it mid-exit: its texture is dropped by the
      // same tick or pointer event), so its own glass
      // is what keeps the target from here on. One more frame of this filter
      // next to that glass is a third screen-sized target: Home's glass is a
      // backdrop group, whose pass gives up its second texture once the group
      // has read it, so another filter in the same pass allocates a new one.
      _warmOffPending = false;
      _warm.value = false;
      return;
    }
    if (!_warm.value || _warmOffPending) return;
    // One frame late: the frame the flight ends in is built before the page
    // has its own glass back.
    _warmOffPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_warmOffPending) return;
      _warmOffPending = false;
      if (!_disposed) _warm.value = false;
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Whether this frame holds the filter that keeps the backdrop target.
  @visibleForTesting
  bool get debugKeepsBackdropTarget => _warm.value;

  // The user touched the page underneath while this one was still leaving
  // (it takes touches from the moment the pop starts). From then on it is
  // drawn live: a frozen texture would hide what the touch does (a scroll),
  // and the list would jump to its real position when the texture is dropped
  // at the end of the exit spring.
  bool _underTouched = false;

  // 1 while the page underneath is a texture; eased to 0 once it is drawn
  // live mid-exit, and the scale of that page goes to 1 with it. A live page
  // under a scale is either drawn through a filtered transform (an offscreen
  // target larger than the screen for the whole shell, and a second one for
  // the glass inside it: ~170 MB allocated in the frame of the touch) or has
  // its text rasterised again at every scale of the flight. So the transform
  // is a plain one, and the scale is over in a few frames.
  AnimationController? _underLive;

  void _markUnderTouched() {
    _underTouched = true;
    final live = _underLive;
    if (live != null && live.value > 0 && !live.isAnimating) {
      live.animateTo(0, duration: const Duration(milliseconds: 120), curve: Curves.easeOutCubic);
    }
  }

  /// The scale the page underneath is drawn at right now.
  @visibleForTesting
  double get debugUnderScale => _underScaleAt(_underExposure(controller?.value ?? 0));

  /// Scale of the page underneath at exposure [e].
  double _underScaleAt(double e) => _reduced ? 1.0 : 1 - _underScale * e * (_underLive?.value ?? 1);

  void _handleUnderPointerDown(PointerDownEvent event) {
    final c = controller;
    if (c == null || (_close == null && c.status != AnimationStatus.reverse)) return;
    if (_arrived) {
      // The page is in its card and only the landing's ring-out is left (a
      // third of a second, about a pixel). The user is already using the page
      // below: give it the card back now instead of letting the flying
      // artwork chase a card that is being scrolled.
      _finishClose();
      return;
    }
    if (_underTouched || !_underSnapshot.allowSnapshotting) return;
    _markUnderTouched();
    _syncSnapshots();
  }

  // Flying back: the frame has reached its card (the route value has come
  // down to 0; what is left of the spring only rings around it). The page
  // below is at its real size again from here on, so it is drawn live: its
  // texture is a picture from when this page opened, at reduced resolution.
  bool _arrived = false;

  void _handleTick() {
    if (_arrived || _close != _KClose.card) return;
    final c = controller;
    if (c == null || c.status != AnimationStatus.reverse || c.value > 0) return;
    _arrived = true;
    if (_underTouched) {
      _finishClose();
    } else {
      _syncSnapshots();
    }
  }

  /// Ends a flight that has arrived, in this very call: the card is shown,
  /// the textures go and the route is removed.
  void _finishClose() {
    final c = controller;
    if (c == null || c.isDismissed || _close != _KClose.card) return;
    c
      ..value = 0
      ..animateBack(0);
  }

  // The card that was hidden when the texture of the page underneath was
  // taken (that texture is kept while this page covers it, see
  // [_syncSnapshots]), and the one the flight back was started toward.
  Object? _textureSource;
  Object? _closeSource;

  /// Hides this page's card for a flight or a drag. The page underneath is
  /// drawn from a texture taken on the way in, with a hole where the card
  /// was; if another card stands for the item now (its row was rebuilt or
  /// reordered while this page covered it), that texture shows a page that no
  /// longer exists, with the hole in the wrong place: take it again.
  void _hideCard() {
    final hero = this.hero;
    if (hero == null || _reduced) return;
    final source = KHeroRegistry.sourceOf(hero);
    if (!identical(source, _textureSource)) {
      _underSnapshot.clear();
      _textureSource = source;
    }
    KHeroRegistry.setHidden(hero, true);
  }

  /// Whether the page is flying back into its card right now (as opposed to
  /// fading out where it is, sliding away, or not leaving at all).
  @visibleForTesting
  bool get debugClosesIntoCard => _close == _KClose.card;

  // Close: the frame interpolates from [_anchor] (where it was when the pop
  // started, drag included) toward the target as the route value goes from
  // [_anchorT] to 0.
  _KClose? _close;
  Rect _anchor = Rect.zero;
  double _anchorRadius = 0;
  double _anchorT = 1;
  double _closeVelocity = 0;
  Rect? _closeTarget;
  Rect? _closeStartTarget;
  bool _fadeKeepsArt = false;

  // From the last build.
  Size? _size;
  Offset _origin = Offset.zero;
  bool _rtl = false;
  bool _reduced = false;
  Rect? _openFrom;

  @override
  bool get opaque => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 500);

  @override
  AnimationController createAnimationController() {
    // Room below 0 so the bouncy landing can overshoot into the card slot.
    return AnimationController(
      value: 0,
      lowerBound: -0.25,
      upperBound: 1,
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      debugLabel: 'KDetailRoute',
      vsync: navigator!,
    );
  }

  /// The page's entries, and one above them for [_warm]'s filter. Its own
  /// entry, so that it is in every frame of a flight: the page's entry paints
  /// nothing in the frame of the push (Flutter keeps a pushed page offstage
  /// for one frame), and the page underneath paints nothing in the frame the
  /// push completes in (this route has just turned opaque).
  @override
  Iterable<OverlayEntry> createOverlayEntries() => [
    ...super.createOverlayEntries(),
    OverlayEntry(
      builder: (context) => Positioned(left: 0, top: 0, child: _KBackdropWarm(on: _warm)),
    ),
  ];

  @override
  void install() {
    super.install();
    _dragK = AnimationController.unbounded(vsync: navigator!, debugLabel: 'KDetailRoute.drag');
    _art = AnimationController(vsync: navigator!, debugLabel: 'KDetailRoute.art');
    _underLive = AnimationController(vsync: navigator!, value: 1, debugLabel: 'KDetailRoute.underLive');
    _visual = Listenable.merge([controller!, _dragK!, _dragDelta, _art!, _underLive!]);
    controller!
      ..addStatusListener(_handleStatus)
      ..addListener(_handleTick);
  }

  @override
  TickerFuture didPush() {
    final nav = navigator;
    if (nav != null) _reduced = KMotion.reduced(nav.context);
    final hero = this.hero;
    if (hero != null) {
      // Read the card's rect now, between frames: during a build the tree
      // above it may hold render objects that are not laid out yet.
      _origin = _overlayOrigin();
      _openFrom = (KHeroRegistry.rectFor(hero) ?? hero.rect).shift(-_origin);
      _holdHeroArt();
      if (!_reduced) {
        _textureSource = KHeroRegistry.sourceOf(hero);
        KHeroRegistry.setHidden(hero, true);
        if (artworkOnOpen) {
          _art!
            ..value = 1
            ..animateTo(0, duration: _artOut, curve: _artOutCurve);
        }
      }
    }
    final future = super.didPush();
    _syncSnapshots();
    return future;
  }

  /// Draws the page underneath, and this page while it is dragged or leaving,
  /// from a texture for as long as they move.
  void _syncSnapshots() {
    final c = controller;
    if (c == null) return;
    final dragging = _dragActive || _dragOffset != Offset.zero;
    final moving = c.isAnimating || dragging || _close != null;
    // The texture of the page underneath is kept while this page covers it
    // (nothing below an opaque route is painted, so it costs no frame time):
    // the way out, or a drag, then starts from a texture that already exists.
    // Capturing it there instead put a full-screen offscreen render of the
    // page below in the same frame as this page's own capture: the exit's
    // first-frame spike. Only for the route on top: under another page the
    // texture is released.
    final covering = c.isCompleted && isCurrent;
    _underSnapshot.allowSnapshotting =
        !_reduced && (moving || covering) && !c.isDismissed && !_underTouched && !_arrived;
    _pageSnapshot.allowSnapshotting = !_reduced && (dragging || _close != null) && !c.isDismissed;
    _setWarm(
      keepBackdropTargetWarm && !_reduced && moving && !c.isDismissed && !_underTouched && !_arrived,
      now: _arrived || _underTouched,
    );
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final c = controller!;
    if (forward) {
      final spring = SpringSimulation(KMotion.smooth, c.value, 1, 0, snapToEnd: true, tolerance: _tolerance);
      // The frame that builds the page is the longest of the transition. The
      // spring's clock starts with it, so the next frame would show the page
      // wherever the spring is after all that time: the flight would start
      // with a jump out of the card. The first step is one display frame,
      // however long that frame took.
      return _KSteadyStart(spring, firstStep: _displayFrame());
    }
    if (_close == null) _beginClose();
    final card = _close == _KClose.card;
    return SpringSimulation(
      card ? KMotion.bouncy : KMotion.smooth,
      c.value,
      0,
      _closeVelocity,
      snapToEnd: true,
      tolerance: card ? _landTolerance : _tolerance,
    );
  }

  /// One frame of the display, in seconds.
  double _displayFrame() {
    final nav = navigator;
    final rate = nav == null ? 0.0 : (View.maybeOf(nav.context)?.display.refreshRate ?? 0.0);
    return 1 / (rate.isFinite && rate >= 30 ? rate : 60.0);
  }

  @override
  bool didPop(T? result) => super.didPop(result ?? dismissResult);

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    _syncSnapshots();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    _syncSnapshots();
    // The texture of the page below was released while [nextRoute] (the
    // player, another page) covered this one. Take it again once that route
    // has left, while nothing moves: otherwise it is captured in the first
    // frame of this page's own way out, next to this page's capture.
    if (nextRoute is TransitionRoute) {
      nextRoute.completed.then((_) => _rearmUnderTexture());
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) => _rearmUnderTexture());
    }
  }

  bool _rearming = false;

  /// Has the page below painted for one frame, so its texture exists again
  /// (it is only captured when painted, and nothing under an opaque route
  /// is). Same state as when this page opened: its card hidden in the picture.
  void _rearmUnderTexture() {
    final c = controller;
    if (_rearming || c == null || !isActive || !isCurrent || !c.isCompleted) return;
    if (_reduced || _close != null || _dragActive || _dragOffset != Offset.zero) return;
    if (overlayEntries.isEmpty || !_underSnapshot.allowSnapshotting) return;
    _rearming = true;
    final hero = this.hero;
    if (hero != null) {
      _underSnapshot.clear();
      _textureSource = KHeroRegistry.sourceOf(hero);
      KHeroRegistry.setHidden(hero, true);
    }
    overlayEntries.first.opaque = false;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _rearming = false;
      final c = controller;
      // A drag or the way out began meanwhile: they own the card and the
      // overlay now.
      if (c == null || !isActive || !c.isCompleted || _close != null) return;
      if (_dragActive || _dragOffset != Offset.zero) return;
      if (overlayEntries.isNotEmpty) overlayEntries.first.opaque = opaque;
      if (hero != null) KHeroRegistry.setHidden(hero, false);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _setUnder(null);
    final hero = this.hero;
    if (hero != null) {
      // Disposal can land while the tree is locked; unhide after the frame.
      SchedulerBinding.instance.addPostFrameCallback((_) => KHeroRegistry.setHidden(hero, false));
      SchedulerBinding.instance.ensureVisualUpdate();
    }
    if (_underSnapshot.allowSnapshotting) {
      // Removed mid-flight: hand the page underneath back live.
      SchedulerBinding.instance.addPostFrameCallback((_) => _underSnapshot.allowSnapshotting = false);
      SchedulerBinding.instance.ensureVisualUpdate();
    }
    controller
      ?..removeStatusListener(_handleStatus)
      ..removeListener(_handleTick);
    _dropHeroArt();
    _heroArtImage.dispose();
    _dragK?.dispose();
    _underLive?.dispose();
    _art?.dispose();
    _pageSnapshot.dispose();
    _disposed = true;
    _warm.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    // Own backdrop group: the page's glass must sample this page, not the
    // backdrop the page underneath captured (it is painted during the
    // transition and while dragging).
    return BackdropGroup(child: builder(context));
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // A detail page opened from this one draws this one's receding look here.
    return KUnderneath(
      route: this,
      child: _KDetailFrame(route: this, child: child),
    );
  }

  /// The page underneath scales to ~0.94 and dims while this page is up, and
  /// comes back as the user drags this one away. That look is drawn by the
  /// [KUnderneath] the page underneath always has in its own transitions, not
  /// by wrapping it from here: a delegated transition that wraps changes the
  /// shape of the tree above the whole page underneath when this page is
  /// pushed and again when it has left, and Flutter then tears every widget
  /// of that page down and builds and lays it out again (on Home: every row
  /// and card, 50–100 ms on a phone, in the first frame of the flight and
  /// right after the last). Returning null keeps that shape: Flutter still
  /// hands the page underneath a still secondary animation, so its own
  /// transition (the iOS parallax slide) stays put under this page. Only a
  /// page without a [KUnderneath] is still wrapped from here.
  @override
  DelegatedTransitionBuilder? get delegatedTransition => _delegateUnderneath;

  Widget? _delegateUnderneath(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    final under = _under;
    if (under != null && KUnderneath._hosts(under)) return null;
    // A page whose route has no [KUnderneath] (not built with
    // `KinoraPageTransitionsBuilder`): wrapped from here, at that cost.
    return _wrapUnderneath(context, animation, secondaryAnimation, allowSnapshotting, child);
  }

  Widget? _wrapUnderneath(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null) return null;
    return AnimatedBuilder(
      animation: _visual ?? secondaryAnimation,
      builder: (context, child) {
        final e = _underExposure(secondaryAnimation.value);
        // Never a filtered transform: see [_underLive].
        return Transform.scale(
          scale: _underScaleAt(e),
          alignment: const Alignment(0, -0.2),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              Positioned.fill(
                child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, _underDim * e))),
              ),
            ],
          ),
        );
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handleUnderPointerDown,
        child: RepaintBoundary(
          child: allowSnapshotting
              ? _KCappedSnapshot(controller: _underSnapshot, painter: _snapshotPainter, child: child)
              : child,
        ),
      ),
    );
  }

  // The route this page covers, told to its [KUnderneath].
  Route<dynamic>? _under;

  void _setUnder(Route<dynamic>? route) {
    if (identical(route, _under)) return;
    final old = _under;
    if (old != null) {
      final cover = KUnderneath._coverOf(old);
      if (identical(cover.value, this)) cover.value = null;
    }
    _under = route;
    if (route != null) KUnderneath._coverOf(route).value = this;
  }

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    _setUnder(previousRoute);
  }

  static final _KSnapshotPainter _snapshotPainter = _KSnapshotPainter();

  double _underExposure(double t) {
    final p = (_dragOffset.distance / _scaleDistance).clamp(0.0, 1.0);
    return t.clamp(0.0, 1.0) * (1 - 0.6 * p);
  }

  Offset get _dragOffset => _dragDelta.value * (_dragK?.value ?? 0);

  void _handleStatus(AnimationStatus status) {
    final hero = this.hero;
    switch (status) {
      case AnimationStatus.completed:
        _underTouched = false;
        _underLive?.value = 1;
        _arrived = false;
        _art?.value = 0;
        if (_dragActive || _dragOffset != Offset.zero) {
          // A drag is holding the page off full screen: keep the page below painted.
          if (overlayEntries.isNotEmpty) overlayEntries.first.opaque = false;
        } else if (hero != null) {
          KHeroRegistry.setHidden(hero, false);
        }
      case AnimationStatus.dismissed:
        if (hero != null) KHeroRegistry.setHidden(hero, false);
      case AnimationStatus.forward:
      case AnimationStatus.reverse:
        break;
    }
    // With the card: it is shown again in the very frame the textures (and,
    // on the way out, this route) go away.
    _syncSnapshots();
  }

  // ---------------------------------------------------------------- drag

  bool get _canStartDrag {
    final nav = navigator;
    final c = controller;
    if (nav == null || c == null || _dragActive || _close != null) return false;
    if (!isCurrent || isFirst || willHandlePopInternally) return false;
    // A PopScope saying no (an open sheet, keyboard/TV back handling) wins.
    if (popDisposition == RoutePopDisposition.doNotPop) return false;
    if (c.status == AnimationStatus.reverse || c.isDismissed) return false;
    return !nav.userGestureInProgress;
  }

  void _handleDragStart(Offset globalPosition) {
    if (_dragActive || _close != null) return;
    _dragActive = true;
    navigator?.didStartUserGesture();
    final k = _dragK!;
    if (k.isAnimating || k.value != 0) {
      // Grabbed while springing back: continue from where it is.
      _dragDelta.value = _dragDelta.value * k.value;
    } else {
      _origin = _overlayOrigin();
      _dragDelta.value = Offset.zero;
      _dragOrigin = globalPosition - _origin;
    }
    k.stop();
    k.value = 1;
    final c = controller!;
    if (c.isAnimating) c.stop(); // grabbed mid-open
    if (overlayEntries.isNotEmpty) overlayEntries.first.opaque = false;
    _hideCard();
    // Grabbed mid-open: the page, not the card artwork, follows the finger.
    final art = _art!;
    if (art.value > 0) art.animateTo(0, duration: _artIn, curve: Curves.easeOut);
    _syncSnapshots();
  }

  void _handleDragUpdate(Offset delta) {
    if (!_dragActive) return;
    _dragDelta.value += delta;
  }

  void _handleDragEnd(Offset velocity) {
    if (!_dragActive) return;
    _dragActive = false;
    navigator?.didStopUserGesture();
    final off = _dragOffset;
    final dist = off.distance;
    final away = dist > 0.5 ? (velocity.dx * off.dx + velocity.dy * off.dy) / dist : 0.0;
    final dismiss = (dist > dismissDistance && away > -300) || away > dismissVelocity;
    if (dismiss && isCurrent) {
      _beginClose(velocity: velocity, fromDrag: true);
      navigator?.pop();
    } else {
      _springBack(velocity);
    }
  }

  void _springBack(Offset velocity) {
    final k = _dragK!;
    final d = _dragDelta.value;
    final dk = d.distanceSquared > 1 ? (velocity.dx * d.dx + velocity.dy * d.dy) / d.distanceSquared : 0.0;
    k
        .animateWith(SpringSimulation(KMotion.smooth, k.value, 0, dk.clamp(-30.0, 30.0), tolerance: _tolerance))
        .then((_) => _settleDrag());
    final c = controller!;
    if (c.value < 1 && !c.isAnimating) {
      c.animateWith(SpringSimulation(KMotion.smooth, c.value, 1, 0, snapToEnd: true, tolerance: _tolerance));
    }
    _syncSnapshots();
  }

  void _settleDrag() {
    if (_dragActive || _close != null) return;
    _dragK!.value = 0;
    _dragDelta.value = Offset.zero;
    final c = controller!;
    if (c.isCompleted && isActive) {
      if (overlayEntries.isNotEmpty) overlayEntries.first.opaque = opaque;
      final hero = this.hero;
      if (hero != null) KHeroRegistry.setHidden(hero, false);
    }
    _syncSnapshots();
  }

  // ---------------------------------------------------------------- close

  /// Freezes the current on-screen frame (drag included) as the start of the
  /// exit and picks how to leave. Runs for drag dismissals and plain pops.
  void _beginClose({Offset velocity = Offset.zero, bool fromDrag = false}) {
    final nav = navigator;
    if (nav != null) _reduced = KMotion.reduced(nav.context);
    _origin = _overlayOrigin();
    final size = _size ?? (nav != null ? MediaQuery.sizeOf(nav.context) : Size.zero);
    final c = controller!;
    final t = c.value;
    final g = _geometry(size, t);
    final dragged = fromDrag || _dragOffset != Offset.zero;
    final hero = this.hero;
    // A card under the floating tab bar would take the flight on top of the
    // bar and then drop behind it: scroll it clear first (the list is still
    // covered by this page), and land where it will be.
    var moved = Offset.zero;
    if (hero != null && !_reduced) {
      final reveal = KHeroRegistry.revealFor(hero);
      if (reveal != null) {
        moved = reveal;
        // The texture of the page underneath shows the list where it was.
        _underSnapshot.clear();
      }
    }
    final card = hero != null ? _cardRectNow(size, shift: moved) : null;

    final _KClose style;
    if (_reduced) {
      style = _KClose.plain;
    } else if (hero != null) {
      style = card != null ? _KClose.card : _KClose.fade;
    } else {
      style = dragged ? _KClose.fade : _KClose.slide;
    }

    _anchor = g.frame;
    _anchorRadius = g.radius;
    _anchorT = t;
    _closeTarget = card;
    _closeStartTarget = card;
    _closeSource = style == _KClose.card ? KHeroRegistry.sourceOf(hero!) : null;
    _fadeKeepsArt = false;
    _arrived = false;
    _close = style;

    // Carry the finger's speed into the exit spring (route units per second).
    var du = 0.0;
    if (velocity != Offset.zero) {
      if (style == _KClose.card && card != null) {
        final toCard = card.center - g.frame.center;
        if (toCard.distanceSquared > 1) {
          du = -(velocity.dx * toCard.dx + velocity.dy * toCard.dy) / toCard.distanceSquared;
        }
      } else {
        du = -velocity.distance / 1000;
      }
    }
    _closeVelocity = (du.clamp(-8.0, 0.0)) * t;

    _dragK?.stop();
    _dragK?.value = 0;
    _dragDelta.value = Offset.zero;
    if (_dragActive) {
      _dragActive = false;
      nav?.didStopUserGesture();
    }
    if (style == _KClose.card) {
      _hideCard();
    } else if (hero != null) {
      // No card to land in: none stays hidden under a page that fades out.
      KHeroRegistry.setHidden(hero, false);
      if (_textureSource != null) {
        // ...and the texture of the page underneath has a hole where it was.
        _underSnapshot.clear();
        _textureSource = null;
      }
    }
    // The card artwork covers the page before the frame gets small.
    final art = _art!;
    if (style == _KClose.card) {
      art.animateTo(1, duration: _artIn, curve: Curves.easeOut);
    } else {
      art
        ..stop()
        ..value = 0;
    }
    _syncSnapshots();
  }

  Offset _overlayOrigin() {
    final box = navigator?.overlay?.context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) return box.localToGlobal(Offset.zero);
    return _origin;
  }

  bool _refreshScheduled = false;

  /// Tracks the card while flying back to it (it moves a little as the page
  /// under it scales back up). The flight is given up, the card shown again
  /// and the page faded out where it is, as soon as the card is not the place
  /// to land any more:
  /// * it is gone (disposed, scrolled out) or shows another item now;
  /// * another card stands for the item (its row was rebuilt or reordered);
  /// * it jumped (a reorder moved it: the first layout after this page stops
  ///   covering the one below is where a reorder made under cover shows up);
  /// * the user touched the page underneath and scrolled it away.
  /// Flying on would land the artwork on the wrong card, or on none.
  void _scheduleTargetRefresh() {
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      final size = _size;
      if (_close != _KClose.card || size == null) return;
      final rect = _cardRectNow(size);
      final hero = this.hero;
      final prev = _closeTarget ?? _closeStartTarget;
      if (rect == null ||
          (hero != null && !identical(KHeroRegistry.sourceOf(hero), _closeSource)) ||
          (prev != null && (rect.center - prev.center).distance > math.max(24.0, 0.35 * rect.shortestSide))) {
        _handoffCloseToFade(size);
        return;
      }
      if (_underTouched) {
        final movedAway =
            (prev != null && (rect.center - prev.center).distance > 28) ||
            (_closeStartTarget != null && (rect.center - _closeStartTarget!.center).distance > 60);
        if (movedAway) {
          _handoffCloseToFade(size);
          return;
        }
      }
      _closeTarget = rect;
    });
  }

  void _handoffCloseToFade(Size size) {
    final c = controller;
    if (c == null || _close != _KClose.card || c.isDismissed) return;
    final t = c.value;
    final g = _geometry(size, t, refresh: false);
    final hero = this.hero;
    if (hero != null) KHeroRegistry.setHidden(hero, false);
    _anchor = g.frame;
    _anchorRadius = g.radius;
    _anchorT = math.max(t, 0.05);
    _fadeKeepsArt = (_art?.value ?? 0) > 0;
    _close = _KClose.fade;
    _closeSource = null;
    // The texture of the page underneath has a hole where the card was, and
    // may show rows that have moved since: draw that page live from here on.
    _markUnderTouched();
    _syncSnapshots();
    if (t <= 0.01) {
      c
        ..value = 0
        ..animateBack(0);
    } else {
      c.animateBack(0, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
    }
  }

  /// The card's rect now, in route coordinates, if it is mostly on screen.
  /// Only call between frames (event handlers, post-frame callbacks).
  /// [shift] is a move already made that the next layout will show.
  Rect? _cardRectNow(Size size, {Offset shift = Offset.zero}) {
    final hero = this.hero;
    if (hero == null) return null;
    final global = KHeroRegistry.rectFor(hero);
    if (global == null || global.isEmpty) return null;
    final r = global.shift(shift - _origin);
    final visible = r.intersect(Offset.zero & size);
    if (visible.width <= 0 || visible.height <= 0) return null;
    if (visible.width * visible.height < 0.4 * r.width * r.height) return null;
    return r;
  }

  /// Corner radius [u] of the way from the card (0) to the frame the flight
  /// starts or ends at (1, corners [fullRadius]).
  ///
  /// Linear from the card's radius to [fullRadius] would leave a page that
  /// comes from full screen (radius 0) nearly square for the whole visible
  /// travel and round it only as it lands. Instead the corners follow the
  /// frame's size, from the card's radius up to the drag radius, and only blend
  /// into [fullRadius] over the last [_edgeTravel] next to the full frame.
  /// Exactly [cardRadius] at the card, overshoot included.
  static double _flightRadius(double cardRadius, double fullRadius, double u) {
    final c = u.clamp(0.0, 1.0);
    final travel = lerpDouble(cardRadius, math.max(fullRadius, _dragRadius), c)!;
    final edge = (1 - (1 - c) / _edgeTravel).clamp(0.0, 1.0);
    if (edge >= 1) return fullRadius;
    return lerpDouble(travel, fullRadius, edge * edge)!;
  }

  _KGeom _geometry(Size size, double t, {bool refresh = true}) {
    final full = Offset.zero & size;
    final hero = this.hero;
    final cardRadius = hero?.borderRadius.topLeft.x ?? KRadii.poster;
    final sign = _rtl ? -1.0 : 1.0;
    Rect frame;
    double radius;
    var art = 0.0;
    var opacity = 1.0;

    final close = _close;
    if (close == null) {
      final p = _openProgress(t);
      if (_reduced) {
        frame = full;
        radius = 0;
        opacity = p.clamp(0.0, 1.0);
      } else if (hero != null) {
        final from = _openFrom ??= hero.rect.shift(-_origin);
        frame = Rect.lerp(from, full, p)!;
        radius = _flightRadius(cardRadius, 0, p);
        art = _art?.value ?? 0;
      } else {
        frame = full.shift(Offset(size.width * (1 - p) * sign, 0));
        radius = 0;
      }
    } else {
      final u = _anchorT <= 1e-3 ? 0.0 : t / _anchorT;
      switch (close) {
        case _KClose.card:
          final target = _closeTarget ?? Rect.fromCenter(center: full.center, width: 1, height: 1);
          if (refresh) _scheduleTargetRefresh();
          if (u < 0) {
            // Preserve card aspect ratio on negative spring overshoot; scaling
            // by _anchorT prevents fast mid-open pops from amplifying overshoot.
            final overshoot = (u * _anchorT * 0.6).clamp(-0.03, 0.0);
            final s = 1.0 + overshoot;
            frame = Rect.fromCenter(
              center: target.center,
              width: math.max(1.0, target.width * s),
              height: math.max(1.0, target.height * s),
            );
          } else {
            frame = Rect.lerp(target, _anchor, u.clamp(0.0, 1.0))!;
          }
          radius = _flightRadius(cardRadius, _anchorRadius, u);
          if (hero != null) art = _art?.value ?? 1;
        case _KClose.fade:
          final uf = u.clamp(0.0, 1.0);
          final target = Rect.fromCenter(center: full.center, width: _anchor.width * 0.5, height: _anchor.height * 0.5);
          frame = Rect.lerp(target, _anchor, uf)!;
          radius = lerpDouble(_dragRadius, _anchorRadius, uf)!;
          opacity = ((uf - 0.1) / 0.9).clamp(0.0, 1.0);
          if (_fadeKeepsArt && hero != null) art = _art?.value ?? 0;
        case _KClose.slide:
          frame = _anchor.shift(Offset(size.width * (1 - u) * sign, 0));
          radius = _anchorRadius;
        case _KClose.plain:
          frame = _anchor;
          radius = _anchorRadius;
          opacity = t.clamp(0.0, 1.0);
      }
    }

    final off = _dragOffset;
    if (off != Offset.zero) {
      final p = (off.distance / _scaleDistance).clamp(0.0, 1.0);
      final s = 1 - (1 - _minDragScale) * p;
      final o = _dragOrigin;
      frame = Rect.fromLTRB(
        o.dx + (frame.left - o.dx) * s + off.dx,
        o.dy + (frame.top - o.dy) * s + off.dy,
        o.dx + (frame.right - o.dx) * s + off.dx,
        o.dy + (frame.bottom - o.dy) * s + off.dy,
      );
      radius = math.max(radius * s, _dragRadius * (off.distance / 60).clamp(0.0, 1.0));
    }
    return _KGeom(frame, math.max(0.0, radius), art.clamp(0.0, 1.0), opacity);
  }

  Widget _buildFrame(Size size, Widget page) {
    final g = _geometry(size, controller!.value);
    final w = size.width;
    final h = size.height;
    final f = g.frame;
    final fw = math.max(1.0, f.width);
    final fh = math.max(1.0, f.height);
    // Cover-fit the full-size page into the frame, pinned to the page's top
    // (its hero) so the top of the page is what fades in.
    final s = (w <= 0 || h <= 0) ? 1.0 : math.max(fw / w, fh / h).clamp(1e-3, 100.0);
    final vw = fw / s;
    final vh = fh / s;
    final visible = Rect.fromLTWH((w - vw) / 2, 0, vw, vh);
    final matrix = Matrix4.diagonal3Values(s, s, 1)
      ..setTranslationRaw(f.left - visible.left * s, f.top - visible.top * s, 0);
    final needsClip = g.radius > 0.5 || vw < w - 0.5 || vh < h - 0.5;
    final isOpening = _close == null && !_dragActive && _dragOffset == Offset.zero;
    final liveScaled = !_pageSnapshot.allowSnapshotting && (s - 1).abs() > 1e-3 && (bitmapScaleOnOpen || !isOpening);

    // The page is never faded: it stays opaque under the flying artwork, and
    // the artwork (one image) fades out on top of it. An opacity layer over
    // the whole page would be a full-screen offscreen pass on every frame.
    // Only with the decoded artwork in hand: without it the page itself
    // flies (never a placeholder over it).
    final heroArt = _heroArt;
    final artOpacity = heroArt != null ? g.art : 0.0;

    return _KFade(
      // Only the rare exits without a card to land in (and reduced motion)
      // fade the whole frame; card flights, slides and drags never do, and
      // at 1 this adds no layer at all.
      opacity: g.opacity,
      child: Transform(
        transform: matrix,
        // The way in flies the live page (its artwork is still fading in, so
        // it cannot be a frozen texture as on the way out). Scaled as a
        // bitmap: the page is rasterised at its real size and the picture is
        // scaled, so its text and icons are not rasterised again for every
        // scale of the flight. Not over the snapshot (already a texture) nor
        // at full size (no layer at rest, nor while sliding in).
        filterQuality: liveScaled ? FilterQuality.low : null,
        child: ClipRRect(
          clipper: _RRectClipper(RRect.fromRectAndRadius(visible, Radius.circular(g.radius / s))),
          clipBehavior: needsClip ? Clip.antiAlias : Clip.none,
          child: Stack(
            fit: StackFit.expand,
            children: [
              page,
              Positioned.fromRect(
                rect: visible,
                child: heroArt == null || artOpacity <= 0
                    ? const SizedBox.shrink()
                    : IgnorePointer(
                        child: _KHeroArt(image: heroArt, opacity: artOpacity),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [_inner] with a first step of at most [firstStep] seconds: the time the
/// first frame took beyond that is taken off the clock, for good.
class _KSteadyStart extends Simulation {
  _KSteadyStart(this._inner, {required this.firstStep}) : super(tolerance: _inner.tolerance);

  final Simulation _inner;
  final double firstStep;
  double? _late;

  double _time(double time) {
    if (time <= 0) return 0;
    final late = _late ??= math.max(0.0, time - firstStep);
    return math.max(0.0, time - late);
  }

  @override
  double x(double time) => _inner.x(_time(time));

  @override
  double dx(double time) => _inner.dx(_time(time));

  @override
  bool isDone(double time) => _inner.isDone(_time(time));
}

/// [Opacity] that adds no compositing layer while fully opaque (the
/// framework's [RenderOpacity] is a repaint boundary with an opacity layer at
/// any alpha above 0). The tree shape never changes with [opacity], so the
/// page below keeps its state.
class _KFade extends SingleChildRenderObjectWidget {
  const _KFade({required this.opacity, super.child});
  final double opacity;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKFade(opacity);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderKFade).opacity = opacity;
  }
}

class _RenderKFade extends RenderProxyBox {
  _RenderKFade(double opacity) : _alpha = Color.getAlphaFromOpacity(opacity.clamp(0.0, 1.0));

  int _alpha;

  set opacity(double value) {
    final alpha = Color.getAlphaFromOpacity(value.clamp(0.0, 1.0));
    if (alpha == _alpha) return;
    final wasLayered = _layered;
    _alpha = alpha;
    if (wasLayered != _layered) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  bool get _layered => _alpha > 0 && _alpha < 255;

  @override
  bool get alwaysNeedsCompositing => child != null && _layered;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || _alpha == 0) {
      layer = null;
      return;
    }
    if (_alpha == 255) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushOpacity(offset, _alpha, super.paint, oldLayer: layer as OpacityLayer?);
  }
}

/// Paints a route snapshot with bilinear filtering (the default painter uses
/// nearest-neighbour, which shimmers while the texture is scaled).
class _KSnapshotPainter extends SnapshotPainter {
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(PaintingContext context, Offset offset, Size size, PaintingContextCallback painter) {
    painter(context, offset);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(image, Offset.zero & sourceSize, offset & size, _paint);
  }

  @override
  bool shouldRepaint(_KSnapshotPainter oldPainter) => false;
}

/// The card's artwork flying over the page: [opacity] is applied to the image
/// paint itself (no layer). The image is already decoded (the route holds it),
/// so it paints in the frame it is asked for.
class _KHeroArt extends StatelessWidget {
  const _KHeroArt({required this.image, required this.opacity});
  final ImageInfo image;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return RawImage(
      image: image.image,
      scale: image.scale,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
      opacity: AlwaysStoppedAnimation<double>(opacity),
    );
  }
}

class _RRectClipper extends CustomClipper<RRect> {
  const _RRectClipper(this.rrect);
  final RRect rrect;

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_RRectClipper oldClipper) => oldClipper.rrect != rrect;
}

/// Hosts the gestures and paints the animated frame of a [KDetailRoute].
class _KDetailFrame extends StatefulWidget {
  const _KDetailFrame({required this.route, required this.child});

  final KDetailRoute<dynamic> route;
  final Widget child;

  @override
  State<_KDetailFrame> createState() => _KDetailFrameState();
}

class _KDetailFrameState extends State<_KDetailFrame> {
  late final KDirectionalDragRecognizer _edge;
  late final KDirectionalDragRecognizer _down;
  late final KDirectionalDragRecognizer _anywhere;
  KDirectionalDragRecognizer? _owner;
  bool _atTop = true;
  bool _rtl = false;

  double get _sign => _rtl ? -1 : 1;

  @override
  void initState() {
    super.initState();
    // Edge: mostly toward the trailing side. Added before the page's own
    // recognizers, so it beats horizontal rows under the finger.
    _edge = _wire(KDirectionalDragRecognizer(accepts: (d) => d.dx * _sign > d.dy.abs() * 0.8, debugOwner: this));
    // Pull down while the page is at the top. Added early too, so it beats
    // the page's vertical scroll (which would only overscroll there).
    _down = _wire(KDirectionalDragRecognizer(accepts: (d) => d.dy > d.dx.abs(), debugOwner: this));
    // Anywhere else: added after the page's recognizers, so horizontal card
    // rows keep winning and only "free" areas start a dismiss.
    _anywhere = _wire(KDirectionalDragRecognizer(accepts: (d) => d.dx * _sign > d.dy.abs(), debugOwner: this));
  }

  KDirectionalDragRecognizer _wire(KDirectionalDragRecognizer r) {
    return r
      ..onStart = (details) {
        if (_owner != null) return;
        _owner = r;
        widget.route._handleDragStart(details.globalPosition);
      }
      ..onUpdate = (details) {
        if (_owner == r) widget.route._handleDragUpdate(details.delta);
      }
      ..onEnd = (details) {
        if (_owner != r) return;
        _owner = null;
        widget.route._handleDragEnd(details.velocity.pixelsPerSecond);
      }
      ..onCancel = () {
        if (_owner != r) return;
        _owner = null;
        widget.route._handleDragEnd(Offset.zero);
      };
  }

  @override
  void dispose() {
    _edge.dispose();
    _down.dispose();
    _anywhere.dispose();
    super.dispose();
  }

  bool _isEdge(Offset local) {
    final width = widget.route._size?.width ?? 0;
    return _rtl ? local.dx >= width - KDetailRoute.edgeWidth : local.dx <= KDetailRoute.edgeWidth;
  }

  void _handleEarlyPointerDown(PointerDownEvent event) {
    if (!widget.route._canStartDrag) return;
    if (_isEdge(event.localPosition)) _edge.addPointer(event);
    if (_atTop) _down.addPointer(event);
  }

  void _handleLatePointerDown(PointerDownEvent event) {
    if (!widget.route._canStartDrag || _isEdge(event.localPosition)) return;
    _anywhere.addPointer(event);
  }

  void _track(ScrollMetrics metrics, int depth) {
    // Only the page's own full-height vertical scroll decides "at the top";
    // nested rows and sheet lists don't.
    if (depth != 0 || metrics.axis != Axis.vertical) return;
    // Half the page, not most of it: a list under an app bar and tabs on a
    // short or rotated phone must still count, or the page would look "at the
    // top" forever and every downward drag would dismiss it instead of
    // scrolling back up.
    final height = widget.route._size?.height ?? 0;
    if (metrics.viewportDimension < height * 0.5) return;
    _atTop = metrics.pixels <= metrics.minScrollExtent + 0.5;
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    _rtl = Directionality.of(context) == TextDirection.rtl;
    route._rtl = _rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        route._size = size;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _handleLatePointerDown,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) {
                  _track(n.metrics, n.depth);
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    _track(n.metrics, n.depth);
                    return false;
                  },
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: route._visual!,
                      builder: (context, page) => route._buildFrame(size, page!),
                      child: _KCappedSnapshot(
                        controller: route._pageSnapshot,
                        painter: KDetailRoute._snapshotPainter,
                        child: RepaintBoundary(child: widget.child),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: _handleEarlyPointerDown),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A backdrop filter that changes nothing (the identity colour matrix), over
/// a 2x2 box, while [on]: it only makes the engine draw the frame the way it
/// draws frames with glass. See `KDetailRoute._warm`.
///
/// A render object rather than a [BackdropFilter] under a builder: it is
/// switched from route callbacks, some of which run while the navigator
/// builds, and a repaint is all the switch needs.
class _KBackdropWarm extends LeafRenderObjectWidget {
  const _KBackdropWarm({required this.on});
  final ValueListenable<bool> on;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKBackdropWarm(on);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderKBackdropWarm).on = on;
  }
}

class _RenderKBackdropWarm extends RenderBox {
  _RenderKBackdropWarm(this._on);

  static const double _extent = 2;

  static const ui.ImageFilter _identity = ui.ColorFilter.matrix(<double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  ValueListenable<bool> _on;
  set on(ValueListenable<bool> value) {
    if (identical(value, _on)) return;
    if (attached) _on.removeListener(markNeedsPaint);
    _on = value;
    if (attached) _on.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  final LayerHandle<BackdropFilterLayer> _filterLayer = LayerHandle<BackdropFilterLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _on.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _on.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _filterLayer.layer = null;
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(const Size.square(_extent));

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_on.value || size.isEmpty) {
      layer = null;
      return;
    }
    final filter = (_filterLayer.layer ??= BackdropFilterLayer())..filter = _identity;
    // Clipped: a backdrop filter's layer is as large as the clip around it.
    layer = context.pushClipRect(
      true,
      offset,
      Offset.zero & size,
      (context, offset) => context.pushLayer(filter, (context, offset) {}, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}

/// [SnapshotWidget] whose offscreen capture pixel ratio is capped at
/// [_maxPixelRatio], while restoring the enclosing [MediaQuery] for [child] so
/// layout, text scaling, and image resolution inside the page stay identical.
///
/// The snapshot is only shown while the route is moving or dimmed underneath
/// (`0.94×`). On a 3× DPR phone, capping the transient capture to `1.5×` cuts
/// offscreen pixels and synchronous `toImageSync` raster work by 4×.
/// What a [KDetailRoute] does to the page it covers: that page scales back a
/// little and dims while the detail page is up, is drawn from a texture while
/// either moves, and lets a touch through to itself mid-exit.
///
/// Put in a route's own transitions (see `KinoraPageTransitionsBuilder`), so
/// the page has the same widgets above it whether or not a detail page covers
/// it: with nothing on top it is a plain pass-through. See
/// [KDetailRoute.delegatedTransition] for why the detail page does not wrap
/// the page underneath itself.
class KUnderneath extends StatefulWidget {
  const KUnderneath({super.key, required this.route, required this.child});

  /// The route whose page [child] is.
  final ModalRoute<dynamic> route;
  final Widget child;

  static final Expando<ValueNotifier<KDetailRoute<dynamic>?>> _covers = Expando('KUnderneath');

  static ValueNotifier<KDetailRoute<dynamic>?> _coverOf(Route<dynamic> route) =>
      _covers[route] ??= ValueNotifier<KDetailRoute<dynamic>?>(null);

  static final Expando<int> _hostCount = Expando('KUnderneath hosts');

  static bool _hosts(Route<dynamic> route) => (_hostCount[route] ?? 0) > 0;

  static void _host(Route<dynamic> route, int delta) {
    final n = (_hostCount[route] ?? 0) + delta;
    _hostCount[route] = n > 0 ? n : null;
  }

  @override
  State<KUnderneath> createState() => _KUnderneathState();
}

class _KUnderneathState extends State<KUnderneath> {
  late ValueNotifier<KDetailRoute<dynamic>?> _cover = KUnderneath._coverOf(widget.route)..addListener(_onCover);

  // Stands in for a detail page's texture controller while none covers this
  // one, so the snapshot widget (and the page below it) stays where it is.
  final SnapshotController _idle = SnapshotController();

  @override
  void initState() {
    super.initState();
    KUnderneath._host(widget.route, 1);
  }

  @override
  void didUpdateWidget(KUnderneath old) {
    super.didUpdateWidget(old);
    if (!identical(old.route, widget.route)) {
      KUnderneath._host(old.route, -1);
      KUnderneath._host(widget.route, 1);
      _cover.removeListener(_onCover);
      _cover = KUnderneath._coverOf(widget.route)..addListener(_onCover);
    }
  }

  @override
  void dispose() {
    KUnderneath._host(widget.route, -1);
    _cover.removeListener(_onCover);
    _idle.dispose();
    super.dispose();
  }

  void _onCover() {
    if (!mounted) return;
    // Told mid-build (a route pushed while the navigator builds): after it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _cover.value;
    final allowSnapshotting = widget.route.allowSnapshotting;
    final snapshot = detail?._underSnapshot ?? _idle;
    final Listenable animation = detail?._visual ?? detail?.animation ?? kAlwaysDismissedAnimation;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        var scale = 1.0;
        var dim = 0.0;
        if (detail != null) {
          final e = detail._underExposure(detail.animation?.value ?? 0);
          scale = detail._underScaleAt(e);
          dim = KDetailRoute._underDim * e;
        }
        // A plain transform of a cached layer plus a translucent box: no
        // opacity layer, and the page below is not repainted per frame.
        return Transform.scale(
          scale: scale,
          alignment: const Alignment(0, -0.2),
          // A plain transform also when the page is live (touched mid-exit,
          // or its route does not allow snapshots): see
          // [KDetailRoute._underLive].
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              Positioned.fill(
                child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, dim))),
              ),
            ],
          ),
        );
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: detail?._handleUnderPointerDown,
        child: RepaintBoundary(
          child: allowSnapshotting
              ? _KCappedSnapshot(controller: snapshot, painter: KDetailRoute._snapshotPainter, child: widget.child)
              : widget.child,
        ),
      ),
    );
  }
}

class _KCappedSnapshot extends StatelessWidget {
  const _KCappedSnapshot({required this.controller, required this.painter, required this.child});

  static const double _maxPixelRatio = 1.5;

  final SnapshotController controller;
  final SnapshotPainter painter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context);
    if (dpr == null || dpr <= _maxPixelRatio) {
      return SnapshotWidget(
        controller: controller,
        mode: SnapshotMode.permissive,
        autoresize: true,
        painter: painter,
        child: child,
      );
    }
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(devicePixelRatio: _maxPixelRatio),
      child: SnapshotWidget(
        controller: controller,
        mode: SnapshotMode.permissive,
        autoresize: true,
        painter: painter,
        child: MediaQuery(data: media, child: child),
      ),
    );
  }
}
