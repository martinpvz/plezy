import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';
import '../../widgets/cycling_media_backdrop.dart';
import '../tokens.dart';

/// Hero height of the phone detail page: 640 on a normal phone (the mockup),
/// scaled down on short screens but never below what the hero content needs.
double kinoraDetailHeroHeight(Size viewport) => math.min(640.0, math.max(viewport.height * 0.76, 500.0));

/// The one artwork a phone detail page shows in its hero, and how to have it
/// decoded before the page is on screen.
///
/// The page must show its final image from its first frame: no card artwork
/// standing in, no cross-fade from one picture to another. So the artwork is
/// chosen from what the card already knows about the item ([candidatesFor]), a
/// card asks for it the moment a finger lands on it ([warm]), and the page
/// builds the very same provider ([providerFor]): a cache hit paints in the
/// page's first frame.
class KDetailHeroImage {
  KDetailHeroImage._();

  /// The hero's box for a [viewport].
  static Size boxFor(Size viewport) => Size(viewport.width, kinoraDetailHeroHeight(viewport));

  /// Artwork paths the hero may show, best first: the backdrops, then the
  /// poster (the show's for an episode) for items without any.
  static List<String> candidatesFor(MediaItem item, Size box) {
    final aspect = box.height <= 0 ? 1.0 : box.width / box.height;
    final backdrops = item.heroArtCandidates(containerAspectRatio: aspect);
    if (backdrops.isNotEmpty) return backdrops;
    final poster = item.isEpisode ? (item.grandparentThumbPath ?? item.thumbPath) : item.thumbPath;
    return poster == null || poster.isEmpty ? const [] : [poster];
  }

  /// The provider the hero's backdrop uses for [path] (same URL bucket, same
  /// decode size), or null when no URL can be built.
  static ImageProvider? providerFor(
    BuildContext context, {
    required MediaServerClient? client,
    required String path,
    required Size box,
  }) => CyclingMediaBackdrop.networkProvider(context, client: client, path: path, width: box.width, height: box.height);

  // Images asked for by a touch, kept listened to until the page that wants
  // them has them ([release]) or the touch turns out not to be a tap
  // ([cancel]): an image nobody listens to may be dropped while it loads.
  static final Map<Object, _Warm> _warming = <Object, _Warm>{};
  static const int _maxWarm = 2;

  /// Starts fetching and decoding [item]'s hero artwork. Call on pointer down
  /// on a card: by the time the tap is recognised and the page pushed, the
  /// image is usually decoded (when it is in the disk cache; a first visit
  /// still waits for the server).
  static void warm(BuildContext context, MediaItem item, MediaServerClient? client) {
    final id = item.globalKey;
    if (_warming.containsKey(id)) return;
    final box = boxFor(MediaQuery.sizeOf(context));
    final path = candidatesFor(item, box).firstOrNull;
    if (path == null) return;
    final provider = providerFor(context, client: client, path: path, box: box);
    if (provider == null) return;
    while (_warming.length >= _maxWarm) {
      _warming.remove(_warming.keys.first)!.dispose();
    }
    _warming[id] = _Warm(provider, createLocalImageConfiguration(context));
  }

  /// The touch on [id]'s card became a scroll, or was cancelled.
  static void cancel(Object id) => _warming.remove(id)?.dispose();

  /// Whether the artwork warmed for [id] is decoded (or has failed: either
  /// way there is nothing left to wait for).
  static bool isReady(Object id) => _warming[id]?.done ?? false;

  /// How long a tap may hold its page back for artwork that is still loading.
  static const Duration tapHold = Duration(milliseconds: 240);

  /// Completes when the artwork warmed for one of [ids] is decoded, or after
  /// [limit], whichever comes first; at once when nothing is being warmed.
  ///
  /// A tap waits on this before pushing the page, so the page still opens
  /// with its final picture when the image was a moment away (in the disk
  /// cache but not decoded yet, or a fast server). Past the limit the page
  /// opens anyway, over a blurred stand-in ([KDetailHeroPlaceholder]).
  static Future<void> whenReady(Iterable<Object> ids, {Duration limit = tapHold}) {
    _Warm? warm;
    for (final id in ids) {
      warm = _warming[id];
      if (warm != null) break;
    }
    if (warm == null || warm.done) return Future<void>.value();
    return warm.ready.timeout(limit, onTimeout: () {});
  }

  // ---- Disk prefetch -------------------------------------------------------
  //
  // On a first visit the hero artwork is not on the device: pointer-down has
  // to wait for the server (a transcode and a download), and loses the race
  // with the page. So cards that have settled on screen ask for their hero
  // artwork to be *downloaded* ahead of time. Nothing is decoded and nothing
  // goes into the image cache: a touch then only has a file to decode.

  static final LinkedHashMap<Object, _Prefetch> _queue = LinkedHashMap<Object, _Prefetch>();
  static final Set<String> _fetched = <String>{};
  static int _running = 0;
  static const int _maxRunning = 2;
  static const int _maxQueued = 16;

  /// Overrides the download in tests.
  @visibleForTesting
  static Future<void> Function(CachedNetworkImageProvider provider)? debugDownload;

  /// Queues [item]'s hero artwork for download to the disk cache. Returns a
  /// token for [cancelPrefetch], or null when there is nothing to fetch.
  static Object? prefetch(BuildContext context, MediaItem item, MediaServerClient? client) {
    final box = boxFor(MediaQuery.sizeOf(context));
    final path = candidatesFor(item, box).firstOrNull;
    if (path == null) return null;
    final provider = providerFor(context, client: client, path: path, box: box);
    final network = provider is ResizeImage ? provider.imageProvider : provider;
    if (network is! CachedNetworkImageProvider) return null;
    final key = network.cacheKey ?? network.url;
    if (_fetched.contains(key)) return null;
    final token = Object();
    // Newest first: the cards the user is looking at now matter most.
    while (_queue.length >= _maxQueued) {
      _queue.remove(_queue.keys.first);
    }
    _queue[token] = _Prefetch(key, network);
    _pump();
    return token;
  }

  /// The card that asked is gone (scrolled away): drop it if still queued.
  static void cancelPrefetch(Object? token) {
    if (token != null) _queue.remove(token);
  }

  static void _pump() {
    while (_running < _maxRunning && _queue.isNotEmpty) {
      final token = _queue.keys.last;
      final job = _queue.remove(token)!;
      if (!_fetched.add(job.key)) continue;
      if (_fetched.length > 600) _fetched.remove(_fetched.first);
      _running++;
      _download(job.provider)
          .catchError((Object error) {
            _fetched.remove(job.key);
            appLogger.d('Hero prefetch failed', error: error);
          })
          .whenComplete(() {
            _running--;
            _pump();
          });
    }
  }

  static Future<void> _download(CachedNetworkImageProvider provider) async {
    final override = debugDownload;
    if (override != null) return override(provider);
    final manager = provider.cacheManager ?? DefaultCacheManager();
    final key = provider.cacheKey ?? provider.url;
    final cached = await manager.getFileFromCache(key);
    if (cached != null) return;
    await manager.getFileStream(provider.url, key: key, headers: provider.headers).drain<void>();
  }

  @visibleForTesting
  static int get debugQueued => _queue.length;

  /// The page for [id] is showing (or has given up on) its hero artwork.
  static void release(Object id) => _warming.remove(id)?.dispose();

  @visibleForTesting
  static int get debugWarmCount => _warming.length;

  @visibleForTesting
  static void debugReset() {
    for (final warm in _warming.values) {
      warm.dispose();
    }
    _warming.clear();
    _queue.clear();
    _fetched.clear();
    _running = 0;
    debugDownload = null;
  }
}

class _Prefetch {
  const _Prefetch(this.key, this.provider);
  final String key;
  final CachedNetworkImageProvider provider;
}

class _Warm {
  _Warm(ImageProvider provider, ImageConfiguration configuration) : _stream = provider.resolve(configuration) {
    // Errors are the page's to handle (it falls back to the next candidate).
    _listener = ImageStreamListener((info, _) {
      info.dispose();
      _finish();
    }, onError: (_, _) => _finish());
    _stream.addListener(_listener);
  }

  final ImageStream _stream;
  late final ImageStreamListener _listener;
  final Completer<void> _ready = Completer<void>();

  bool get done => _ready.isCompleted;
  Future<void> get ready => _ready.future;

  void _finish() {
    if (!_ready.isCompleted) _ready.complete();
  }

  void dispose() {
    _stream.removeListener(_listener);
    _finish();
  }
}

/// Asks for [item]'s detail hero artwork to be downloaded once the card under
/// it has stayed on screen for a moment and nothing is scrolling fast
/// ([KDetailHeroImage.prefetch]); forgets it when the card goes away.
class KDetailHeroPrefetch extends StatefulWidget {
  const KDetailHeroPrefetch({super.key, required this.item, required this.client, required this.child});

  final MediaItem item;

  /// Read when the download is queued, not on every build.
  final MediaServerClient? Function(BuildContext context) client;
  final Widget child;

  /// How long a card has to stay mounted before its artwork is fetched.
  static const Duration dwell = Duration(milliseconds: 700);

  @override
  State<KDetailHeroPrefetch> createState() => _KDetailHeroPrefetchState();
}

class _KDetailHeroPrefetchState extends State<KDetailHeroPrefetch> {
  Timer? _timer;
  Object? _token;
  int _retries = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer(KDetailHeroPrefetch.dwell, _run);
  }

  @override
  void didUpdateWidget(KDetailHeroPrefetch old) {
    super.didUpdateWidget(old);
    if (old.item.globalKey != widget.item.globalKey) {
      _forget();
      _retries = 0;
      _timer = Timer(KDetailHeroPrefetch.dwell, _run);
    }
  }

  void _run() {
    _timer = null;
    if (!mounted) return;
    if (Scrollable.recommendDeferredLoadingForContext(context)) {
      // Still flying past: look again shortly, a few times.
      if (_retries++ < 4) _timer = Timer(const Duration(milliseconds: 400), _run);
      return;
    }
    _token = KDetailHeroImage.prefetch(context, widget.item, widget.client(context));
  }

  void _forget() {
    _timer?.cancel();
    _timer = null;
    KDetailHeroImage.cancelPrefetch(_token);
    _token = null;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// What the phone detail hero shows while its artwork is still on its way
/// (a slow server on a first visit): the card's own artwork, scaled to cover,
/// blurred and darkened. The real backdrop then fades in over it, once.
///
/// The blur is not a live filter: the card's decoded image is drawn once into
/// a few dozen pixels, and that texture is stretched over the hero. It costs
/// one textured quad per frame however long it stays.
class KDetailHeroPlaceholder extends StatefulWidget {
  const KDetailHeroPlaceholder({super.key, required this.source, this.alignment = Alignment.center});

  /// The card's decoded artwork (owned by the caller), or null for none.
  final ui.Image? source;
  final Alignment alignment;

  /// Draws [source] into a tiny, softly blurred image.
  static ui.Image blurredThumb(ui.Image source, {int width = 40}) {
    final height = math.max(1, (source.height * width / math.max(1, source.width)).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.6, sigmaY: 1.6, tileMode: TileMode.clamp),
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  @override
  State<KDetailHeroPlaceholder> createState() => _KDetailHeroPlaceholderState();
}

class _KDetailHeroPlaceholderState extends State<KDetailHeroPlaceholder> {
  ui.Image? _thumb;

  @override
  void initState() {
    super.initState();
    _make();
  }

  @override
  void didUpdateWidget(KDetailHeroPlaceholder old) {
    super.didUpdateWidget(old);
    // One stand-in per page: a source that arrives later is not swapped in
    // under the user, only a missing one is filled.
    if (_thumb == null && widget.source != null) _make();
  }

  void _make() {
    final source = widget.source;
    if (source == null) return;
    try {
      _thumb = KDetailHeroPlaceholder.blurredThumb(source);
    } catch (_) {
      _thumb = null;
    }
  }

  @override
  void dispose() {
    _thumb?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thumb = _thumb;
    if (thumb == null) return const ColoredBox(color: KColors.surface);
    return RawImage(
      image: thumb,
      fit: BoxFit.cover,
      alignment: widget.alignment,
      filterQuality: FilterQuality.medium,
      // Darkened: it is a stand-in, and the title sits on it.
      color: const Color(0x66000000),
      colorBlendMode: BlendMode.srcATop,
    );
  }
}
