import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../home/image_slot.dart';
import '../../motion.dart';
import '../tv_perf.dart';
import '../../tokens.dart';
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

class _KTvFollowBackdropState extends State<KTvFollowBackdrop> with SingleTickerProviderStateMixin {
  /// Oldest first; the last one is on top. The ones under it stay painted
  /// until a newer image replaces them, so a slow image never flashes blank.
  final List<(int, MediaItem)> _layers = [];
  int _nextLayer = 0;
  static const int _maxLayers = 3;

  /// What each layer paints, to drop its decode when the page is covered.
  final Map<int, KImageSlot> _slots = {};
  ValueListenable<TickerModeData>? _tickerMode;
  bool _covered = false;

  late final AnimationController _ambientController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: 1,
  );
  late final CurvedAnimation _ambientAnim = CurvedAnimation(
    parent: _ambientController,
    curve: Curves.easeOutCubic,
  );
  KTvAmbientColors _fromColors = KTvAmbientColors.neutral;
  KTvAmbientColors _toColors = KTvAmbientColors.neutral;
  String? _ambientPath;
  int _ambientGen = 0;
  ImageStream? _ambientStream;
  ImageStreamListener? _ambientListener;
  bool _initializedAmbient = false;

  @override
  void initState() {
    super.initState();
    widget.item.addListener(_onItem);
    final item = widget.item.value;
    if (item != null) _layers.add((_nextLayer++, item));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = tickers..addListener(_onTickerMode);
    }
    if (!_initializedAmbient) {
      _initializedAmbient = true;
      _syncAmbient(widget.item.value);
    }
  }

  /// A page pushed over the Home (a title's detail) is about to decode its own
  /// backdrop: the followed ones go from the image cache now, and come back
  /// (one decode) when the Home does.
  void _onTickerMode() {
    final covered = !(_tickerMode?.value.enabled ?? true);
    if (covered == _covered) return;
    _covered = covered;
    if (covered) {
      _clearAmbientStream();
      if (!KTvPerf.tight) return;
      KTvPerf.evict([for (final slot in _slots.values) slot.current]);
      _slots.clear();
      setState(_layers.clear);
    } else if (_layers.isEmpty && widget.item.value != null) {
      final item = widget.item.value!;
      setState(() => _layers.add((_nextLayer++, item)));
      _syncAmbient(item);
    }
  }

  @override
  void didUpdateWidget(KTvFollowBackdrop old) {
    super.didUpdateWidget(old);
    if (!identical(old.item, widget.item)) {
      old.item.removeListener(_onItem);
      widget.item.addListener(_onItem);
      _syncAmbient(widget.item.value);
    }
  }

  @override
  void dispose() {
    _clearAmbientStream();
    _ambientAnim.dispose();
    _ambientController.dispose();
    widget.item.removeListener(_onItem);
    _tickerMode?.removeListener(_onTickerMode);
    KTvPerf.evict([for (final slot in _slots.values) slot.current]);
    super.dispose();
  }

  void _clearAmbientStream() {
    final stream = _ambientStream;
    final listener = _ambientListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _ambientStream = null;
    _ambientListener = null;
  }

  void _animateColorsTo(KTvAmbientColors next) {
    if (!mounted) return;
    final current = KTvAmbientColors.lerp(_fromColors, _toColors, _ambientAnim.value);
    if (current == next && _toColors == next) return;
    _fromColors = current;
    _toColors = next;
    final duration = KMotion.d(context, const Duration(milliseconds: 450));
    if (duration == Duration.zero) {
      _ambientController.value = 1;
    } else {
      _ambientController.duration = duration;
      unawaited(_ambientController.forward(from: 0));
    }
  }

  void _syncAmbient(MediaItem? item) {
    _clearAmbientStream();
    final gen = ++_ambientGen;
    if (item == null) {
      _ambientPath = null;
      _animateColorsTo(KTvAmbientColors.neutral);
      return;
    }
    final paths = item.heroArtCandidates(containerAspectRatio: 16 / 9);
    final path = paths.isNotEmpty ? paths.first : item.thumbPath;
    if (path == null || path.isEmpty) {
      _ambientPath = null;
      _animateColorsTo(KTvAmbientColors.neutral);
      return;
    }
    if (path == _ambientPath) return;
    _ambientPath = path;

    final cached = KTvAmbientPalette.cached(path);
    if (cached != null) {
      _animateColorsTo(cached);
      return;
    }
    final provider = OptimizedMediaImage.serverImageProvider(
      context,
      client: widget.clientFor(item),
      imagePath: path,
      width: kTvFollowBackdropRequest.width,
      height: kTvFollowBackdropRequest.height,
      imageType: ImageType.art,
    );
    if (provider == null) {
      _animateColorsTo(KTvAmbientColors.neutral);
      return;
    }
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        _clearAmbientStream();
        if (!mounted || gen != _ambientGen) return;
        final clone = info.image.clone();
        unawaited(
          KTvAmbientPalette.extract(path, clone).then((colors) {
            if (!mounted || gen != _ambientGen) return;
            _animateColorsTo(colors);
          }),
        );
      },
      onError: (_, _) {
        _clearAmbientStream();
        if (mounted && gen == _ambientGen) _animateColorsTo(KTvAmbientColors.neutral);
      },
    );
    _ambientStream = stream;
    _ambientListener = listener;
    stream.addListener(listener);
  }

  void _onItem() {
    final item = widget.item.value;
    if (item == null) {
      _syncAmbient(null);
      return; // the layer fades out as a whole
    }
    _syncAmbient(item);
    if (_layers.isNotEmpty && _layers.last.$2.globalKey == item.globalKey) return;
    setState(() {
      // Fully hidden: start over, nothing of the last visit should show.
      if (widget.visible.value == 0) {
        if (KTvPerf.tight) KTvPerf.evict([for (final slot in _slots.values) slot.current]);
        _slots.clear();
        _layers.clear();
      }
      _layers.add((_nextLayer++, item));
      while (_layers.length > _maxLayers) {
        final gone = _slots.remove(_layers.removeAt(0).$1);
        if (KTvPerf.tight) KTvPerf.evict([gone?.current]);
      }
    });
  }

  Widget _image(int id, MediaItem item) {
    final paths = item.heroArtCandidates(containerAspectRatio: 16 / 9);
    final path = paths.isNotEmpty ? paths.first : item.thumbPath;
    return OptimizedMediaImage(
      key: ValueKey(id),
      client: widget.clientFor(item),
      imagePath: path,
      width: kTvFollowBackdropRequest.width,
      height: kTvFollowBackdropRequest.height,
      imageType: ImageType.art,
      heroImageSlot: _slots.putIfAbsent(id, KImageSlot.new),
      fadeInDuration: KMotion.d(context, const Duration(milliseconds: 350)),
      placeholder: (_, _) => const SizedBox.shrink(),
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }

  Widget _ambientWashLayer() => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _ambientAnim,
      builder: (context, _) {
        final c = KTvAmbientColors.lerp(_fromColors, _toColors, _ambientAnim.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [c.primary, c.secondary, c.deep, KColors.bg],
                  stops: const [0.0, 0.42, 0.78, 1.0],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.65, -0.55),
                  radius: 1.15,
                  colors: [c.primary.withValues(alpha: 0.52), const Color(0x00000000)],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.45, 0.55),
                  radius: 1.0,
                  colors: [c.secondary.withValues(alpha: 0.42), const Color(0x00000000)],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: FadeTransition(
          opacity: widget.visible,
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Full-screen Plex-style ambient colour wash sampled from the art.
                _ambientWashLayer(),
                // 2. Larger top-right corner photo, alpha-feathered so its edges
                //    dissolve smoothly into the coloured wash with no visible box.
                Positioned(
                  right: 0,
                  top: 0,
                  width: kTvFollowBackdropW,
                  height: kTvFollowBackdropH,
                  child: RepaintBoundary(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFFFFF), Color(0xE6FFFFFF), Color(0x4DFFFFFF), Color(0x00FFFFFF)],
                        stops: [0.0, 0.40, 0.74, 0.98],
                      ).createShader(bounds),
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (bounds) => const LinearGradient(
                          colors: [Color(0x00FFFFFF), Color(0x33FFFFFF), Color(0xCCFFFFFF), Color(0xFFFFFFFF)],
                          stops: [0.0, 0.18, 0.46, 0.72],
                        ).createShader(bounds),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [for (final (id, item) in _layers) _image(id, item)],
                        ),
                      ),
                    ),
                  ),
                ),
                // 3. Gentle legibility scrims over the coloured wash: keeps the
                //    left title header and the lower rows razor-sharp.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x38000000), Color(0x8A000000)],
                      stops: [0.0, 0.52, 1.0],
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0x59000000), Color(0x26000000), Color(0x00000000)],
                      stops: [0.0, 0.34, 0.58],
                    ),
                  ),
                ),
              ],
            ),
          ),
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
