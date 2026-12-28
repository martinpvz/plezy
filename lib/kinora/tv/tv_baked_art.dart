import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../services/device_performance.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import '../motion.dart';
import 'tv_page_route.dart';
import 'tv_perf.dart';
import '../../utils/route_lookup.dart';

/// A dark gradient laid over artwork (the left and bottom scrims of the pages).
@immutable
class KTvScrim {
  const KTvScrim(this.gradient, {this.bleedBottom = 0});

  final LinearGradient gradient;

  /// The gradient is laid out this much past the bottom edge (the Home hero's
  /// fade reaches 1 px past its box so no seam shows against the page).
  final double bleedBottom;

  @override
  bool operator ==(Object other) => other is KTvScrim && other.gradient == gradient && other.bleedBottom == bleedBottom;

  @override
  int get hashCode => Object.hash(gradient, bleedBottom);
}

/// Where a baked backdrop comes from and how it is laid into its box.
@immutable
class KTvArtSource {
  const KTvArtSource({
    required this.provider,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.quality = FilterQuality.medium,
  });

  final ImageProvider provider;
  final BoxFit fit;
  final Alignment alignment;
  final FilterQuality quality;

  @override
  bool operator ==(Object other) =>
      other is KTvArtSource &&
      other.provider == provider &&
      other.fit == fit &&
      other.alignment == alignment &&
      other.quality == quality;

  @override
  int get hashCode => Object.hash(provider, fit, alignment, quality);
}

/// Renders artwork plus its scrims into ONE [ui.Image].
abstract final class KTvBake {
  /// The widest a baked backdrop is (a 4K TV gets a 1080p bake, scaled up by
  /// the compositor): 8 MB at most per image.
  static const double maxWidth = 1920;

  /// The widest on the reduced tier ([KTvPerf.tight]): the artwork there is
  /// requested at most 1280 x 720, so a wider bitmap only holds interpolated
  /// pixels (1920 x 1080 = 8.3 MB against 3.7 MB, CPU copy and texture alike).
  static const double reducedMaxWidth = 1280;

  /// How many bakes finished (tests).
  @visibleForTesting
  static int debugBakes = 0;

  /// Device pixels per canvas pixel for a [logical] box: the canvas' own pixel
  /// ratio (the real one times the canvas scale), never more than the physical
  /// screen has, never wider than [maxWidth] ([reducedMaxWidth] on the reduced tier, or [capWidth]).
  static double ratioFor(BuildContext context, Size logical, {double? capWidth}) {
    if (logical.isEmpty) return 1;
    var ratio = MediaQuery.devicePixelRatioOf(context);
    final physical = View.maybeOf(context)?.physicalSize;
    if (physical != null && !physical.isEmpty) {
      ratio = math.min(ratio, math.min(physical.width / logical.width, physical.height / logical.height));
    }
    final widest = KTvPerf.tight ? reducedMaxWidth : maxWidth;
    ratio = math.min(ratio, math.min(widest, capWidth ?? widest) / logical.width);
    return math.max(ratio, 0.1);
  }

  /// [source] cover-fitted (per [fit] / [alignment]) into [logical], then every
  /// scrim over it, at [ratio] pixels per logical pixel.
  static Future<ui.Image> render({
    required ui.Image source,
    required Size logical,
    required double ratio,
    BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center,
    FilterQuality quality = FilterQuality.medium,
    List<KTvScrim> scrims = const [],
    double imageScale = 1,
  }) async {
    final (picture, width, height) = _record(
      source: source,
      logical: logical,
      ratio: ratio,
      fit: fit,
      alignment: alignment,
      quality: quality,
      scrims: scrims,
      imageScale: imageScale,
    );
    try {
      final image = await picture.toImage(width, height);
      debugBakes++;
      return image;
    } finally {
      picture.dispose();
    }
  }

  /// [render] without waiting for the raster thread: for a small, short-lived
  /// bitmap that must be on screen in the very next frame ([KTvArtHint]).
  static ui.Image renderNow({
    required ui.Image source,
    required Size logical,
    required double ratio,
    BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center,
    List<KTvScrim> scrims = const [],
  }) {
    final (picture, width, height) = _record(
      source: source,
      logical: logical,
      ratio: ratio,
      fit: fit,
      alignment: alignment,
      quality: FilterQuality.low,
      scrims: scrims,
    );
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  static (ui.Picture, int, int) _record({
    required ui.Image source,
    required Size logical,
    required double ratio,
    required BoxFit fit,
    required Alignment alignment,
    required FilterQuality quality,
    required List<KTvScrim> scrims,
    double imageScale = 1,
  }) {
    final width = math.max(1, (logical.width * ratio).round());
    final height = math.max(1, (logical.height * ratio).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(width / logical.width, height / logical.height);
    paintImage(
      canvas: canvas,
      rect: Offset.zero & logical,
      image: source,
      fit: fit,
      alignment: alignment,
      filterQuality: quality,
      scale: imageScale,
    );
    for (final scrim in scrims) {
      final rect = Rect.fromLTWH(0, 0, logical.width, logical.height + scrim.bleedBottom);
      canvas.drawRect(rect, Paint()..shader = scrim.gradient.createShader(rect, textDirection: TextDirection.ltr));
    }
    return (recorder.endRecording(), width, height);
  }
}

/// A full-bleed backdrop (artwork + scrims) that is rendered ONCE into a single
/// bitmap and from then on drawn as a single image.
///
/// The live layers (a full-screen image and one or two full-screen gradients)
/// are blended again every frame a repaint boundary above them repaints, which
/// on a stick GPU costs more than a frame while only a button changes. Until
/// the bake is ready (the artwork has loaded and its fade-in has run) the live
/// layers are shown, so the page never waits; when the artwork or the box
/// changes the bake is dropped and made again.
///
/// Only [OptimizedMediaImage] or [Image] artwork (or an explicit [source]) can be baked;
/// anything else just shows [art] and the scrims live.
///
/// Inside a route that reveals itself ([KTvRouteRevealScope]) the baked image
/// fades in and out with the route by paint alpha, no layer: the artwork that
/// is not baked yet waits for the route to land instead of animating live. When
/// the route brought a picture to open on ([KTvArtHint]) that one is drawn, with
/// the same scrims, from the first frame, and the artwork dissolves in over it
/// once it is baked: the page never shows black or a grey placeholder.
class KTvBakedArt extends StatefulWidget {
  const KTvBakedArt({
    super.key,
    required this.size,
    required this.art,
    this.scrims = const [],
    this.source,
    this.enabled = true,
    this.fadeOn,
    this.opacityOf,
    this.capWidth,
  });

  /// The box it fills, in canvas pixels.
  final Size size;

  /// The live artwork, shown until the bake is ready.
  final Widget art;
  final List<KTvScrim> scrims;

  /// Overrides what is derived from [art].
  final KTvArtSource? source;

  /// False keeps the live layers (a trailer plays over them).
  final bool enabled;

  /// Repaint trigger and value for a fade that is not the route's (the Home
  /// hero's crossfade): [opacityOf] is read whenever [fadeOn] notifies.
  final Listenable? fadeOn;
  final double Function()? opacityOf;

  /// Bakes at most this many pixels wide (a soft, stretched backdrop does not
  /// need 1920).
  final double? capWidth;

  @override
  State<KTvBakedArt> createState() => KTvBakedArtState();
}

/// The baked backdrops alive now, so that [KTvPlayerRelease] can let go of the
/// ones a playing film covers.
abstract final class KTvBakeRegistry {
  static final Set<KTvBakedArtState> states = {};
}

class KTvBakedArtState extends State<KTvBakedArt> with SingleTickerProviderStateMixin {
  /// How long the artwork takes to dissolve in over the opening picture.
  static const Duration hintDissolve = Duration(milliseconds: 280);

  /// The opening picture with the scrims on it; null without one, and once the
  /// artwork has replaced it.
  ui.Image? _opening;
  bool _openingTaken = false;
  late final AnimationController _arrival = AnimationController(vsync: this)..addStatusListener(_onArrival);

  /// Whether the opening picture (or the artwork dissolving in over it) shows.
  @visibleForTesting
  bool get opening => _opening != null;

  void _takeOpening() {
    if (_openingTaken) return;
    _openingTaken = true;
    if (!widget.enabled || widget.size.isEmpty || _baked != null) return;
    final hint = KTvRouteRevealScope.maybeOf(context)?.artHint;
    if (hint == null || !hint.usable) return;
    final bound = _derive();
    _opening = KTvBake.renderNow(
      source: hint.image,
      logical: widget.size,
      ratio: KTvBake.ratioFor(context, widget.size, capWidth: hint.soft ? 320 : 960),
      alignment: hint.soft ? Alignment.center : bound?.alignment ?? Alignment.center,
      scrims: widget.scrims,
    );
  }

  void _dropOpening() {
    _arrival.stop();
    _opening?.dispose();
    _opening = null;
  }

  void _onArrival(AnimationStatus status) {
    if (status == AnimationStatus.completed && _opening != null) setState(_dropOpening);
  }

  ui.Image? _baked;
  bool _released = false;
  KTvArtSource? _bound;
  Size? _boundSize;
  double? _boundRatio;
  List<KTvScrim>? _boundScrims;
  int _gen = 0;
  Timer? _timer;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Future<void>? _inFlight;

  /// The baked bitmap, or null while the live layers are up. Owned by this
  /// state: [ui.Image.clone] it to keep it.
  ui.Image? get image => _baked;

  /// Resolves once the bake in progress (if any) has finished, or after [timeout].
  Future<void> whenBaked({Duration timeout = const Duration(milliseconds: 500)}) {
    final pending = _inFlight;
    if (pending == null) return Future<void>.value();
    return pending.timeout(timeout, onTimeout: () {});
  }

  @override
  void initState() {
    super.initState();
    KTvBakeRegistry.states.add(this);
  }

  /// Whether the bake was let go for a playing film ([releaseForPlayer]).
  bool get released => _released;

  /// The route this backdrop is on.
  Route<dynamic>? get route => mounted ? routeOf(context) : null;

  /// Drops the bake (and what is in flight) and draws nothing until
  /// [restoreAfterPlayer]: the page is covered by the player, so neither the
  /// bitmap nor the live artwork (which would be decoded again) is needed.
  void releaseForPlayer() {
    if (_released) return;
    _released = true;
    _drop();
    _dropOpening();
    final old = _baked;
    _baked = null;
    old?.dispose();
    _bound = null;
    _boundSize = null;
    _boundRatio = null;
    _boundScrims = null;
    if (mounted) setState(() {});
  }

  /// Makes the bake again after [releaseForPlayer].
  void restoreAfterPlayer() {
    if (!_released) return;
    _released = false;
    if (!mounted) return;
    _sync();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_released) return;
    _takeOpening();
    _sync();
  }

  @override
  void didUpdateWidget(KTvBakedArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_released) return;
    if (identical(oldWidget.art, widget.art) &&
        oldWidget.source == widget.source &&
        oldWidget.size == widget.size &&
        oldWidget.enabled == widget.enabled &&
        oldWidget.capWidth == widget.capWidth &&
        listEquals(oldWidget.scrims, widget.scrims)) {
      return;
    }
    _sync();
  }

  @override
  void dispose() {
    KTvBakeRegistry.states.remove(this);
    _drop();
    _dropOpening();
    _arrival.dispose();
    _baked?.dispose();
    _baked = null;
    super.dispose();
  }

  KTvArtSource? _derive() {
    if (!widget.enabled || widget.size.isEmpty) return null;
    final explicit = widget.source;
    if (explicit != null) return explicit;
    final art = widget.art;
    if (art is Image) {
      final alignment = art.alignment;
      return KTvArtSource(
        provider: art.image,
        fit: art.fit ?? BoxFit.cover,
        alignment: alignment is Alignment ? alignment : Alignment.center,
        quality: art.filterQuality,
      );
    }
    if (art is! OptimizedMediaImage || art.localFilePath != null) return null;
    final path = art.imagePath;
    if (path == null || path.isEmpty) return null;
    final provider = OptimizedMediaImage.serverImageProvider(
      context,
      client: art.client,
      imagePath: path,
      width: art.width ?? widget.size.width,
      height: art.height ?? widget.size.height,
      imageType: art.imageType,
    );
    if (provider == null) return null;
    return KTvArtSource(
      provider: provider,
      fit: art.fit,
      alignment: art.alignment,
      quality: MediaImageHelper.artworkFilterQuality(context, art.imageType),
    );
  }

  Duration get _settle {
    // The live image is not on screen: nothing to wait for.
    if (_opening != null) return Duration.zero;
    final art = widget.art;
    if (art is OptimizedMediaImage && !DevicePerformance.isReduced) {
      // The live image fades in over this long: swap once it has finished.
      return art.fadeInDuration + const Duration(milliseconds: 60);
    }
    return Duration.zero;
  }

  /// The decoded source waiting for its bake to start (see [_onImage]).
  ui.Image? _waiting;
  Completer<void>? _waitingDone;

  /// Stops listening and drops what is in flight; keeps [_baked].
  void _drop() {
    _gen++;
    _timer?.cancel();
    _timer = null;
    _waiting?.dispose();
    _waiting = null;
    final done = _waitingDone;
    _waitingDone = null;
    if (done != null && !done.isCompleted) done.complete();
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _sync() {
    final next = _derive();
    final ratio = next == null ? null : KTvBake.ratioFor(context, widget.size, capWidth: widget.capWidth);
    if (next == _bound &&
        widget.size == _boundSize &&
        ratio == _boundRatio &&
        listEquals(_boundScrims, widget.scrims)) {
      return;
    }
    _drop();
    final old = _baked;
    if (old != null) {
      _baked = null;
      if (next != null && widget.size == _boundSize && KTvRouteRevealScope.maybeOf(context) != null) {
        // The page's artwork changed (the full record names another picture):
        // the new one dissolves in over the old one, never over a placeholder.
        _dropOpening();
        _opening = old;
      } else {
        old.dispose();
      }
    }
    _bound = next;
    _boundSize = widget.size;
    _boundRatio = ratio;
    _boundScrims = widget.scrims;
    if (next == null) return;
    final gen = _gen;
    final stream = next.provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, synchronous) => _onImage(gen, info, synchronous),
      onError: (_, _) {
        if (gen == _gen) _drop();
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _onImage(int gen, ImageInfo info, bool synchronous) {
    if (gen != _gen) {
      info.dispose();
      return;
    }
    // One frame is all a backdrop needs.
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
    final source = info.image.clone();
    final scale = info.scale;
    info.dispose();
    final done = Completer<void>();
    _waiting = source;
    _waitingDone = done;
    _inFlight = done.future;
    _timer?.cancel();
    _timer = Timer(synchronous ? Duration.zero : _settle, () {
      _timer = null;
      _waiting = null;
      unawaited(
        _bake(gen, source, scale).whenComplete(() {
          source.dispose();
          if (!done.isCompleted) done.complete();
          if (identical(_waitingDone, done)) _waitingDone = null;
          if (identical(_inFlight, done.future)) _inFlight = null;
        }),
      );
    });
  }

  Future<void> _bake(int gen, ui.Image source, double scale) async {
    if (!mounted || gen != _gen) return;
    final bound = _bound;
    if (bound == null) return;
    try {
      final image = await KTvBake.render(
        source: source,
        logical: widget.size,
        ratio: _boundRatio ?? 1,
        fit: bound.fit,
        alignment: bound.alignment,
        quality: bound.quality,
        scrims: widget.scrims,
        imageScale: scale,
      );
      if (!mounted || gen != _gen) {
        image.dispose();
        return;
      }
      final old = _baked;
      setState(() {
        _baked = image;
        if (_opening == null) return;
        _arrival.duration = KMotion.d(context, hintDissolve);
        if (_arrival.duration == Duration.zero) {
          _dropOpening();
        } else {
          unawaited(_arrival.forward(from: 0));
        }
      });
      old?.dispose();
    } catch (_) {
      // The live layers stay up.
    }
  }

  Widget _bitmap(ui.Image image, double opacity) => RawImage(
    image: image,
    width: widget.size.width,
    height: widget.size.height,
    fit: BoxFit.fill,
    filterQuality: FilterQuality.low,
    isAntiAlias: false,
    opacity: opacity >= 1 ? null : AlwaysStoppedAnimation<double>(opacity),
  );

  Widget _live(double opacity) {
    Widget layers = Stack(
      fit: StackFit.expand,
      children: [
        widget.art,
        for (final scrim in widget.scrims)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: -scrim.bleedBottom,
            child: DecoratedBox(decoration: BoxDecoration(gradient: scrim.gradient)),
          ),
      ],
    );
    if (opacity < 1) layers = Opacity(opacity: opacity, child: layers);
    return layers;
  }

  @override
  Widget build(BuildContext context) {
    if (_released) {
      // Covered by the player: nothing is drawn. Should the page be on top
      // again before the bake is back, show the live layers meanwhile.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        WidgetsBinding.instance.addPostFrameCallback((_) => restoreAfterPlayer());
        return _live(1);
      }
      return const SizedBox.shrink();
    }
    final reveal = KTvRouteRevealScope.maybeOf(context)?.reveal;
    final merged = Listenable.merge(<Listenable?>[widget.fadeOn, reveal, if (_opening != null) _arrival]);
    return ListenableBuilder(
      listenable: merged,
      builder: (context, _) {
        var opacity = widget.opacityOf?.call() ?? 1.0;
        final revealing = reveal != null && reveal.value < 1;
        if (revealing) opacity *= reveal.value;
        if (opacity <= 0) return const SizedBox.shrink();
        final baked = _baked;
        final openingImage = _opening;
        if (openingImage != null) {
          return Stack(
            fit: StackFit.expand,
            children: [_bitmap(openingImage, opacity), if (baked != null) _bitmap(baked, opacity * _arrival.value)],
          );
        }
        if (baked == null) {
          // Not baked yet: live art, but not animated live inside a route that is still landing.
          if (revealing) return const SizedBox.shrink();
          return _live(opacity);
        }
        return _bitmap(baked, opacity);
      },
    );
  }
}
