import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_baked_art.dart';
import '../tv_perf.dart';
import '../tv_tokens.dart';
import 'tv_ambient_palette.dart';
import 'tv_title_block.dart';

/// Where the focused title's corner artwork is anchored: slightly larger than
/// 1280 x 720 so it fills more of the upper-right stage while seamlessly
/// feathering into the full-screen ambient colour wash underneath.
const double kTvFollowBackdropW = 1408;
const double kTvFollowBackdropH = 792;

/// The backdrop is requested at this size and scaled up to
/// [kTvFollowBackdropW]: its edges are feathered over an ambient colour wash,
/// so the 45% memory saving stays crisp for low-RAM TVs.
const Size kTvFollowBackdropRequest = Size(960, 540);

/// Where the Home's rows start (from the top of the screen) once focus is in
/// them, under the info header. Everything of the page above this line (the
/// scrolled hero with its opaque bottom fade, the rows that went by) is clipped
/// away, so the backdrop flows continuously behind the header and the rows.
const double kTvFollowRowTop = 420;

/// "The background follows focus": Plex-style full-screen ambient colour wash
/// sampled from the focused title's artwork, paired with the larger top-right
/// corner photo seamlessly alpha-feathered into the wash (zero live blur).
///
/// Cheap by construction: no [BackdropFilter] anywhere; colour extraction uses
/// a 16 x 9 downsample cached in an LRU table; the callers debounce [item] so
/// rapid D-pad scrolling never decodes a backdrop per card.
class KTvFollowBackdrop extends StatefulWidget {
  const KTvFollowBackdrop({super.key, required this.item, required this.visible, required this.clientFor});

  /// The title being followed (null: nothing to draw).
  final ValueListenable<MediaItem?> item;

  /// 0 (hidden) to 1: the layer's opacity.
  final Animation<double> visible;
  final MediaServerClient? Function(MediaItem? item) clientFor;

  @override
  State<KTvFollowBackdrop> createState() => _KTvFollowBackdropState();
}

/// Test hook: the artwork of a followed path (replaces the server image).
@visibleForTesting
ImageProvider? Function(String path)? kTvFollowDebugArtProvider;

/// How many follow backdrops have been baked (tests).
@visibleForTesting
int kTvFollowDebugBakes = 0;

/// The widest the baked backdrop is. The photo source is 960 px wide and the
/// rest is soft gradients, so nothing is lost below 1920.
const double _kBakeCapWidth = 1280;

/// `a * b`, repainting its listener when either changes (no widget rebuild).
class _Product extends Animation<double>
    with AnimationLazyListenerMixin, AnimationLocalListenersMixin, AnimationLocalStatusListenersMixin {
  _Product(this.a, this.b);

  final Animation<double> a;
  final Animation<double> b;

  @override
  double get value => a.value * b.value;

  @override
  AnimationStatus get status => b.status;

  @override
  void didStartListening() {
    a.addListener(notifyListeners);
    b.addListener(notifyListeners);
    b.addStatusListener(notifyStatusListeners);
  }

  @override
  void didStopListening() {
    a.removeListener(notifyListeners);
    b.removeListener(notifyListeners);
    b.removeStatusListener(notifyStatusListeners);
  }
}

class _KTvFollowBackdropState extends State<KTvFollowBackdrop> with SingleTickerProviderStateMixin {
  /// The bake on show, and the one crossfading in over it (opacity by paint
  /// alpha: no layer). Steady state is [_base] alone.
  ui.Image? _base;
  ui.Image? _incoming;
  late final AnimationController _fade = AnimationController(vsync: this)..addStatusListener(_onFadeStatus);
  late final Animation<double> _incomingOpacity = _Product(widget.visible, _fade);

  Size _size = Size.zero;
  String? _wanted;

  /// The path of the bake last put on show.
  String? _shownPath;
  int _gen = 0;
  ImageProvider? _provider;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    widget.item.addListener(_onItem);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = tickers..addListener(_onTickerMode);
    }
  }

  @override
  void didUpdateWidget(KTvFollowBackdrop old) {
    super.didUpdateWidget(old);
    if (!identical(old.item, widget.item)) {
      old.item.removeListener(_onItem);
      widget.item.addListener(_onItem);
      _sync(widget.item.value);
    }
  }

  @override
  void dispose() {
    _gen++;
    _clearStream();
    widget.item.removeListener(_onItem);
    _tickerMode?.removeListener(_onTickerMode);
    _fade.dispose();
    _base?.dispose();
    _incoming?.dispose();
    _base = _incoming = null;
    KTvPerf.evict([_provider]);
    super.dispose();
  }

  /// A page pushed over the Home (a title's detail) is about to decode its own
  /// backdrop: ours go now (a tight device), and one is baked again when the
  /// Home returns.
  void _onTickerMode() {
    final covered = !(_tickerMode?.value.enabled ?? true);
    if (covered == _covered) return;
    _covered = covered;
    if (covered) {
      _gen++;
      _clearStream();
      // What was asked but not yet on show was just cancelled: ask again on
      // uncover (a quick Select and Back must not leave the old title's photo).
      if (_wanted != _shownPath) _wanted = null;
      if (!KTvPerf.tight) return;
      KTvPerf.evict([_provider]);
      _provider = null;
      _wanted = null;
      _shownPath = null;
      _fade.stop();
      setState(_dropBakes);
    } else {
      _sync(widget.item.value);
    }
  }

  void _dropBakes() {
    _base?.dispose();
    _incoming?.dispose();
    _base = _incoming = null;
  }

  void _clearStream() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _onItem() => _sync(widget.item.value);

  static String? _pathOf(MediaItem item) {
    final paths = item.heroArtCandidates(containerAspectRatio: 16 / 9);
    return paths.isNotEmpty ? paths.first : item.thumbPath;
  }

  /// Follows [item]: its artwork is resolved, its palette extracted and the
  /// whole backdrop baked, then crossfaded in.
  void _sync(MediaItem? item) {
    if (item == null) return; // the layer fades out as a whole
    if (_size.isEmpty || _covered) return; // started when laid out / uncovered
    final path = _pathOf(item) ?? '';
    if (path == _wanted) return;
    _wanted = path;
    final gen = ++_gen;
    _clearStream();
    // Fully hidden: start over, nothing of the last visit should show.
    if (widget.visible.value == 0 && (_base != null || _incoming != null)) {
      _fade.stop();
      _shownPath = null;
      if (KTvPerf.tight) KTvPerf.evict([_provider]);
      setState(_dropBakes);
    }
    final old = _provider;
    _provider = null;
    if (path.isEmpty) {
      unawaited(_bake(gen, path, null));
      return;
    }
    final provider =
        kTvFollowDebugArtProvider?.call(path) ??
        OptimizedMediaImage.serverImageProvider(
          context,
          client: widget.clientFor(item),
          imagePath: path,
          width: kTvFollowBackdropRequest.width,
          height: kTvFollowBackdropRequest.height,
          imageType: ImageType.art,
        );
    if (provider == null) {
      unawaited(_bake(gen, path, null));
      return;
    }
    _provider = provider;
    if (KTvPerf.tight && old != provider) KTvPerf.evict([old]);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        _clearStream();
        final stale = !mounted || gen != _gen;
        final image = stale ? null : info.image.clone();
        // The listener's own handle: freed here, or the eviction below waits for the GC.
        info.dispose();
        if (image != null) unawaited(_bake(gen, path, image));
      },
      onError: (_, _) {
        _clearStream();
        if (mounted && gen == _gen) unawaited(_bake(gen, path, null));
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  /// Palette + composite for [photo] (owned: disposed here), then shown.
  Future<void> _bake(int gen, String path, ui.Image? photo) async {
    ui.Image? baked;
    try {
      var colors = KTvAmbientColors.neutral;
      if (photo != null) {
        colors = KTvAmbientPalette.cached(path) ?? await KTvAmbientPalette.extract(path, photo.clone());
      }
      if (!mounted || gen != _gen) return;
      final ratio = KTvBake.ratioFor(context, _size, capWidth: _kBakeCapWidth);
      baked = await _render(_size, ratio, colors, photo);
      kTvFollowDebugBakes++;
    } catch (_) {
      // Keeps what is on show.
    } finally {
      photo?.dispose();
    }
    if (baked == null) return;
    if (!mounted || gen != _gen) {
      baked.dispose();
      return;
    }
    _shownPath = path;
    _show(baked);
  }

  void _show(ui.Image next) {
    final duration = KMotion.d(context, const Duration(milliseconds: 450));
    setState(() {
      if (_base == null || duration == Duration.zero) {
        _fade.stop();
        _dropBakes();
        _base = next;
        return;
      }
      // A crossfade still running lands at once under the newer one.
      if (_incoming != null) {
        _base?.dispose();
        _base = _incoming;
      }
      _incoming = next;
      _fade.duration = duration;
      unawaited(_fade.forward(from: 0));
    });
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _incoming == null) return;
    setState(() {
      _base?.dispose();
      _base = _incoming;
      _incoming = null;
    });
  }

  /// The whole backdrop in one bitmap: ambient wash, the title's photo
  /// feathered (alpha, offline) into it, then the legibility scrims.
  static Future<ui.Image> _render(Size logical, double ratio, KTvAmbientColors c, ui.Image? photo) async {
    final width = math.max(1, (logical.width * ratio).round());
    final height = math.max(1, (logical.height * ratio).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(width / logical.width, height / logical.height);
    final full = Offset.zero & logical;
    void fill(Rect rect, Gradient gradient, [BlendMode mode = BlendMode.srcOver, Rect? paintRect]) => canvas.drawRect(
      paintRect ?? rect,
      Paint()
        ..shader = gradient.createShader(rect, textDirection: TextDirection.ltr)
        ..blendMode = mode,
    );

    // 1. Ambient wash.
    fill(
      full,
      LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [c.primary, c.secondary, c.deep, KColors.bg],
        stops: const [0.0, 0.42, 0.78, 1.0],
      ),
    );
    fill(
      full,
      RadialGradient(
        center: const Alignment(-0.65, -0.55),
        radius: 1.15,
        colors: [c.primary.withValues(alpha: 0.52), const Color(0x00000000)],
      ),
    );
    fill(
      full,
      RadialGradient(
        center: const Alignment(0.45, 0.55),
        radius: 1.0,
        colors: [c.secondary.withValues(alpha: 0.42), const Color(0x00000000)],
      ),
    );

    // 2. Photo, top right, feathered with dstIn inside its own layer.
    if (photo != null) {
      final box = Rect.fromLTWH(logical.width - kTvFollowBackdropW, 0, kTvFollowBackdropW, kTvFollowBackdropH);
      // The box's edges fall between bitmap pixels at the bake's scale: the
      // masks overreach them (their gradients clamp: clear past the left and
      // bottom edges), so no anti-aliased sliver of the photo stays unmasked.
      final reach = box.inflate(4);
      canvas.saveLayer(reach, Paint());
      // Cover-fitted like the live image was: a photo whose shape is not the
      // box's is cropped, never stretched.
      paintImage(
        canvas: canvas,
        rect: box,
        image: photo,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        filterQuality: FilterQuality.medium,
      );
      fill(
        box,
        const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0xE6FFFFFF), Color(0x4DFFFFFF), Color(0x00FFFFFF)],
          stops: [0.0, 0.40, 0.74, 0.98],
        ),
        BlendMode.dstIn,
        reach,
      );
      fill(
        box,
        const LinearGradient(
          colors: [Color(0x00FFFFFF), Color(0x33FFFFFF), Color(0xCCFFFFFF), Color(0xFFFFFFFF)],
          stops: [0.0, 0.18, 0.46, 0.72],
        ),
        BlendMode.dstIn,
        reach,
      );
      canvas.restore();
    }

    // 3. Legibility scrims: the left title header and the lower rows.
    fill(
      full,
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00000000), Color(0x38000000), Color(0x8A000000)],
        stops: [0.0, 0.52, 1.0],
      ),
    );
    fill(
      full,
      const LinearGradient(colors: [Color(0x59000000), Color(0x26000000), Color(0x00000000)], stops: [0.0, 0.34, 0.58]),
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  Widget _raw(ui.Image image, Animation<double> opacity) =>
      RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.low, isAntiAlias: false, opacity: opacity);

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (size != _size && size.isFinite && !size.isEmpty) {
              _size = size;
              // A new canvas size: bake again (the next frame; never during build).
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                _wanted = null;
                _sync(widget.item.value);
              });
            }
            final base = _base;
            final incoming = _incoming;
            if (base == null) return const SizedBox.shrink();
            return RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [_raw(base, widget.visible), if (incoming != null) _raw(incoming, _incomingOpacity)],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The info header of the followed title (top left): logo or bold title, the
/// meta line with its badges and a two-line synopsis. A change of title
/// cross-fades the text (opacity only).
class KTvFollowHeader extends StatelessWidget {
  const KTvFollowHeader({super.key, required this.item, required this.visible, required this.clientFor});

  final ValueListenable<MediaItem?> item;
  final Animation<double> visible;
  final MediaServerClient? Function(MediaItem? item) clientFor;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: KTv.padH,
      top: 132,
      width: 900,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: visible,
          child: ValueListenableBuilder<MediaItem?>(
            valueListenable: item,
            builder: (context, item, _) => AnimatedSwitcher(
              duration: KMotion.d(context, const Duration(milliseconds: 200)),
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
              child: item == null
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : _HeaderBody(key: ValueKey(item.globalKey), item: item, client: clientFor(item)),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderBody extends StatelessWidget {
  const _HeaderBody({super.key, required this.item, required this.client});

  final MediaItem item;
  final MediaServerClient? client;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KTvTitle(
          item: item,
          client: client,
          logoWidth: 460,
          logoHeight: 96,
          textWidth: 820,
          fontSize: 76,
          letterSpacing: -2,
        ),
        const SizedBox(height: 16),
        KTvMetaLine(item: item, fontSize: 22),
        if (KTvSynopsis.textFor(item) != null) ...[
          const SizedBox(height: 16),
          KTvSynopsis(item: item, width: 820, fontSize: 23),
        ],
      ],
    );
  }
}

/// Clips away the top [kTvFollowRowTop] x [amount] of its child: the rows that
/// scrolled above the focused one stay out of the header's way. A rectangle
/// clip with a hard edge (never a layer to blend), re-clipped only while
/// [amount] moves.
class KTvTopClip extends StatelessWidget {
  const KTvTopClip({super.key, required this.amount, required this.child});

  final Animation<double> amount;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(clipper: _TopClipper(amount), child: child);
  }
}

class _TopClipper extends CustomClipper<Rect> {
  _TopClipper(this.amount) : super(reclip: amount);

  final Animation<double> amount;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, kTvFollowRowTop * amount.value, size.width, size.height);

  @override
  bool shouldReclip(_TopClipper old) => old.amount != amount;
}
