import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../splash/kinora_logo.dart';
import 'tmdb_posters.dart';

/// Builds the image for a poster [url] decoded [cacheWidth] physical pixels
/// wide. Tests inject one; the app uses the disk-cached network provider.
typedef KPosterImageBuilder = ImageProvider Function(String url, int cacheWidth);

/// The welcome screen's tilted wall of trending posters
/// (docs/design/Bienvenida.dc.html): columns drifting alternately up and down
/// at slightly different speeds.
///
/// Cheap by construction: one [AnimationController] only translates a few
/// columns, each behind its own [RepaintBoundary], so a frame repaints no
/// tile. The ticker runs only while the wall is visible (current route,
/// tickers enabled, app resumed) and never under [KMotion.reduced]. Posters
/// come from the bundled TMDB list and the keyless image CDN; anything not
/// loaded (yet, or ever: offline) stays a gradient frame.
class KPosterWall extends StatefulWidget {
  const KPosterWall({super.key, this.posters, this.imageBuilder, this.random});

  /// Poster list; defaults to [TmdbPosters.load].
  final Future<List<TmdbPoster>>? posters;

  final KPosterImageBuilder? imageBuilder;

  /// Shuffle source (a fresh order per launch by default).
  final math.Random? random;

  @override
  State<KPosterWall> createState() => _KPosterWallState();
}

class _KPosterWallState extends State<KPosterWall> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const double _gap = 10;
  static const double _overflow = 80;
  static const double _tilt = -8 * math.pi / 180;

  /// Columns are about this wide (4 at least, more on wide screens).
  static const double _targetColumnWidth = 180;

  /// The controller's period; each column loops a whole number of times per
  /// period (≈38–55 s per loop, like the mockup) so the wrap is seamless.
  static const Duration _period = Duration(minutes: 10);
  static const List<int> _loopsPerPeriod = [16, 14, 12, 11];

  /// Longest wait for the first screenful before drifting anyway.
  static const Duration _primeTimeout = Duration(seconds: 2);

  late final AnimationController _drift = AnimationController(vsync: this, duration: _period);
  late final math.Random _random = widget.random ?? math.Random();

  List<TmdbPoster>? _posters;
  List<List<TmdbPoster>>? _columns;
  Object? _primedFor;
  bool _primed = false;
  Timer? _primeTimer;

  bool _reduced = false;
  bool _visible = true;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    unawaited(_load());
  }

  Future<void> _load() async {
    List<TmdbPoster> posters;
    try {
      posters = await (widget.posters ?? TmdbPosters.load());
    } catch (_) {
      posters = const [];
    }
    if (!mounted) return;
    setState(() {
      _posters = posters;
      _columns = null;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = KMotion.reduced(context);
    _visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  void _syncTicker() {
    final run = _primed && !_reduced && _visible && _resumed;
    if (run && !_drift.isAnimating) {
      unawaited(_drift.repeat());
    } else if (!run && _drift.isAnimating) {
      _drift.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _primeTimer?.cancel();
    _drift.dispose();
    super.dispose();
  }

  ImageProvider _image(TmdbPoster poster, double tileWidth, double dpr) {
    final url = TmdbPosters.imageUrl(poster.posterPath, logicalWidth: tileWidth, devicePixelRatio: dpr);
    final cacheWidth = (tileWidth * dpr).round();
    return widget.imageBuilder?.call(url, cacheWidth) ??
        ResizeImage(CachedNetworkImageProvider(url), width: cacheWidth);
  }

  /// Decodes the tiles visible at drift start, then lets the wall move.
  void _prime(_Geometry g, double dpr) {
    final key = (g, dpr);
    if (_primedFor == key) return;
    _primedFor = key;
    final columns = _columns!;
    if (_primed || columns.every((c) => c.isEmpty)) {
      _markPrimed();
      return;
    }
    final perColumn = (g.wallHeight / (g.tileHeight + _gap)).ceil();
    final pending = <Future<void>>[
      for (final column in columns)
        for (final poster in column.take(perColumn))
          precacheImage(_image(poster, g.tileWidth, dpr), context, onError: (_, _) {}),
    ];
    _primeTimer = Timer(_primeTimeout, _markPrimed);
    unawaited(Future.wait(pending).whenComplete(_markPrimed));
  }

  void _markPrimed() {
    _primeTimer?.cancel();
    if (!mounted || _primed) return;
    _primed = true;
    _syncTicker();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final g = _Geometry.of(constraints.biggest);
            final posters = _posters;
            if (posters != null && _columns?.length != g.columns) {
              _columns = TmdbPosters.dealColumns(posters, g.columns, _random);
            }
            final columns = _columns;
            if (columns != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && identical(columns, _columns)) _prime(g, dpr);
              });
            }
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -_overflow,
                  top: -_overflow,
                  width: g.wallWidth,
                  height: g.wallHeight,
                  child: Transform.rotate(
                    angle: _tilt,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var c = 0; c < g.columns; c++) ...[
                          if (c > 0) const SizedBox(width: _gap),
                          SizedBox(width: g.tileWidth, child: _column(c, columns?[c] ?? const [], g, dpr)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _column(int index, List<TmdbPoster> posters, _Geometry g, double dpr) {
    final step = g.tileHeight + _gap;
    // Enough tiles that one loop covers the wall, then the loop twice for a
    // seamless wrap. Empty lists become plain gradient frames.
    final minTiles = (g.wallHeight / step).ceil() + 1;
    final loop = <TmdbPoster?>[
      for (var i = 0; i < (posters.isEmpty ? minTiles : posters.length * (minTiles / posters.length).ceil()); i++)
        posters.isEmpty ? null : posters[i % posters.length],
    ];
    final loopHeight = loop.length * step;
    final tiles = RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var copy = 0; copy < 2; copy++)
            for (var i = 0; i < loop.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: _gap),
                child: _PosterTile(
                  width: g.tileWidth,
                  height: g.tileHeight,
                  shade: ((index * 7 + i * 13) % 5) / 5,
                  image: loop[i] == null ? null : _image(loop[i]!, g.tileWidth, dpr),
                ),
              ),
        ],
      ),
    );
    final loops = _loopsPerPeriod[index % _loopsPerPeriod.length];
    final up = index.isEven;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: 0,
        maxHeight: double.infinity,
        child: AnimatedBuilder(
          animation: _drift,
          builder: (context, child) {
            final f = (_drift.value * loops) % 1.0;
            return Transform.translate(offset: Offset(0, -(up ? f : 1 - f) * loopHeight), child: child);
          },
          child: tiles,
        ),
      ),
    );
  }
}

@immutable
class _Geometry {
  const _Geometry(this.columns, this.tileWidth, this.tileHeight, this.wallWidth, this.wallHeight);

  factory _Geometry.of(Size size) {
    final wallWidth = size.width + _KPosterWallState._overflow * 2;
    final wallHeight = size.height + _KPosterWallState._overflow * 2;
    const gap = _KPosterWallState._gap;
    final columns = math.max(4, ((wallWidth + gap) / (_KPosterWallState._targetColumnWidth + gap)).floor());
    final tileWidth = math.max(1.0, (wallWidth - gap * (columns - 1)) / columns);
    return _Geometry(columns, tileWidth, tileWidth * 1.5, wallWidth, wallHeight);
  }

  final int columns;
  final double tileWidth;
  final double tileHeight;
  final double wallWidth;
  final double wallHeight;

  @override
  bool operator ==(Object other) =>
      other is _Geometry &&
      other.columns == columns &&
      other.tileWidth == tileWidth &&
      other.wallWidth == wallWidth &&
      other.wallHeight == wallHeight;

  @override
  int get hashCode => Object.hash(columns, tileWidth, wallWidth, wallHeight);
}

/// A gradient glass frame with a faint K; the poster (when it loads) fades in
/// over it. Errors leave the frame as is.
class _PosterTile extends StatelessWidget {
  const _PosterTile({required this.width, required this.height, required this.shade, this.image});

  final double width;
  final double height;
  final double shade;
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final frame = CustomPaint(size: Size(width, height), painter: _FramePainter(shade));
    if (image == null) return frame;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          frame,
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Image(
              image: image!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 250),
                  curve: KMotion.easeOut,
                  child: child,
                );
              },
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter(this.shade);

  final double shade;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(12));
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(const Color(0xFF1A1A1E), const Color(0xFF26262C), shade)!, const Color(0xFF0A0A0B)],
        ).createShader(rect),
    );
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x40FFFFFF), Color(0x0AFFFFFF), Color(0x00FFFFFF), Color(0x1AFFFFFF)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(rect),
    );
    final lh = size.height * 0.18;
    final lw = lh * KinoraLogoPath.aspectRatio;
    canvas.drawPath(
      KinoraLogoPath.fitted(Rect.fromCenter(center: rect.center, width: lw, height: lh)),
      Paint()..color = const Color(0x0FFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.shade != shade;
}
