import 'dart:async';
import '../desktop/geometry.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../models/featured_collection_choice.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../services/settings_service.dart';
import '../../services/trailer_preview.dart';
import '../../utils/content_utils.dart';
import '../../utils/global_key_utils.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart' show mediaDetailHeroItemFor;
import '../../utils/provider_extensions.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/media_rating_badge.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/placeholder_container.dart';
import '../detail/detail_badges.dart';
import '../detail/detail_hero_image.dart';
import '../detail/detail_trailer.dart';
import '../detail/detail_trailer_player.dart';
import '../hero_source.dart';
import '../idle_gate.dart';
import '../motion.dart';
import '../pressable.dart';
import '../phone_layout.dart';
import '../tokens.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_tokens.dart';
import 'featured_trailer_controller.dart';
import 'image_slot.dart';
import 'trailer_source_cache.dart';

/// Loads the (at most [KFeaturedTrailerRow.maxItems]) items of [choice]'s
/// collection. Throws when the server cannot be reached.
typedef KFeaturedItemsLoader = Future<List<MediaItem>> Function(FeaturedCollectionChoice choice);

/// Items already fetched, kept for the session: the row shows them at once
/// when Home is built again (a profile or tab change) and only a Home refresh
/// fetches them anew.
abstract final class KFeaturedRowCache {
  static final Map<String, List<MediaItem>> _items = <String, List<MediaItem>>{};

  static List<MediaItem>? read(FeaturedCollectionChoice choice) => _items[choice.key];

  static void write(FeaturedCollectionChoice choice, List<MediaItem> items) => _items[choice.key] = items;

  /// Items completed with what a listing does not carry (the clear logo, the
  /// scores), by item key: asked for once per session.
  static final Map<String, MediaItem> enriched = <String, MediaItem>{};

  /// Most entries [enriched] keeps; the oldest go first.
  static const int maxEnriched = 200;

  static void writeEnriched(String key, MediaItem item) {
    enriched.remove(key);
    enriched[key] = item;
    while (enriched.length > maxEnriched) {
      enriched.remove(enriched.keys.first);
    }
  }

  static String? _profileId;

  /// The profile the cache belongs to; another one empties it. Whatever the
  /// cache holds was written under the previous id (none included: it may have
  /// been written before the first profile was known), so any change of id
  /// with something cached empties it. Returns whether it was emptied.
  static bool adoptProfile(String? profileId) {
    if (profileId == _profileId) return false;
    _profileId = profileId;
    if (_items.isEmpty && enriched.isEmpty) return false;
    clear();
    return true;
  }

  static void clear() {
    _items.clear();
    enriched.clear();
  }

  @visibleForTesting
  static void debugReset() {
    clear();
    _profileId = null;
  }
}

/// A card's item and whether its details (the clear logo) have been asked for.
typedef KFeaturedCardData = ({MediaItem item, bool resolved});

/// What a listing item gains from its full record.
MediaItem _withDetails(MediaItem item, MediaItem full) => item.copyWith(
  clearLogoPath: full.clearLogoPath,
  ratings: (full.ratings?.isNotEmpty ?? false) ? full.ratings : item.ratings,
  contentRating: item.contentRating ?? full.contentRating,
  genres: item.genres ?? full.genres,
);

/// The phone Home's "Fila destacada": big cards from the collection the user
/// chose in Settings, the front one playing its trailer muted.
///
/// It is self-contained: it reads the setting, loads and caches the
/// collection's items (never blocking the rest of Home), and builds nothing
/// at all (not even a gap) without a collection, without items or when the
/// load failed.
///
/// Performance rules it follows:
/// * the page scrolls without rebuilding it: its vertical visibility is read
///   from the page's scroll controller at most every [visibilityInterval] and
///   once the scroll has stopped, and only reaches the trailer as a number;
/// * a swipe of the row rebuilds nothing: the snapping list reports where it
///   settled through scroll notifications, and the trailer controller is the
///   only thing that changes, in a handful of steps per trailer;
/// * every card is lazily built, its artwork, its video and its controls are
///   separate layers, and only the video's own texture repaints as it plays.
class KFeaturedTrailerRow extends StatefulWidget {
  const KFeaturedTrailerRow({
    super.key,
    required this.scrollController,
    required this.onOpenItem,
    this.refreshListenable,
    this.refreshToken,
    this.itemsLoader,
    this.playerFactory,
    this.resolveTrailer,
    this.itemEnricher,
    this.minRefreshGap = const Duration(seconds: 10),
    this.startDelay = KFeaturedTrailerController.defaultStartDelay,
    this.tv = false,
  });

  /// TV (D-pad) row: 480 x 640 cards on the 1920 x 1080 canvas of `KTv`, each
  /// a [KTvFocusable] of the enclosing [KTvRowHost]'s row (Left / Right walk
  /// the cards, Up / Down leave the row). There is no swipe: the trailer of
  /// the focused card starts once focus has rested on it for
  /// [KTv.trailerRest], and stops the moment focus moves on or leaves the
  /// row; the controller still parks its single player at every gate.
  final bool tv;

  /// Cards are 300 x 400 with a 12 px gap; the page padding is 20.
  static const double cardWidth = 300;
  static const double cardHeight = 400;
  static const double gap = KSpace.rowGap;
  static const double cardExtent = cardWidth + gap;
  static const double radius = 16;
  static const int maxItems = 20;

  /// The Home page's vertical scroll.
  final ScrollController scrollController;

  /// A card was tapped: open its detail page.
  final void Function(MediaItem item) onOpenItem;

  /// Home's own data: whenever [refreshToken] returns something new (the
  /// Home refresh brought new hubs), the collection is fetched again.
  final Listenable? refreshListenable;
  final Object? Function()? refreshToken;

  /// Test seams.
  final KFeaturedItemsLoader? itemsLoader;
  final KTrailerPlayerFactory? playerFactory;
  final Future<KTrailerSource?> Function(MediaItem item)? resolveTrailer;

  /// The full record of a listing item (with its images), or null.
  final Future<MediaItem?> Function(MediaItem item)? itemEnricher;

  /// Refreshes closer together than this are one refresh: the hubs of the
  /// first load arrive right after the row's own first fetch.
  final Duration minRefreshGap;
  final Duration startDelay;

  /// Tests: build the row's trailers from a fake player.
  @visibleForTesting
  static KTrailerPlayerFactory? debugPlayerFactory;

  /// Tests: how many times the row (and its cards) have been built.
  @visibleForTesting
  static int debugBuilds = 0;

  /// How often the page's scroll is looked at for the row's visibility.
  static const Duration visibilityInterval = Duration(milliseconds: 120);

  @override
  State<KFeaturedTrailerRow> createState() => _KFeaturedTrailerRowState();
}

class _KFeaturedTrailerRowState extends State<KFeaturedTrailerRow>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final KFeaturedTrailerController _trailer = KFeaturedTrailerController(
    vsync: this,
    resolve: _resolve,
    playerFactory: widget.playerFactory ?? KFeaturedTrailerRow.debugPlayerFactory ?? VideoPlayerTrailerPlayer.create,
    startDelay: widget.tv ? Duration.zero : widget.startDelay,
  );
  final ScrollController _list = ScrollController();
  final GlobalKey _listKey = GlobalKey(debugLabel: 'KFeaturedTrailerRow.list');

  ActiveProfileProvider? _profiles;
  HiddenLibrariesProvider? _hiddenLibraries;
  Set<String> _hiddenKeys = const {};
  ValueNotifier<FeaturedCollectionChoice?>? _setting;
  ValueNotifier<TrailerAutoplay>? _autoplay;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _reducedMotion = false;

  FeaturedCollectionChoice? _choice;
  List<MediaItem> _items = const [];

  /// The items as the last listing gave them (before the details of
  /// [KFeaturedRowCache.enriched] were merged into [_items]).
  List<MediaItem> _listing = const [];
  int _loadToken = 0;
  DateTime? _loadedAt;
  Object? _seenRefreshToken;

  Timer? _trailingMeasure;
  bool _settleScheduled = false;

  /// One notifier per card: its logo arrives later without rebuilding the row.
  Map<String, ValueNotifier<KFeaturedCardData>> _cards = {};
  int _enrichToken = 0;

  /// Trailer sources resolved ahead of time, by item key (see [_prefetch]).
  /// Whether a trailer may start (the "Wi-Fi only" setting) is asked at every
  /// use, not once when the URL was fetched.
  final KTrailerSourceCache _sources = KTrailerSourceCache(allowed: TrailerPreview.allowedNow);

  /// Tablet: the phone card scaled by [KTablet.cardScale]. Set by `build`
  /// (the scroll maths read the last built value).
  bool _tablet = false;
  double get _scale => _tablet && !widget.tv ? KTablet.cardScale : 1.0;
  double get _cardW => widget.tv ? KTv.featuredW : KFeaturedTrailerRow.cardWidth * _scale;
  double get _cardH => widget.tv ? KTv.featuredH : KFeaturedTrailerRow.cardHeight * _scale;
  double get _gap => widget.tv ? KTv.cardGap : KFeaturedTrailerRow.gap;
  double get _extent => _cardW + _gap;
  double get _padH => widget.tv ? KTv.padH : KSpace.screenH + _inset;

  /// Kinora desktop: the sidebar's cover of the start edge (0 elsewhere).
  double _inset = 0;

  /// TV: focus has to rest on a card before its trailer is wanted.
  Timer? _tvRest;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final settings = SettingsService.instanceOrNull;
    if (settings != null) {
      _setting = settings.listenable(SettingsService.featuredCollection)..addListener(_onSetting);
      _autoplay = settings.listenable(SettingsService.trailerAutoplay)..addListener(_onAutoplay);
      _choice = _setting!.value;
    }
    _profiles = Provider.of<ActiveProfileProvider?>(context, listen: false);
    KFeaturedRowCache.adoptProfile(_profiles?.activeId);
    _profiles?.addListener(_onProfile);
    _hiddenLibraries = Provider.of<HiddenLibrariesProvider?>(context, listen: false);
    _hiddenKeys = _hiddenLibraries?.hiddenLibraryKeys ?? const {};
    _hiddenLibraries?.addListener(_onHiddenLibraries);
    _seenRefreshToken = widget.refreshToken?.call();
    widget.refreshListenable?.addListener(_onHomeData);
    widget.scrollController.addListener(_onPageScroll);
    _trailer.setForeground(
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed,
    );
    _trailer.addListener(_onTrailer);
    _applyAutoplay();
    _adoptChoice(first: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _reducedMotion = KMotion.lite(context);
    // Rebuilt by the route's scope when a page covers or uncovers Home.
    _trailer.setRouteCurrent(route?.isCurrent ?? true);
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = tickers..addListener(_onTickerMode);
    }
    _trailer.setTabVisible(tickers.value.enabled);
    _applyAutoplay();
  }

  @override
  void didUpdateWidget(KFeaturedTrailerRow old) {
    super.didUpdateWidget(old);
    if (!identical(old.scrollController, widget.scrollController)) {
      old.scrollController.removeListener(_onPageScroll);
      widget.scrollController.addListener(_onPageScroll);
    }
    if (!identical(old.refreshListenable, widget.refreshListenable)) {
      old.refreshListenable?.removeListener(_onHomeData);
      widget.refreshListenable?.addListener(_onHomeData);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _trailer.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _profiles?.removeListener(_onProfile);
    _hiddenLibraries?.removeListener(_onHiddenLibraries);
    _setting?.removeListener(_onSetting);
    _autoplay?.removeListener(_onAutoplay);
    _tickerMode?.removeListener(_onTickerMode);
    widget.refreshListenable?.removeListener(_onHomeData);
    widget.scrollController.removeListener(_onPageScroll);
    _trailingMeasure?.cancel();
    _tvRest?.cancel();
    _loadToken++;
    _enrichToken++;
    _trailer.removeListener(_onTrailer);
    _trailer.dispose();
    for (final card in _cards.values) {
      card.dispose();
    }
    _list.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- settings ---

  void _onSetting() {
    final choice = _setting!.value;
    if (choice == _choice) return;
    _choice = choice;
    _adoptChoice();
  }

  void _onAutoplay() => _applyAutoplay();

  /// The user hid or showed a library: titles of a hidden one leave the row.
  void _onHiddenLibraries() {
    final keys = _hiddenLibraries!.hiddenLibraryKeys;
    if (setEquals(keys, _hiddenKeys)) return;
    _hiddenKeys = keys;
    final choice = _choice;
    if (choice == null) return;
    final visible = _visible(choice, KFeaturedRowCache.read(choice) ?? const []);
    // Showing a library again needs the listing the filter had cut.
    if (visible.length == _listing.length && _sameItems(visible, _listing)) return;
    _setItems(visible, notify: true);
    unawaited(_load(choice));
  }

  /// [items] without the titles of libraries the user has hidden (the same
  /// local setting the other Home rows follow), and none at all when the
  /// collection itself lives in a hidden library. A title whose backend could
  /// not name its library (Jellyfin collections span libraries) stays.
  List<MediaItem> _visible(FeaturedCollectionChoice choice, List<MediaItem> items) {
    final hidden = _hiddenKeys;
    if (hidden.isEmpty) return items;
    final libraryId = choice.libraryId;
    if (libraryId != null && hidden.contains(buildGlobalKey(ServerId(choice.serverId), libraryId))) return const [];
    return [
      for (final item in items)
        if (item.libraryGlobalKey == null || !hidden.contains(item.libraryGlobalKey)) item,
    ];
  }

  /// Another profile became active: what was cached belonged to the last one.
  void _onProfile() {
    if (KFeaturedRowCache.adoptProfile(_profiles?.activeId)) _adoptChoice();
  }

  void _applyAutoplay() {
    final mode = _autoplay?.value ?? TrailerAutoplay.always;
    _trailer.enabled = mode != TrailerAutoplay.never && !_reducedMotion;
  }

  void _onTickerMode() => _trailer.setTabVisible(_tickerMode!.value.enabled);

  // ----------------------------------------------------------------- data ---

  /// Starts from the cached items of the chosen collection (if any) and
  /// fetches them.
  void _adoptChoice({bool first = false}) {
    final choice = _choice;
    _loadToken++;
    _trailer.reset();
    if (choice == null) {
      _setItems(const [], notify: !first);
      return;
    }
    final cached = KFeaturedRowCache.read(choice);
    _setItems(cached == null ? const [] : _visible(choice, cached), notify: !first);
    // A cached list is what Home showed already: only a Home refresh fetches
    // it again. Without one there is nothing to wait for.
    if (cached == null) unawaited(_load(choice));
  }

  void _onHomeData() {
    final token = widget.refreshToken?.call();
    if (identical(token, _seenRefreshToken)) return;
    _seenRefreshToken = token;
    final choice = _choice;
    if (choice == null) return;
    final loadedAt = _loadedAt;
    if (loadedAt != null && DateTime.now().difference(loadedAt) < widget.minRefreshGap) return;
    unawaited(_load(choice));
  }

  Future<void> _load(FeaturedCollectionChoice choice) async {
    final token = ++_loadToken;
    List<MediaItem> items;
    try {
      items = await (widget.itemsLoader ?? _loadFromServer)(choice);
    } catch (_) {
      // A failed first load leaves no row; a failed refresh keeps the cards
      // it already has.
      return;
    }
    if (!mounted || token != _loadToken) return;
    _loadedAt = DateTime.now();
    final listed = items.take(KFeaturedTrailerRow.maxItems).toList(growable: false);
    KFeaturedRowCache.write(choice, listed);
    final capped = _visible(choice, listed);
    if (!_sameItems(capped, _listing)) {
      _setItems(capped, notify: true);
    } else if (!_sameContent(capped, _listing)) {
      // Same titles in the same order, but one of them changed (its title,
      // artwork, scores...): the cards take the new data where they stand,
      // without resetting the row's scroll or its playing trailer.
      _updateItems(capped);
    }
  }

  Future<List<MediaItem>> _loadFromServer(FeaturedCollectionChoice choice) async {
    final client = context.tryGetMediaClientForServer(ServerId(choice.serverId));
    // Its server may connect a moment later: fail, so nothing is cached as
    // "empty" and the next Home refresh asks again.
    if (client == null) throw StateError('No client for the featured collection');
    final page = await client.fetchCollectionPage(
      choice.collectionId,
      start: 0,
      size: KFeaturedTrailerRow.maxItems,
      libraryId: choice.libraryId,
      libraryTitle: choice.libraryTitle,
    );
    return [
      for (final item in page.items)
        if (item.isMovie || item.isShow) item.serverId == null ? item.copyWith(serverId: choice.serverId) : item,
    ];
  }

  /// Whether [a] and [b] hold equal items (every field), pairwise.
  static bool _sameContent(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether [a] and [b] are the same titles in the same order.
  static bool _sameItems(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].globalKey != b[i].globalKey) return false;
    }
    return true;
  }

  /// Gives the cards new data for the titles they already show (same keys, same
  /// order): nothing moves, the card notifiers and the row rebuild.
  void _updateItems(List<MediaItem> items) {
    _listing = items;
    _items = [
      for (final item in items)
        if (KFeaturedRowCache.enriched[item.globalKey] case final full?) _withDetails(item, full) else item,
    ];
    for (final item in _items) {
      final card = _cards[item.globalKey];
      if (card == null) continue;
      card.value = (
        item: item,
        resolved: item.clearLogoPath != null || KFeaturedRowCache.enriched.containsKey(item.globalKey),
      );
    }
    if (mounted) setState(() {});
  }

  void _setItems(List<MediaItem> items, {required bool notify}) {
    _enrichToken++;
    _listing = items;
    final old = _cards;
    _cards = {};
    _items = [
      for (final item in items)
        if (KFeaturedRowCache.enriched[item.globalKey] case final full?) _withDetails(item, full) else item,
    ];
    for (final item in _items) {
      final data = (
        item: item,
        resolved: item.clearLogoPath != null || KFeaturedRowCache.enriched.containsKey(item.globalKey),
      );
      final reused = old.remove(item.globalKey);
      _cards[item.globalKey] = (reused?..value = data) ?? ValueNotifier<KFeaturedCardData>(data);
    }
    // A card the list no longer has: disposed after this frame, when nothing
    // listens to it any more.
    final gone = old.values.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final card in gone) {
        card.dispose();
      }
    });
    _trailer.reset();
    _sources.clear();
    if (_list.hasClients) _list.jumpTo(0);
    if (notify && mounted) setState(() {});
    _scheduleSettle();
    unawaited(_enrich());
  }

  /// Completes the cards with their full record (the clear logo), the front
  /// card first, one request at a time, in the background.
  Future<void> _enrich() async {
    final token = _enrichToken;
    final start = _list.hasClients ? _pageOf(_list.position) : 0;
    final order = [for (var i = 0; i < _items.length; i++) (start + i) % _items.length];
    for (final index in order) {
      await _rest();
      if (!mounted || token != _enrichToken) return;
      final item = _items[index];
      final key = item.globalKey;
      if (KFeaturedRowCache.enriched.containsKey(key)) continue;
      MediaItem? full;
      try {
        full = await (widget.itemEnricher ?? _fetchFull)(item);
      } catch (_) {
        full = null;
      }
      if (!mounted || token != _enrichToken) return;
      // Not while the page or the row is moving: the card repaints.
      await _rest();
      if (!mounted || token != _enrichToken) return;
      final merged = full == null ? item : _withDetails(item, full);
      KFeaturedRowCache.writeEnriched(key, merged);
      final card = _cards[key];
      if (card != null) card.value = (item: merged, resolved: true);
    }
  }

  /// Waits for nothing to be scrolling (see [KIdleGate]).
  Future<void> _rest() async {
    final gate = KIdleGate.instance;
    if (gate.busy) await gate.whenIdle();
  }

  Future<MediaItem?> _fetchFull(MediaItem item) async {
    final client = context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));
    return client?.fetchItem(item.id);
  }

  // ------------------------------------------------------ trailer plumbing ---

  Future<KTrailerSource?> _resolve(int index) {
    if (index < 0 || index >= _items.length) return Future<KTrailerSource?>.value(null);
    final source = _sourceOf(index);
    // The next card's trailer is looked up while this one starts.
    _prefetch(index + 1);
    return source;
  }

  /// Looks the trailer of card [index] up before it is wanted, so that when
  /// the row settles on it the player can open at once.
  void _prefetch(int index) {
    if (!_trailer.enabled || index < 0 || index >= _items.length) return;
    unawaited(_sourceOf(index));
  }

  Future<KTrailerSource?> _sourceOf(int index) {
    final item = _items[index];
    return _sources.get(item.globalKey, () => _lookUp(item));
  }

  Future<KTrailerLookup> _lookUp(MediaItem item) async {
    final custom = widget.resolveTrailer;
    if (custom != null) return (source: await custom(item), definitive: true);
    final serverId = serverIdOrNull(item.serverId);
    final client = context.tryGetMediaClientForServer(serverId);
    // No connection to the server (yet) says nothing about the title.
    if (client == null) return (source: null, definitive: false);
    final extras = await client.fetchExtras(item.id);
    final trailer = TrailerPreview.pick(item, extras);
    if (trailer == null) return (source: null, definitive: true);
    final source = await TrailerPreview.resolveOrThrow(
      client: client,
      trailer: trailer.copyWith(
        serverId: item.serverId ?? trailer.serverId,
        serverName: item.serverName ?? trailer.serverName,
      ),
    );
    return (source: source, definitive: true);
  }

  void _onTrailer() {
    // Playing: the next card's trailer gets resolved.
    if (_trailer.phase == KFeaturedTrailerPhase.showing) {
      final index = _trailer.activeIndex;
      if (index != null) _prefetch(index + 1);
    }
  }

  int _pageOf(ScrollMetrics metrics) {
    final page = (metrics.pixels / _extent).round();
    return page.clamp(0, math.max(0, _items.length - 1));
  }

  bool _onListScroll(ScrollNotification notification) {
    // TV: focus decides, the list's own scrolling (keeping the focused card in
    // view) says nothing about which card is at rest.
    if (widget.tv) return false;
    if (notification.depth != 0 || notification.metrics.axis != Axis.horizontal) return false;
    if (notification is ScrollStartNotification) {
      _trailer.scrollStarted(drag: notification.dragDetails != null);
    } else if (notification is ScrollEndNotification) {
      _trailer.settleOn(_pageOf(notification.metrics));
    }
    return false;
  }

  /// Tells the trailer which card the row sits on once the list has been laid
  /// out with its items.
  void _scheduleSettle() {
    if (_settleScheduled || _items.isEmpty) return;
    _settleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settleScheduled = false;
      if (!mounted || _items.isEmpty) return;
      if (widget.tv) {
        _measure();
        return;
      }
      final page = _list.hasClients ? _pageOf(_list.position) : 0;
      _trailer.settleOn(page);
      _measure();
    });
  }

  /// TV: focus moved onto / off card [index]. The trailer goes at once when
  /// focus leaves a card; it is wanted again only once focus has rested on a
  /// card for [KTv.trailerRest].
  void _onTvFocus(int index, bool focused) {
    _tvRest?.cancel();
    _tvRest = null;
    _trailer.scrollStarted(drag: false);
    if (!focused) return;
    _prefetch(index);
    _tvRest = Timer(KTv.trailerRest, () {
      _tvRest = null;
      if (mounted) _trailer.settleOn(index);
    });
  }

  // ------------------------------------------------------------ visibility ---

  void _onPageScroll() {
    // Runs on every tick of the page's scroll: it only arms a timer. The
    // measurement happens when the timer fires, between frames (so after the
    // layout of the last tick), at most every [visibilityInterval] while the
    // page moves and once more after its last tick.
    _trailingMeasure ??= Timer(KFeaturedTrailerRow.visibilityInterval, () {
      _trailingMeasure = null;
      if (mounted) _measure();
    });
  }

  /// How much of the cards is inside the page's viewport, vertically.
  void _measure() {
    final box = _listKey.currentContext?.findRenderObject();
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || viewport is! RenderBox || !viewport.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final viewTop = viewport.localToGlobal(Offset.zero).dy;
    final visible = math.min(top + box.size.height, viewTop + viewport.size.height) - math.max(top, viewTop);
    final fraction = box.size.height <= 0 ? 0.0 : (visible / box.size.height).clamp(0.0, 1.0);
    _trailer.setVisibleFraction(fraction);
    // About to be on screen: the front card's trailer is looked up now.
    if (fraction >= 0.2 && _items.isNotEmpty) _prefetch(_trailer.activeIndex ?? 0);
  }

  // ----------------------------------------------------------------- build ---

  @override
  Widget build(BuildContext context) {
    final choice = _choice;
    if (widget.tv) KTvRowScope.maybeOf(context)?.focus.count = choice == null ? 0 : _items.length;
    if (choice == null || _items.isEmpty) return const SizedBox.shrink();
    KFeaturedTrailerRow.debugBuilds++;
    _tablet = kinoraTablet(context);
    _inset = kinoraSidebarInset(context);
    final title = choice.title.isEmpty ? t.kinoraHome.featuredCollection : choice.title;
    final tv = widget.tv;
    return Padding(
      padding: tv ? EdgeInsets.zero : const EdgeInsets.only(top: KSpace.sectionGap - 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: _padH),
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: tv ? KText.section.copyWith(fontSize: 32, letterSpacing: -0.4) : KText.section,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t.kinoraHome.featuredRowSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KText.callout.copyWith(fontSize: tv ? 20 : 13, color: KColors.textTertiary),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: tv ? KTv.titleToRow - 8 : 12),
          SizedBox(
            key: _listKey,
            height: tv ? _cardH + 2 * KTv.focusBleed : _cardH,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onListScroll,
              child: ListView.builder(
                controller: _list,
                scrollDirection: Axis.horizontal,
                clipBehavior: tv ? Clip.none : Clip.hardEdge,
                physics: tv ? const ClampingScrollPhysics() : KCardSnapPhysics(extent: _extent),
                padding: EdgeInsets.only(
                  left: _padH,
                  right: _padH - _gap,
                  top: tv ? KTv.focusBleed : 0,
                  bottom: tv ? KTv.focusBleed : 0,
                ),
                itemExtent: _extent,
                // One card ahead is built (and its picture decoded) before it
                // scrolls in, not in the frame it appears.
                scrollCacheExtent: ScrollCacheExtent.pixels(_extent),
                itemCount: _items.length,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: false,
                addSemanticIndexes: false,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(right: _gap),
                  child: _FeaturedCard(
                    key: ValueKey<String>(_items[index].globalKey),
                    item: _items[index],
                    data: _cards[_items[index].globalKey]!,
                    index: index,
                    controller: _trailer,
                    tv: tv,
                    onTap: () => widget.onOpenItem(_items[index]),
                    onTvFocus: (focused) => _onTvFocus(index, focused),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// [PageScrollPhysics] for a list whose items are [extent] wide and start at
/// the left edge of the viewport: a fling lands on the next (or previous)
/// card's start, never between two.
class KCardSnapPhysics extends ScrollPhysics {
  const KCardSnapPhysics({required this.extent, super.parent});

  final double extent;

  @override
  KCardSnapPhysics applyTo(ScrollPhysics? ancestor) => KCardSnapPhysics(extent: extent, parent: buildParent(ancestor));

  double _target(ScrollMetrics position, Tolerance tolerance, double velocity) {
    var page = position.pixels / extent;
    if (velocity < -tolerance.velocity) {
      page -= 0.5;
    } else if (velocity > tolerance.velocity) {
      page += 0.5;
    }
    return page.roundToDouble() * extent;
  }

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    // Out of range: the usual physics bring it back.
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _target(position, tolerance, velocity).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target != position.pixels) {
      return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: tolerance);
    }
    return null;
  }

  @override
  bool get allowImplicitScrolling => false;
}

// --------------------------------------------------------------------- card ---

class _FeaturedCard extends StatefulWidget {
  const _FeaturedCard({
    super.key,
    required this.item,
    required this.data,
    required this.index,
    required this.controller,
    required this.onTap,
    this.tv = false,
    this.onTvFocus,
  });

  final MediaItem item;
  final ValueListenable<KFeaturedCardData> data;
  final int index;
  final KFeaturedTrailerController controller;
  final VoidCallback onTap;
  final bool tv;
  final ValueChanged<bool>? onTvFocus;

  @override
  State<_FeaturedCard> createState() => _FeaturedCardState();
}

class _FeaturedCardState extends State<_FeaturedCard> {
  final KImageSlot _slot = KImageSlot();

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(KFeaturedTrailerRow.radius));
  static const BorderRadius _tvRadius = BorderRadius.all(Radius.circular(KTv.featuredRadius));

  @override
  Widget build(BuildContext context) {
    KFeaturedTrailerRow.debugBuilds++;
    final item = widget.item;
    final tv = widget.tv;
    final radius = tv ? _tvRadius : _radius;
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(item.serverId));
    final heroItem = mediaDetailHeroItemFor(item);
    final scale = !tv && kinoraTablet(context) ? KTablet.cardScale : 1.0;
    final w = tv ? KTv.featuredW : KFeaturedTrailerRow.cardWidth * scale;
    final h = tv ? KTv.featuredH : KFeaturedTrailerRow.cardHeight * scale;
    final k = w / KFeaturedTrailerRow.cardWidth;
    final artPath = item.heroArtCandidates(containerAspectRatio: w / h).firstOrNull;
    final card = KHeroSource(
      id: item.globalKey,
      image: _slot,
      borderRadius: radius,
      onPress: () => KDetailHeroImage.warm(context, heroItem, client),
      onPressCancel: () => KDetailHeroImage.cancel(heroItem.globalKey),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The picture: decoded once at the card's size.
              RepaintBoundary(
                child: OptimizedMediaImage(
                  client: client,
                  imagePath: artPath ?? item.thumbPath,
                  width: w,
                  height: h,
                  // Fetched and decoded at the card's own size, not the 16:9 hero's.
                  imageType: ImageType.cover,
                  placeholder: (_, _) => const PlaceholderContainer(),
                  errorWidget: (_, _, _) => const PlaceholderContainer(),
                  heroImageSlot: _slot,
                ),
              ),
              // The trailer, over the picture and under the scrim.
              _TrailerVideoLayer(controller: widget.controller, index: widget.index),
              // Scrim and the title block.
              RepaintBoundary(
                child: _CardForeground(data: widget.data, client: client, k: k, tv: tv),
              ),
              _TrailerChrome(controller: widget.controller, index: widget.index, k: k, tv: tv),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: const Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (tv) {
      return KTvFocusable(
        index: widget.index,
        borderRadius: radius,
        semanticLabel: item.displayTitle,
        onSelect: widget.onTap,
        onFocusChange: widget.onTvFocus,
        child: card,
      );
    }
    return Pressable(
      onTap: widget.onTap,
      pressedScale: 0.98,
      child: Semantics(button: true, label: item.displayTitle, child: card),
    );
  }
}

/// The scrim and the title, meta line and score at the bottom left.
class _CardForeground extends StatelessWidget {
  const _CardForeground({required this.data, required this.client, this.k = 1, this.tv = false});

  final ValueListenable<KFeaturedCardData> data;
  final MediaServerClient? client;

  /// Size factor against the 300 x 400 phone card (1.6 on the TV's 480 x 640).
  final double k;

  /// Read from the sofa: the meta line does not go under the TV's smallest text.
  final bool tv;

  /// rgba(0,0,0): .25 at the top, 0 at 30 %, .2 at 55 %, .9 at the bottom.
  static const BoxDecoration _scrim = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x40000000), Color(0x00000000), Color(0x33000000), Color(0xE6000000)],
      stops: [0, 0.3, 0.55, 1],
    ),
  );

  double get _inner => (KFeaturedTrailerRow.cardWidth - 32) * k;

  /// The logo's slot: at most 70 % of the card wide, 90 high. The title that
  /// stands in for a missing logo fills the same box, so nothing moves when a
  /// logo arrives.
  double get _logoWidth => KFeaturedTrailerRow.cardWidth * 0.7 * k;
  double get _logoHeight => 90 * k;

  TextStyle get _titleStyle => TextStyle(
    fontFamily: 'Inter',
    fontSize: 28 * k,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5 * k,
    height: 1.05,
    color: KColors.text,
    shadows: const [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
  );

  /// "Película · Drama · 2025"; a show: "Serie · Drama · 3 temporadas".
  static String _metaText(MediaItem item) {
    final genres = item.genres?.take(item.isShow ? 1 : 2) ?? const <String>[];
    final seasons = item.childCount;
    return [
      item.isShow ? t.discover.tvShow : t.discover.movie,
      ...genres,
      if (item.isShow && seasons != null && seasons > 0) t.kinoraDetail.seasonCount(n: seasons),
      if (!item.isShow && item.year != null) '${item.year}',
    ].join(' · ');
  }

  Widget _title(MediaItem item) => FittingTitleText(
    item.displayTitle,
    style: _titleStyle,
    textAlign: TextAlign.center,
    alignment: Alignment.bottomCenter,
  );

  Widget _logoSlot(MediaItem item, bool resolved) {
    final Widget child;
    if (item.clearLogoPath != null) {
      child = ClearLogoImage(
        client: client,
        logoPath: item.clearLogoPath,
        width: _logoWidth,
        height: _logoHeight,
        fallbackWidth: _inner,
        alignment: Alignment.bottomCenter,
        fadeInDuration: const Duration(milliseconds: 300),
        fallbackBuilder: (context) => _title(item),
      );
    } else if (resolved) {
      // No logo exists: the title, faded in.
      child = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 250),
        builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
        child: _title(item),
      );
    } else {
      // Still asking the server: nothing yet (a title that then turned into a
      // logo would be a visible swap).
      child = const SizedBox.shrink();
    }
    return SizedBox(width: _inner, height: _logoHeight, child: child);
  }

  Widget _info(BuildContext context, MediaItem item, bool resolved) {
    final rating = item.contentRating == null ? '' : formatContentRating(item.contentRating!);
    final ratings = mediaRatingsFor(item);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _logoSlot(item, resolved),
        SizedBox(height: 8 * k),
        Text(
          _metaText(item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: tv ? KTv.textSmall : 13 * k,
            height: 1.2,
            color: const Color(0xB3FFFFFF),
          ),
        ),
        if (rating.isNotEmpty || ratings.isNotEmpty) ...[
          SizedBox(height: 8 * k),
          // One line, never wrapping: what does not fit is dropped.
          KOneLineRow(
            spacing: 6 * k,
            center: true,
            children: [
              if (rating.isNotEmpty) KOutlineBadge(rating),
              if (ratings.isNotEmpty)
                SizedBox(
                  height: kBadgeHeight * k,
                  child: InlineRatingBadges(
                    ratings: ratings,
                    iconSize: 11 * k,
                    spacing: 3 * k,
                    entrySpacing: 7 * k,
                    foregroundColor: const Color(0xB3FFFFFF),
                    textStyle: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11 * k,
                      height: 1,
                      fontWeight: FontWeight.w600,
                      color: Color(0xB3FFFFFF),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(child: DecoratedBox(decoration: _scrim)),
        Positioned(
          left: 16 * k,
          right: 16 * k,
          bottom: 20 * k,
          child: ValueListenableBuilder<KFeaturedCardData>(
            valueListenable: data,
            builder: (context, d, _) => _info(context, d.item, d.resolved),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- video ---

/// The video of the card the trailer belongs to; nothing at all (no layer, no
/// listener work worth the name) on every other card.
class _TrailerVideoLayer extends StatelessWidget {
  const _TrailerVideoLayer({required this.controller, required this.index});

  final KFeaturedTrailerController controller;
  final int index;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final player = controller.player;
        if (player == null || controller.videoIndex != index) return const SizedBox.shrink();
        final size = player.playback.value.size;
        if (size.isEmpty) return const SizedBox.shrink();
        return IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: FadeTransition(
                opacity: controller.fade,
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(width: size.width, height: size.height, child: player.buildView()),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The mute button, top right: a faked-glass circle (translucent fill and a
/// hairline, no backdrop read) that fades in with the video and out with it.
class _TrailerChrome extends StatelessWidget {
  const _TrailerChrome({required this.controller, required this.index, this.k = 1, this.tv = false});

  final KFeaturedTrailerController controller;
  final int index;
  final double k;

  /// TV: the mute button is a plain indicator (no touch) and a "Tráiler"
  /// label sits top left while the video shows.
  final bool tv;

  static const Color _fill = Color(0x80222226);
  static const Color _border = Color(0x21FFFFFF);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.videoIndex != index) return const SizedBox.shrink();
        return FadeTransition(
          opacity: controller.fade,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: (12 - 7) * k,
                top: (12 - 7) * k,
                child: _MuteButton(controller: controller, k: k),
              ),
              if (tv)
                Positioned(
                  left: 22,
                  top: 26,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0xD928282C),
                      borderRadius: BorderRadius.all(Radius.circular(20)),
                    ),
                    child: SizedBox(
                      height: 40,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            t.kinoraMenu.trailer,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: KTv.textSmall,
                              fontWeight: FontWeight.w600,
                              color: KColors.text,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A 30 px circle in a 44 px touch target.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.controller, this.k = 1});

  final KFeaturedTrailerController controller;
  final double k;

  @override
  Widget build(BuildContext context) {
    final muted = controller.muted;
    return Semantics(
      button: true,
      label: muted ? t.kinoraDetail.unmuteTrailer : t.kinoraDetail.muteTrailer,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: controller.toggleMute,
        child: SizedBox.square(
          dimension: 44 * k,
          child: Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: _TrailerChrome._fill,
                shape: BoxShape.circle,
                border: Border.fromBorderSide(BorderSide(color: _TrailerChrome._border)),
              ),
              child: SizedBox.square(
                dimension: 30 * k,
                child: Center(
                  child: AppIcon(
                    muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded,
                    fill: 1,
                    size: 16 * k,
                    color: KColors.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
