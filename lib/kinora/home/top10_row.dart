import 'package:flutter/material.dart';
import '../desktop/geometry.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../providers/discover_provider.dart';
import '../../services/settings_service.dart' show ViewMode;
import '../../widgets/media_card.dart';
import '../../widgets/row_image_prefetch.dart';
import '../../widgets/row_proximity.dart';
import '../phone_layout.dart';
import '../tokens.dart';
import 'top10.dart';

/// One rank number as the row paints it: the digits laid out once, a black
/// fill and a 2px white (55 %) outline, Netflix style. Cached per rank for
/// the life of the app: scrolling the row only repaints the cached painters,
/// nothing is laid out again.
class KTop10Rank {
  KTop10Rank._(this.rank, this.glyphSize) {
    final text = '$rank';
    final k = glyphSize / fontSize;
    _fill = _painter(text, TextStyle(foreground: Paint()..color = const Color(0xFF000000)));
    _outline = _painter(
      text,
      TextStyle(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = outlineWidth * (k > 1 ? 1.5 : 1)
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0x8CFFFFFF),
      ),
    );
    width = _fill.width;
    height = _fill.height;
    baseline = _fill.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  }

  static const double fontSize = 128;
  static const double letterSpacing = -8;
  static const double outlineWidth = 2;

  static final Map<(int, double), KTop10Rank> _cache = {};

  /// The cached glyphs of [rank] (1-10), drawn at [fontSize] (the phone's
  /// 128 by default; the TV row asks for its own size).
  static KTop10Rank of(int rank, {double size = fontSize}) =>
      _cache.putIfAbsent((rank, size), () => KTop10Rank._(rank, size));

  TextPainter _painter(String text, TextStyle paintStyle) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: paintStyle.copyWith(
          fontFamily: 'Inter',
          fontSize: glyphSize,
          fontWeight: FontWeight.w900,
          height: 1,
          letterSpacing: letterSpacing * glyphSize / fontSize,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
  }

  final int rank;
  final double glyphSize;
  late final TextPainter _fill;
  late final TextPainter _outline;

  /// Laid-out size of the digits, and where their baseline sits.
  late final double width;
  late final double height;
  late final double baseline;

  void paint(Canvas canvas) {
    // Fill first, outline over it: the stroke is centred on the glyph edge,
    // so painted last it stays fully visible.
    _fill.paint(canvas, Offset.zero);
    _outline.paint(canvas, Offset.zero);
  }
}

/// Paints one cached rank glyph (see [KTop10Rank]).
class KTop10RankPainter extends CustomPainter {
  const KTop10RankPainter(this.glyph);

  final KTop10Rank glyph;

  @override
  void paint(Canvas canvas, Size size) => glyph.paint(canvas);

  @override
  bool shouldRepaint(KTop10RankPainter oldDelegate) => oldDelegate.glyph != glyph;
}

/// The "Top 10 en tu servidor" row: a title with its quiet subtitle over a
/// horizontal, lazily built list of posters, each with its big outlined rank
/// number behind its left side.
class KTop10Row extends StatelessWidget {
  const KTop10Row({super.key, required this.items, this.recent = false, this.onRefresh});

  final List<MediaItem> items;

  /// Ranks the last month (else all time); words the subtitle.
  final bool recent;
  final void Function(MediaItem source)? onRefresh;

  static const double posterWidth = 112;
  static const double posterHeight = 168;

  /// How far the poster covers the number's right side.
  static const double overlap = 16;

  /// Gap between two items.
  static const double gap = 4;

  /// Height of the list: the posters plus room for the press-in scale.
  static const double listHeight = posterHeight + 4;

  /// Size scale of the whole row (poster, rank number, gap): [KTablet.cardScale]
  /// on tablets, 1 on phones.
  static double scaleOf(BuildContext context) => kinoraTablet(context) ? KTablet.cardScale : 1.0;

  @override
  Widget build(BuildContext context) {
    final k = scaleOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(KSpace.screenH + kinoraSidebarInset(context), 4, KSpace.screenH, 10),
          child: Semantics(
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.kinoraHome.top10Title, style: KText.section, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  recent ? t.kinoraHome.top10SubtitleMonth : t.kinoraHome.top10Subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: KColors.textTertiary,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: listHeight * k,
          child: _KWhenNear(
            builder: (context) => _KTop10List(items: items, onRefresh: onRefresh, scale: k),
          ),
        ),
      ],
    );
  }
}

/// The row's list. Cards inflate as they scroll in, not all at once on entry
/// (no scroll cache), so the posters just past the right edge are warmed
/// decode-only (see [RowImagePrefetcher]) to be there when their card is.
class _KTop10List extends StatefulWidget {
  const _KTop10List({required this.items, this.onRefresh, this.scale = 1.0});

  final List<MediaItem> items;
  final double scale;
  final void Function(MediaItem source)? onRefresh;

  @override
  State<_KTop10List> createState() => _KTop10ListState();
}

class _KTop10ListState extends State<_KTop10List> {
  final ScrollController _controller = ScrollController();
  final RowImagePrefetcher _prefetch = RowImagePrefetcher();

  /// Leading edge of each item along the scroll axis, plus the end of the last.
  List<double> _edges = const [];
  List<MediaItem>? _edgesFor;
  bool _warmed = false;
  ValueNotifier<bool>? _verticalScrolling;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    _scheduleWarm();
  }

  @override
  void didUpdateWidget(_KTop10List oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items) || oldWidget.scale != widget.scale) {
      _edgesFor = null;
      _prefetch.reset();
      _warmed = false;
      _scheduleWarm();
    }
  }

  @override
  void dispose() {
    _verticalScrolling?.removeListener(_onVerticalScrollIdle);
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _computeEdges() {
    if (identical(_edgesFor, widget.items)) return;
    _edgesFor = widget.items;
    var x = KSpace.screenH + _inset;
    final edges = <double>[x];
    for (var i = 0; i < widget.items.length; i++) {
      final k = widget.scale;
      x +=
          KTop10Rank.of(i + 1, size: KTop10Rank.fontSize * k).width -
          KTop10Row.overlap * k +
          KTop10Row.posterWidth * k +
          KTop10Row.gap * k;
      edges.add(x);
    }
    _edges = edges;
  }

  /// Index of the item under [x] (clamped to the list).
  int _indexAt(double x) {
    var i = 0;
    while (i < widget.items.length - 1 && _edges[i + 1] <= x) {
      i++;
    }
    return i;
  }

  ImageProvider? _providerFor(BuildContext context, int index) => mediaCardPosterProvider(
    context,
    widget.items[index],
    posterWidth: KTop10Row.posterWidth * widget.scale,
    posterHeight: KTop10Row.posterHeight * widget.scale,
  );

  void _onScroll() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    if (!position.hasPixels || !position.hasViewportDimension) return;
    _computeEdges();
    _prefetch.onScroll(
      context,
      pixels: position.pixels,
      firstVisible: _indexAt(position.pixels),
      lastVisible: _indexAt(position.pixels + position.viewportDimension),
      itemCount: widget.items.length,
      providerFor: _providerFor,
    );
  }

  void _scheduleWarm() {
    if (_warmed) return;
    _warmed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmInitial());
  }

  void _warmInitial() {
    if (!mounted) return;
    // Not while the Home is scrolling: the frames belong to the scroll. Wait
    // for it to stop instead of giving up.
    final vertical = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (vertical != null && vertical.value) {
      if (_verticalScrolling == null) {
        _verticalScrolling = vertical;
        vertical.addListener(_onVerticalScrollIdle);
      }
      return;
    }
    _computeEdges();
    final pixels = _controller.hasClients && _controller.position.hasPixels ? _controller.position.pixels : 0.0;
    final width = context.size?.width ?? MediaQuery.sizeOf(context).width;
    _prefetch.warmInitial(
      context,
      firstVisible: _indexAt(pixels),
      lastVisible: _indexAt(pixels + width),
      itemCount: widget.items.length,
      providerFor: _providerFor,
    );
  }

  void _onVerticalScrollIdle() {
    final notifier = _verticalScrolling;
    if (notifier == null || notifier.value) return;
    notifier.removeListener(_onVerticalScrollIdle);
    _verticalScrolling = null;
    _warmInitial();
  }

  /// Kinora desktop: the sidebar's cover of the start edge (0 elsewhere).
  double _inset = 0;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final inset = kinoraSidebarInset(context);
    if (inset != _inset) {
      _inset = inset;
      _edgesFor = null;
    }
    return ListView.builder(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      addAutomaticKeepAlives: false,
      addSemanticIndexes: false,
      // Cards inflate as they scroll in, not all at once on entry.
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      padding: EdgeInsets.fromLTRB(KSpace.screenH + _inset, 2, KSpace.screenH, 2),
      itemCount: items.length,
      itemBuilder: (context, index) => _KTop10Item(
        key: ValueKey(items[index].globalKey),
        item: items[index],
        rank: index + 1,
        last: index == items.length - 1,
        onRefresh: widget.onRefresh,
        scale: widget.scale,
      ),
    );
  }
}

class _KTop10Item extends StatelessWidget {
  const _KTop10Item({
    super.key,
    required this.item,
    required this.rank,
    required this.last,
    this.onRefresh,
    this.scale = 1.0,
  });

  final MediaItem item;
  final int rank;
  final bool last;
  final double scale;
  final void Function(MediaItem source)? onRefresh;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    final glyph = KTop10Rank.of(rank, size: KTop10Rank.fontSize * k);
    final posterW = KTop10Row.posterWidth * k;
    final posterH = KTop10Row.posterHeight * k;
    final posterLeft = glyph.width - KTop10Row.overlap * k;
    final width = posterLeft + posterW;
    return Padding(
      padding: EdgeInsets.only(right: last ? 0 : KTop10Row.gap * k),
      child: SizedBox(
        width: width,
        height: posterH,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The number's baseline sits on the poster's bottom edge.
            Positioned(
              left: 0,
              top: posterH - glyph.baseline,
              width: glyph.width,
              height: glyph.height,
              child: ExcludeSemantics(
                child: CustomPaint(painter: KTop10RankPainter(glyph), isComplex: true, willChange: false),
              ),
            ),
            Positioned(
              left: posterLeft,
              top: 0,
              width: posterW,
              height: posterH,
              child: Semantics(
                label: '$rank',
                child: MediaCard(
                  item: item,
                  width: posterW,
                  height: posterH,
                  fullBleedImage: true,
                  viewModeOverride: ViewMode.grid,
                  onRefresh: onRefresh,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Builds [builder] once the enclosing [SliverProximityRow] (if any) reports
/// the row near the viewport, and keeps it from then on.
class _KWhenNear extends StatefulWidget {
  const _KWhenNear({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_KWhenNear> createState() => _KWhenNearState();
}

class _KWhenNearState extends State<_KWhenNear> {
  bool _built = false;

  @override
  Widget build(BuildContext context) {
    final proximity = RowProximityScope.maybeOf(context);
    if (proximity == null || proximity.near) _built = true;
    return _built ? widget.builder(context) : const SizedBox.shrink();
  }
}

/// The Home sliver of the row: nothing until [DiscoverProvider]'s Top 10 has
/// enough played titles, then [KTop10Row]. Listens to the Top 10 only, so no
/// other Home state rebuilds it, and it rebuilds nothing but itself.
class KTop10HomeSliver extends StatelessWidget {
  const KTop10HomeSliver({super.key, this.controller, this.onRefresh});

  /// Defaults to the [DiscoverProvider]'s.
  final KTop10Controller? controller;
  final void Function(MediaItem source)? onRefresh;

  @override
  Widget build(BuildContext context) {
    final source = controller ?? context.read<DiscoverProvider>().top10;
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        if (!source.visible) return const SliverToBoxAdapter(child: SizedBox.shrink());
        return SliverPadding(
          padding: const EdgeInsets.only(top: KSpace.sectionGap - 10),
          sliver: SliverProximityRow(
            child: RepaintBoundary(
              child: KTop10Row(items: source.items, recent: source.recent, onRefresh: onRefresh),
            ),
          ),
        );
      },
    );
  }
}
