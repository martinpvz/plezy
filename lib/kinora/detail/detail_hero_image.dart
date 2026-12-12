import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../services/device_performance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/cycling_media_backdrop.dart';
import '../phone_layout.dart';
import '../tokens.dart';

/// Hero height of the phone detail page: 640 on a normal phone (the mockup),
/// scaled down on short screens but never below what the hero content needs.
///
/// On a landscape [tablet] the hero is a lower band (about 60% of the
/// viewport, never below what its content needs) so the first rows of the page
/// show without scrolling; a portrait tablet keeps the phone's height.
double kinoraDetailHeroHeight(Size viewport, {bool tablet = false}) {
  if (tablet && viewport.width > viewport.height) return math.min(640.0, math.max(viewport.height * 0.6, 500.0));
  return math.min(640.0, math.max(viewport.height * 0.76, 500.0));
}

/// The one artwork a phone detail page shows in its hero, and how to have it
/// decoded before the page is on screen.
///
/// The page should show its final image from its first frame, and must never
/// show black or swap one picture for another. So the artwork is chosen from
/// what the card already knows about the item ([candidatesFor]), a card asks
/// for it the moment a finger lands on it ([warm]), and the page builds the
/// very same provider ([providerFor]): a cache hit paints in the page's first
/// frame. Where the image is not there in time (a first visit on a slow
/// network) the hero shows the card's own artwork, blurred
/// ([KDetailHeroPlaceholder]), and the backdrop fades in over it, once.
///
/// [warm], [prefetch] and the page must all be given the same item: the one
/// whose page opens (for an episode card that is its show, see
/// `mediaDetailHeroItemFor`), or they would build different URLs and the page
/// would open cold.
class KDetailHeroImage {
  KDetailHeroImage._();

  /// The hero's box for a [viewport].
  ///
  /// [tablet] is `kinoraTablet(context)`: the page and everything that warms
  /// its artwork must pass the same value to build the same provider.
  static Size boxFor(Size viewport, {bool tablet = false}) =>
      Size(viewport.width, kinoraDetailHeroHeight(viewport, tablet: tablet));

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
    final box = boxFor(MediaQuery.sizeOf(context), tablet: kinoraTablet(context));
    final path = candidatesFor(item, box).firstOrNull;
    if (path == null) return;
    final provider = providerFor(context, client: client, path: path, box: box);
    if (provider == null) return;
    while (_warming.length >= _maxWarm) {
      _warming.remove(_warming.keys.first)!.dispose();
    }
    final network = _networkOf(provider);
    final key = network == null ? null : (network.cacheKey ?? network.url);
    final warm = _Warm(
      provider,
      createLocalImageConfiguration(context),
      // Not a network image (a local file): always a moment away.
      local: key == null || _onDisk.contains(key),
      onDecoded: key == null ? null : () => _markOnDisk(key),
    );
    _warming[id] = warm;
    if (network != null && key != null && !warm.local) {
      // Not known to be on the device this session (it may be from an earlier
      // one): ask the disk cache. The answer, a few milliseconds away, is
      // there well before the touch becomes a tap.
      unawaited(
        _isOnDisk(network).then((hit) {
          if (!hit) return;
          _markOnDisk(key);
          warm.local = true;
        }),
      );
    }
  }

  /// Overrides the disk-cache lookup in tests.
  @visibleForTesting
  static Future<bool> Function(CachedNetworkImageProvider provider)? debugIsOnDisk;

  static Future<bool> _isOnDisk(CachedNetworkImageProvider provider) async {
    try {
      final override = debugIsOnDisk;
      if (override != null) return await override(provider);
      final manager = provider.cacheManager ?? DefaultCacheManager();
      return await manager.getFileFromCache(provider.cacheKey ?? provider.url) != null;
    } catch (_) {
      return false;
    }
  }

  static CachedNetworkImageProvider? _networkOf(ImageProvider? provider) {
    final inner = provider is ResizeImage ? provider.imageProvider : provider;
    return inner is CachedNetworkImageProvider ? inner : null;
  }

  // Artwork files known to be on the device (prefetched, or decoded once this
  // session): a touch on their card only has a file to decode.
  static final Set<String> _onDisk = <String>{};

  static void _markOnDisk(String key) {
    _onDisk.add(key);
    if (_onDisk.length > 600) _onDisk.remove(_onDisk.first);
  }

  /// The touch on [id]'s card became a scroll, or was cancelled.
  static void cancel(Object id) => _warming.remove(id)?.dispose();

  /// Whether the artwork warmed for [id] is decoded (or has failed: either
  /// way there is nothing left to wait for).
  static bool isReady(Object id) => _warming[id]?.done ?? false;

  /// Whether the artwork warmed for [id] decoded successfully into the image
  /// cache (false on error or while still loading).
  static bool isDecoded(Object id) => _warming[id]?.decoded ?? false;

  /// How long a tap may hold its page back for artwork that is being decoded
  /// from a file already on the device.
  static const Duration tapHold = Duration(milliseconds: 120);

  /// Completes when the artwork warmed for one of [ids] is decoded, or after
  /// [limit], whichever comes first; at once when nothing is being warmed, and
  /// at once when the artwork still has to come from the server.
  ///
  /// A tap waits on this before pushing the page. The wait is only worth its
  /// lag when it is short and sure to pay: the file is on the device (it was
  /// prefetched, or shown before) and only its decode, a few frames, is
  /// missing. The page then opens with its final picture. Artwork that has to
  /// be downloaded is not waited for at all: the page opens at once over the
  /// blurred stand-in ([KDetailHeroPlaceholder]) and the backdrop fades in.
  static Future<void> whenReady(Iterable<Object> ids, {Duration limit = tapHold}) {
    _Warm? warm;
    for (final id in ids) {
      warm = _warming[id];
      if (warm != null) break;
    }
    if (warm == null || warm.done || !warm.local) return Future<void>.value();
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
    final box = boxFor(MediaQuery.sizeOf(context), tablet: kinoraTablet(context));
    final path = candidatesFor(item, box).firstOrNull;
    if (path == null) return null;
    final provider = providerFor(context, client: client, path: path, box: box);
    final network = _networkOf(provider);
    if (network == null) return null;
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
    // One at a time on mid-range hardware: slower storage and radios.
    final maxRunning = DevicePerformance.isMidTier ? 1 : _maxRunning;
    while (_running < maxRunning && _queue.isNotEmpty) {
      final token = _queue.keys.last;
      final job = _queue.remove(token)!;
      if (!_fetched.add(job.key)) continue;
      if (_fetched.length > 600) _fetched.remove(_fetched.first);
      _running++;
      _download(job.provider)
          .then((_) => _markOnDisk(job.key))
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
    _onDisk.clear();
    _running = 0;
    debugDownload = null;
    debugIsOnDisk = null;
  }
}

class _Prefetch {
  const _Prefetch(this.key, this.provider);
  final String key;
  final CachedNetworkImageProvider provider;
}

class _Warm {
  _Warm(ImageProvider provider, ImageConfiguration configuration, {required this.local, VoidCallback? onDecoded})
    : _stream = provider.resolve(configuration) {
    // Errors are the page's to handle (it falls back to the next candidate).
    _listener = ImageStreamListener((info, _) {
      info.dispose();
      decoded = true;
      onDecoded?.call();
      _finish();
    }, onError: (_, _) => _finish());
    _stream.addListener(_listener);
  }

  /// Whether the file is on the device: only its decode is missing.
  bool local;
  bool decoded = false;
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
/// it has rested on screen for a moment ([KDetailHeroImage.prefetch]);
/// forgets it when the card goes away.
///
/// Nothing is asked for while a list the card is in is moving (the row, or
/// the page around it), nor for a card that is mounted but not on screen (the
/// rows below the fold are all built). The download would compete with the
/// posters being loaded for the cards scrolling in, for the network and for
/// the disk cache.
class KDetailHeroPrefetch extends StatefulWidget {
  const KDetailHeroPrefetch({super.key, required this.item, required this.client, required this.child});

  /// The item whose page the card opens (see `mediaDetailHeroItemFor`).
  final MediaItem item;

  /// Read when the download is queued, not on every build.
  final MediaServerClient? Function(BuildContext context) client;
  final Widget child;

  /// How long a card has to rest on screen before its artwork is fetched.
  static const Duration dwell = Duration(milliseconds: 700);

  @override
  State<KDetailHeroPrefetch> createState() => _KDetailHeroPrefetchState();
}

class _KDetailHeroPrefetchState extends State<KDetailHeroPrefetch> {
  Timer? _timer;
  Object? _token;
  bool _asked = false;
  List<ValueNotifier<bool>> _scrolling = const [];

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchScrollables();
  }

  @override
  void didUpdateWidget(KDetailHeroPrefetch old) {
    super.didUpdateWidget(old);
    if (old.item.globalKey != widget.item.globalKey) {
      _forget();
      _asked = false;
      _arm();
    }
  }

  /// Listens to the lists this card moves with: its row and the page.
  void _watchScrollables() {
    final found = <ValueNotifier<bool>>[];
    // Depends on the nearest one, so a replaced scroll position comes back here.
    var scrollable = Scrollable.maybeOf(context);
    for (var depth = 0; scrollable != null && depth < 3; depth++) {
      found.add(scrollable.position.isScrollingNotifier);
      scrollable = scrollable.context.findAncestorStateOfType<ScrollableState>();
    }
    if (found.length == _scrolling.length) {
      var same = true;
      for (var i = 0; i < found.length; i++) {
        same = same && identical(found[i], _scrolling[i]);
      }
      if (same) return;
    }
    _unwatch();
    _scrolling = found;
    for (final notifier in found) {
      notifier.addListener(_onScrollChanged);
    }
  }

  void _unwatch() {
    for (final notifier in _scrolling) {
      notifier.removeListener(_onScrollChanged);
    }
    _scrolling = const [];
  }

  bool get _moving => _scrolling.any((notifier) => notifier.value);

  void _onScrollChanged() {
    if (_asked) return;
    if (_moving) {
      _timer?.cancel();
      _timer = null;
    } else {
      // Came to rest: the cards now on screen are the ones worth fetching.
      _arm();
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(KDetailHeroPrefetch.dwell, _run);
  }

  bool get _onScreen {
    // A hidden tab. Read without subscribing: a dependency would rebuild
    // every card on Home each time a page above it goes on or offstage.
    if (!TickerMode.getValuesNotifier(context).value.enabled) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final view = View.maybeOf(context);
    if (view == null) return true;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & (view.physicalSize / view.devicePixelRatio));
  }

  void _run() {
    _timer = null;
    // Still moving, or built but out of sight: the next time its lists come
    // to rest asks again.
    if (!mounted || _asked || _moving || !_onScreen) return;
    _asked = true;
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
    _unwatch();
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
///
/// [source] is listened to: the card's artwork is normally decoded when the
/// page is built, but when it is not (the image cache dropped it, or the card
/// was still loading it) the stand-in appears as soon as it is, with a short
/// fade, instead of the hero staying on the page's surface colour until the
/// backdrop arrives.
class KDetailHeroPlaceholder extends StatefulWidget {
  const KDetailHeroPlaceholder({super.key, required this.source, this.alignment = Alignment.center});

  /// The card's decoded artwork (owned by the caller), null while there is
  /// none; see `KDetailRoute.heroArt`.
  final ValueListenable<ui.Image?>? source;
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

class _KDetailHeroPlaceholderState extends State<KDetailHeroPlaceholder> with SingleTickerProviderStateMixin {
  ui.Image? _thumb;

  // 1 from the start when the artwork was there for the first frame; a short
  // fade when it arrives later.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    widget.source?.addListener(_onSource);
    _make();
  }

  @override
  void didUpdateWidget(KDetailHeroPlaceholder old) {
    super.didUpdateWidget(old);
    if (!identical(old.source, widget.source)) {
      old.source?.removeListener(_onSource);
      widget.source?.addListener(_onSource);
      _onSource();
    }
  }

  void _onSource() {
    // One stand-in per page: a source that arrives later is not swapped in
    // under the user, only a missing one is filled.
    if (_thumb != null || !mounted || widget.source?.value == null) return;
    _make();
    if (_thumb == null) return;
    _fade.forward(from: 0);
    setState(() {});
  }

  void _make() {
    final source = widget.source?.value;
    if (source == null) return;
    try {
      _thumb = KDetailHeroPlaceholder.blurredThumb(source);
    } catch (_) {
      _thumb = null;
    }
  }

  @override
  void dispose() {
    widget.source?.removeListener(_onSource);
    _fade.dispose();
    _thumb?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thumb = _thumb;
    if (thumb == null) return const ColoredBox(color: KColors.surface);
    return ColoredBox(
      color: KColors.surface,
      child: RawImage(
        image: thumb,
        fit: BoxFit.cover,
        alignment: widget.alignment,
        filterQuality: FilterQuality.medium,
        // Darkened: it is a stand-in, and the title sits on it.
        color: const Color(0x66000000),
        colorBlendMode: BlendMode.srcATop,
        opacity: _fade,
      ),
    );
  }
}
