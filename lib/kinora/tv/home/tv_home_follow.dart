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
import 'tv_title_block.dart';

/// Where the focused title's backdrop is drawn (Inicio2.dc.html): the right
/// 1280 x 720 of the screen.
const double kTvFollowBackdropW = 1280;
const double kTvFollowBackdropH = 720;

/// The backdrop is requested at this size and scaled up to
/// [kTvFollowBackdropW]: it sits behind gradients, so the saving (about 45 %
/// of the pixels to fetch and decode) is worth the softness.
const Size kTvFollowBackdropRequest = Size(960, 540);

/// Where the Home's rows start (from the top of the screen) once focus is in
/// them, under the info header. Everything of the page above this line (the
/// scrolled hero with its opaque bottom fade, the rows that went by) is clipped
/// away, so the backdrop flows continuously behind the header and the rows.
const double kTvFollowRowTop = 420;

/// "The background follows focus": the backdrop of the focused title on the
/// right of the page, melting into the page colour on its left and under it.
///
/// Cheap by construction: the layer is one repaint boundary, the fade of the
/// whole layer is an opacity, and a change of title only mounts another image
/// above the last ones (which fades in by itself once decoded; nothing is
/// blended while it loads). The callers debounce [item], so rapid D-pad
/// scrolling never decodes a backdrop per card.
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

class _KTvFollowBackdropState extends State<KTvFollowBackdrop> {
  /// Oldest first; the last one is on top. The ones under it stay painted
  /// until a newer image replaces them, so a slow image never flashes blank.
  final List<(int, MediaItem)> _layers = [];
  int _nextLayer = 0;
  static const int _maxLayers = 3;

  /// What each layer paints, to drop its decode when the page is covered.
  final Map<int, KImageSlot> _slots = {};
  ValueListenable<TickerModeData>? _tickerMode;
  bool _covered = false;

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
  }

  /// A page pushed over the Home (a title's detail) is about to decode its own
  /// backdrop: the followed ones go from the image cache now, and come back
  /// (one decode) when the Home does.
  void _onTickerMode() {
    final covered = !(_tickerMode?.value.enabled ?? true);
    if (covered == _covered) return;
    _covered = covered;
    if (covered) {
      if (!KTvPerf.tight) return;
      KTvPerf.evict([for (final slot in _slots.values) slot.current]);
      _slots.clear();
      setState(_layers.clear);
    } else if (_layers.isEmpty && widget.item.value != null) {
      setState(() => _layers.add((_nextLayer++, widget.item.value!)));
    }
  }

  @override
  void didUpdateWidget(KTvFollowBackdrop old) {
    super.didUpdateWidget(old);
    if (!identical(old.item, widget.item)) {
      old.item.removeListener(_onItem);
      widget.item.addListener(_onItem);
    }
  }

  @override
  void dispose() {
    widget.item.removeListener(_onItem);
    _tickerMode?.removeListener(_onTickerMode);
    KTvPerf.evict([for (final slot in _slots.values) slot.current]);
    super.dispose();
  }

  void _onItem() {
    final item = widget.item.value;
    if (item == null) return; // the layer fades out as a whole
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

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: FadeTransition(
          opacity: widget.visible,
          child: RepaintBoundary(
            child: Stack(
              children: [
                Positioned(
                  right: 0,
                  top: 0,
                  width: kTvFollowBackdropW,
                  height: kTvFollowBackdropH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final (id, item) in _layers) _image(id, item),
                      // Left: opaque page colour, clear by 60 %; bottom: clear
                      // until 45 %, the page colour by the end. Same hues as
                      // the page, so no band shows against it.
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [KColors.bg, KColors.bg, Color(0x8C000000), Color(0x00000000)],
                            stops: [0, 0.03, 0.32, 0.6],
                          ),
                        ),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), KColors.bg],
                            stops: [0.45, 0.98],
                          ),
                        ),
                      ),
                    ],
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
