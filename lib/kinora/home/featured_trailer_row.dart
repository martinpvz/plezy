import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../models/featured_collection_choice.dart';
import '../../services/settings_service.dart';
import '../../services/trailer_preview.dart';
import '../../utils/content_utils.dart';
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
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'featured_trailer_controller.dart';
import 'image_slot.dart';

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

  @visibleForTesting
  static void clear() => _items.clear();
}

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
    this.minRefreshGap = const Duration(seconds: 10),
    this.startDelay = KFeaturedTrailerController.defaultStartDelay,
  });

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

  /// Refreshes closer together than this are one refresh: the hubs of the
  /// first load arrive right after the row's own first fetch.
  final Duration minRefreshGap;
  final Duration startDelay;

  /// Tests: build the row's trailers from a fake player.
  @visibleForTesting
  static KTrailerPlayerFactory? debugPlayerFactory;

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
    startDelay: widget.startDelay,
  );
  final ScrollController _list = ScrollController();
  final GlobalKey _listKey = GlobalKey(debugLabel: 'KFeaturedTrailerRow.list');

  ValueNotifier<FeaturedCollectionChoice?>? _setting;
  ValueNotifier<TrailerAutoplay>? _autoplay;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _reducedMotion = false;

  FeaturedCollectionChoice? _choice;
  List<MediaItem> _items = const [];
  int _loadToken = 0;
  DateTime? _loadedAt;
  Object? _seenRefreshToken;

  Timer? _trailingMeasure;
  bool _settleScheduled = false;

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
    _seenRefreshToken = widget.refreshToken?.call();
    widget.refreshListenable?.addListener(_onHomeData);
    widget.scrollController.addListener(_onPageScroll);
    _trailer.setForeground(
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed,
    );
    _applyAutoplay();
    _adoptChoice(first: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _reducedMotion = KMotion.reduced(context);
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
    _setting?.removeListener(_onSetting);
    _autoplay?.removeListener(_onAutoplay);
    _tickerMode?.removeListener(_onTickerMode);
    widget.refreshListenable?.removeListener(_onHomeData);
    widget.scrollController.removeListener(_onPageScroll);
    _trailingMeasure?.cancel();
    _loadToken++;
    _trailer.dispose();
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
    _setItems(cached ?? const [], notify: !first);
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
    final capped = items.take(KFeaturedTrailerRow.maxItems).toList(growable: false);
    KFeaturedRowCache.write(choice, capped);
    if (_sameItems(capped, _items)) return;
    _setItems(capped, notify: true);
  }

  Future<List<MediaItem>> _loadFromServer(FeaturedCollectionChoice choice) async {
    final client = context.tryGetMediaClientForServer(ServerId(choice.serverId));
    if (client == null) return const [];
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

  static bool _sameItems(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].globalKey != b[i].globalKey) return false;
    }
    return true;
  }

  void _setItems(List<MediaItem> items, {required bool notify}) {
    _items = items;
    _trailer.reset();
    if (_list.hasClients) _list.jumpTo(0);
    if (notify && mounted) setState(() {});
    _scheduleSettle();
  }

  // ------------------------------------------------------ trailer plumbing ---

  Future<KTrailerSource?> _resolve(int index) async {
    if (index < 0 || index >= _items.length) return null;
    final item = _items[index];
    final custom = widget.resolveTrailer;
    if (custom != null) return custom(item);
    try {
      final serverId = serverIdOrNull(item.serverId);
      final client = context.tryGetMediaClientForServer(serverId);
      if (client == null) return null;
      final extras = await client.fetchExtras(item.id);
      final trailer = TrailerPreview.pick(item, extras);
      if (trailer == null) return null;
      if (!await TrailerPreview.allowedNow()) return null;
      return await TrailerPreview.resolve(
        client: client,
        trailer: trailer.copyWith(
          serverId: item.serverId ?? trailer.serverId,
          serverName: item.serverName ?? trailer.serverName,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  int _pageOf(ScrollMetrics metrics) {
    final page = (metrics.pixels / KFeaturedTrailerRow.cardExtent).round();
    return page.clamp(0, math.max(0, _items.length - 1));
  }

  bool _onListScroll(ScrollNotification notification) {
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
      final page = _list.hasClients ? _pageOf(_list.position) : 0;
      _trailer.settleOn(page);
      _measure();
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
    _trailer.setVisibleFraction(box.size.height <= 0 ? 0 : (visible / box.size.height).clamp(0.0, 1.0));
  }

  // ----------------------------------------------------------------- build ---

  @override
  Widget build(BuildContext context) {
    final choice = _choice;
    if (choice == null || _items.isEmpty) return const SizedBox.shrink();
    final title = choice.title.isEmpty ? t.kinoraHome.featuredCollection : choice.title;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.sectionGap - 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: KText.section, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    t.kinoraHome.featuredRowSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KText.callout.copyWith(fontSize: 13, color: KColors.textTertiary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            key: _listKey,
            height: KFeaturedTrailerRow.cardHeight,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onListScroll,
              child: ListView.builder(
                controller: _list,
                scrollDirection: Axis.horizontal,
                physics: const KCardSnapPhysics(extent: KFeaturedTrailerRow.cardExtent),
                padding: const EdgeInsets.only(left: KSpace.screenH, right: KSpace.screenH - KFeaturedTrailerRow.gap),
                itemExtent: KFeaturedTrailerRow.cardExtent,
                itemCount: _items.length,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: false,
                addSemanticIndexes: false,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(right: KFeaturedTrailerRow.gap),
                  child: _FeaturedCard(
                    key: ValueKey<String>(_items[index].globalKey),
                    item: _items[index],
                    index: index,
                    controller: _trailer,
                    onTap: () => widget.onOpenItem(_items[index]),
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
    required this.index,
    required this.controller,
    required this.onTap,
  });

  final MediaItem item;
  final int index;
  final KFeaturedTrailerController controller;
  final VoidCallback onTap;

  @override
  State<_FeaturedCard> createState() => _FeaturedCardState();
}

class _FeaturedCardState extends State<_FeaturedCard> {
  final KImageSlot _slot = KImageSlot();

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(KFeaturedTrailerRow.radius));

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(item.serverId));
    final heroItem = mediaDetailHeroItemFor(item);
    final artPath = item
        .heroArtCandidates(containerAspectRatio: KFeaturedTrailerRow.cardWidth / KFeaturedTrailerRow.cardHeight)
        .firstOrNull;
    const w = KFeaturedTrailerRow.cardWidth;
    const h = KFeaturedTrailerRow.cardHeight;
    return Pressable(
      onTap: widget.onTap,
      pressedScale: 0.98,
      child: Semantics(
        button: true,
        label: item.displayTitle,
        child: KHeroSource(
          id: item.globalKey,
          image: _slot,
          borderRadius: _radius,
          onPress: () => KDetailHeroImage.warm(context, heroItem, client),
          onPressCancel: () => KDetailHeroImage.cancel(heroItem.globalKey),
          child: ClipRRect(
            borderRadius: _radius,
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
                      imageType: artPath != null ? ImageType.art : ImageType.poster,
                      placeholder: (_, _) => const PlaceholderContainer(),
                      errorWidget: (_, _, _) => const PlaceholderContainer(),
                      heroImageSlot: _slot,
                    ),
                  ),
                  // The trailer, over the picture and under the scrim.
                  _TrailerVideoLayer(controller: widget.controller, index: widget.index),
                  // Scrim and the title block.
                  RepaintBoundary(child: _CardForeground(item: item, client: client)),
                  _TrailerChrome(controller: widget.controller, index: widget.index),
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: _radius,
                        border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The scrim and the title, meta line and score at the bottom left.
class _CardForeground extends StatelessWidget {
  const _CardForeground({required this.item, required this.client});

  final MediaItem item;
  final MediaServerClient? client;

  /// rgba(0,0,0): .25 at the top, 0 at 30 %, .2 at 55 %, .9 at the bottom.
  static const BoxDecoration _scrim = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x40000000), Color(0x00000000), Color(0x33000000), Color(0xE6000000)],
      stops: [0, 0.3, 0.55, 1],
    ),
  );

  /// "Película · Drama · 2025"; a show: "Serie · Drama · 3 temporadas".
  String _metaText() {
    final genres = item.genres?.take(item.isShow ? 1 : 2) ?? const <String>[];
    final seasons = item.childCount;
    return [
      item.isShow ? t.discover.tvShow : t.discover.movie,
      ...genres,
      if (item.isShow && seasons != null && seasons > 0) t.kinoraDetail.seasonCount(n: seasons),
      if (!item.isShow && item.year != null) '${item.year}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final rating = item.contentRating == null ? '' : formatContentRating(item.contentRating!);
    final ratings = mediaRatingsFor(item);
    const titleStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 28,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      height: 1.05,
      color: KColors.text,
      shadows: [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
    );
    const inner = KFeaturedTrailerRow.cardWidth - 32;
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(child: DecoratedBox(decoration: _scrim)),
        Positioned(
          left: 16,
          right: 16,
          bottom: 20,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClearLogoImage(
                client: client,
                logoPath: item.clearLogoPath,
                width: math.min(220, inner),
                height: 64,
                fallbackWidth: inner,
                alignment: Alignment.bottomCenter,
                fallbackBuilder: (context) => FittingTitleText(
                  item.displayTitle,
                  style: titleStyle,
                  textAlign: TextAlign.center,
                  alignment: Alignment.bottomCenter,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _metaText(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.2, color: Color(0xB3FFFFFF)),
              ),
              if (rating.isNotEmpty || ratings.isNotEmpty) ...[
                const SizedBox(height: 8),
                // One line, never wrapping: what does not fit is dropped.
                KOneLineRow(
                  spacing: 6,
                  center: true,
                  children: [
                    if (rating.isNotEmpty) KOutlineBadge(rating),
                    if (ratings.isNotEmpty)
                      SizedBox(
                        height: kBadgeHeight,
                        child: InlineRatingBadges(
                          ratings: ratings,
                          iconSize: 11,
                          spacing: 3,
                          entrySpacing: 7,
                          foregroundColor: const Color(0xB3FFFFFF),
                          textStyle: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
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
  const _TrailerChrome({required this.controller, required this.index});

  final KFeaturedTrailerController controller;
  final int index;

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
            children: [Positioned(right: 12 - 7, top: 12 - 7, child: _MuteButton(controller: controller))],
          ),
        );
      },
    );
  }
}

/// A 30 px circle in a 44 px touch target.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.controller});

  final KFeaturedTrailerController controller;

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
          dimension: 44,
          child: Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: _TrailerChrome._fill,
                shape: BoxShape.circle,
                border: Border.fromBorderSide(BorderSide(color: _TrailerChrome._border)),
              ),
              child: SizedBox.square(
                dimension: 30,
                child: Center(
                  child: AppIcon(
                    muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded,
                    fill: 1,
                    size: 16,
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
