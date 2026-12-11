import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../home/featured_collection.dart';
import '../../home/home_hero.dart';
import '../../home/top10.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_focus.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_featured_collection.dart';
import 'tv_rows.dart';

/// Builds a row of the TV Home that the screen owns the data of (the featured
/// trailer row). Given the row's page scroll controller; the row is wrapped in
/// a [KTvRowHost] by the Home.
typedef KTvHomeRowBuilder = Widget Function(BuildContext context, ScrollController scrollController);

/// The Kinora Home on a TV (the Main board at 1920 x 1080): the big moving
/// hero, Continuar viendo, Top 10, the featured trailer row and the other
/// hubs, all navigated with the D-pad.
///
/// Data-less: [KinoraTvHome] draws what it is given. The Discover screen owns
/// the data and the navigation (see `_buildKinoraTvContent`) and hands over
/// plain lists and callbacks, so the Home is testable without servers.
///
/// Focus, top to bottom: the hero (Left / Right change the slide, Select
/// plays, the context-menu key opens the details), then each row of cards
/// (Select opens the details page), in page order. Up from the first row
/// returns to the hero, Up from the hero calls [onFocusTopBar]. Back is the
/// shell's: it takes focus to the top bar. Drawn at canvas size: put it in a
/// [KTvCanvas].
///
/// Performance: no blur anywhere, no parallax, no drift (the hero crossfades),
/// artwork requested at the size shown, rows built lazily, and every
/// repainting layer (page dots, trailer video) in its own boundary.
class KinoraTvHome extends StatefulWidget {
  const KinoraTvHome({
    super.key,
    required this.onDeck,
    required this.hubs,
    required this.clientFor,
    required this.onOpen,
    required this.onPlay,
    required this.onFocusTopBar,
    this.continueWatchingTitle,
    this.top10,
    this.featuredBuilder,
    this.channelsBuilder,
    this.onExploreHub,
    this.showHero = true,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    this.emptyMessage,
    this.heroAdvance = KTv.heroAdvance,
    this.resolveItem,
  });

  /// The hero's slide as it is now (fresh watch state for the resume label);
  /// the item itself when null.
  final MediaItem Function(BuildContext context, MediaItem item)? resolveItem;

  /// Continue Watching: the hero's slides and the first row.
  final List<MediaItem> onDeck;

  /// The other hubs, in order (hubs without items are skipped).
  final List<MediaHub> hubs;

  final MediaServerClient? Function(MediaItem? item) clientFor;

  /// A card was selected: open its detail page.
  final void Function(MediaItem item) onOpen;

  /// The hero's play pill was selected.
  final void Function(MediaItem item) onPlay;

  /// D-pad Up from the top of the page.
  final VoidCallback onFocusTopBar;

  final String? continueWatchingTitle;

  /// The "Top 10 en tu servidor" data; the row is shown once it has enough.
  final KTop10Controller? top10;

  /// The featured trailer row (built by the screen: it follows the Home's
  /// provider and settings). Null: no such row.
  final KTvHomeRowBuilder? featuredBuilder;

  /// The streaming channels row (Apple TV+, Netflix, etc.) placed halfway down
  /// the hub list. Null: no such row.
  final KTvHomeRowBuilder? channelsBuilder;

  /// Called when "Explorar todo" is selected on a seasonal featured collection.
  final void Function(MediaHub hub)? onExploreHub;

  final bool showHero;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final String? emptyMessage;

  /// How long a hero slide stays.
  final Duration heroAdvance;

  @override
  State<KinoraTvHome> createState() => KinoraTvHomeState();
}

/// Hero as a target of [KTvNav].
class _HeroTarget implements KTvFocusTarget {
  _HeroTarget(this.node, this.hasSlides);

  final FocusNode node;
  final bool Function() hasSlides;

  @override
  bool get mounted => node.context != null;

  @override
  bool get canFocus => mounted && hasSlides();

  @override
  bool requestFocus() {
    if (!canFocus) return false;
    node.requestFocus();
    return true;
  }
}

class KinoraTvHomeState extends State<KinoraTvHome> {
  final ScrollController _scroll = ScrollController();
  final PageController _heroPages = PageController();
  final ValueNotifier<int> _heroIndex = ValueNotifier<int>(0);
  final ValueNotifier<double> _heroProgress = ValueNotifier<double>(0);
  final ValueNotifier<bool> _heroFocused = ValueNotifier<bool>(false);
  final ValueNotifier<int> _heroAction = ValueNotifier<int>(0);
  late final Listenable _heroListenables = Listenable.merge([_heroFocused, _heroAction]);
  final FocusNode _heroNode = FocusNode(debugLabel: 'ktv-home-hero');
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  late final _HeroTarget _heroTarget = _HeroTarget(_heroNode, () => _hasHero);
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-home-retry');

  Timer? _heroTimer;
  bool _inForeground = true;
  late final AppLifecycleListener _lifecycle;
  Duration _heroElapsed = Duration.zero;
  ValueListenable<TickerModeData>? _tickerMode;
  static const Duration _tick = Duration(milliseconds: 250);

  bool get _hasHero => widget.showHero && widget.onDeck.isNotEmpty;

  KTvRowFocus _rowFocus(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: id));

  @override
  void initState() {
    super.initState();
    _nav.onTopBoundary = widget.onFocusTopBar;
    _nav.nudge = _nudge;
    _heroNode.addListener(_onHeroFocus);
    widget.top10?.addListener(_onTop10);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    final life = WidgetsBinding.instance.lifecycleState;
    _inForeground = life == null || life == AppLifecycleState.resumed;
    _startHeroTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = tickers..addListener(_onTickerMode);
      _syncHeroTimer();
    }
  }

  @override
  void didUpdateWidget(KinoraTvHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    _nav.onTopBoundary = widget.onFocusTopBar;
    if (!identical(oldWidget.top10, widget.top10)) {
      oldWidget.top10?.removeListener(_onTop10);
      widget.top10?.addListener(_onTop10);
    }
    if (_heroIndex.value >= widget.onDeck.length) {
      _heroIndex.value = 0;
      if (_heroPages.hasClients && widget.onDeck.isNotEmpty) _heroPages.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    _lifecycle.dispose();
    _tickerMode?.removeListener(_onTickerMode);
    widget.top10?.removeListener(_onTop10);
    _heroNode.removeListener(_onHeroFocus);
    _heroNode.dispose();
    _retryNode.dispose();
    for (final row in _rows.values) {
      row.dispose();
    }
    _heroIndex.dispose();
    _heroProgress.dispose();
    _heroFocused.dispose();
    _heroAction.dispose();
    _heroPages.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTop10() {
    if (mounted) setState(() {});
  }

  void _onTickerMode() {
    // A tab or a route that is not showing holds the hero where it is.
    if (!(_tickerMode?.value.enabled ?? true)) _heroElapsed = Duration.zero;
    _syncHeroTimer();
  }

  void _onLifecycle(AppLifecycleState state) {
    _inForeground = state == AppLifecycleState.resumed;
    if (!_inForeground) _heroElapsed = Duration.zero;
    _syncHeroTimer();
  }

  /// The 250 ms clock runs only while the tab and route show and the app is in
  /// the foreground.
  void _syncHeroTimer() {
    final run = _inForeground && (_tickerMode?.value.enabled ?? true);
    if (!run) {
      _heroTimer?.cancel();
      _heroTimer = null;
    } else if (_heroTimer == null && mounted) {
      _heroTimer = Timer.periodic(_tick, (_) => _onHeroTick());
    }
  }

  /// Whether the hero clock is ticking (tests).
  @visibleForTesting
  bool get heroTimerActive => _heroTimer?.isActive ?? false;

  // ----------------------------------------------------------------- focus ---

  /// Focus for the first time or when the shell hands the page the D-pad:
  /// the hero, else the first row. False when the page holds nothing
  /// focusable (loading, empty).
  bool focusInitial() {
    if (_hasHero && _heroTarget.requestFocus()) return true;
    // Scrolled deep, the hero (or the first rows) left the lazy list: the
    // loop below would land on whichever middle row is still built. Go back to
    // the top first and focus from there once it is laid out.
    if (_scroll.hasClients && _scroll.offset > 0 && _nav.targets.isNotEmpty && !_nav.targets.first.mounted) {
      _scroll.jumpTo(0);
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted) focusInitial();
        })
        ..scheduleFrame();
      return true;
    }
    for (final target in _nav.targets) {
      if (target.canFocus && target.requestFocus()) return true;
    }
    if (widget.errorMessage != null && _retryNode.context != null) {
      _retryNode.requestFocus();
      return true;
    }
    return false;
  }

  /// Whether the D-pad is anywhere on the page.
  bool get hasFocus => _heroNode.hasFocus || _retryNode.hasFocus || _rows.values.any((row) => row.hasFocus);

  /// Index of the hero's slide.
  int get heroIndex => _heroIndex.value;

  void _onHeroFocus() {
    final focused = _heroNode.hasFocus;
    if (_heroFocused.value != focused) _heroFocused.value = focused;
    if (_heroAction.value != 0) _heroAction.value = 0;
    if (focused && _scroll.hasClients && _scroll.offset > 0) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: KMotion.d(context, const Duration(milliseconds: 250)),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _nudge(int dir) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + dir * 500).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(target);
  }

  // ------------------------------------------------------------------ hero ---

  void _startHeroTimer() {
    _heroTimer?.cancel();
    _heroElapsed = Duration.zero;
    _heroProgress.value = 0;
    _heroTimer = null;
    _syncHeroTimer();
  }

  /// Slides advance by themselves, with a plain crossfade, while the hero is
  /// on screen and its tab and route are showing; otherwise the clock holds.
  void _onHeroTick() {
    if (!mounted || !_hasHero || widget.onDeck.length < 2 || !_heroPages.hasClients) return;
    if (!(_tickerMode?.value.enabled ?? true)) return;
    if (_scroll.hasClients && _scroll.offset > KTv.heroHeight * 0.5) return;
    _heroElapsed += _tick;
    if (_heroElapsed >= widget.heroAdvance) {
      _goToSlide((_heroIndex.value + 1) % widget.onDeck.length);
    } else {
      _heroProgress.value = _heroElapsed.inMilliseconds / widget.heroAdvance.inMilliseconds;
    }
  }

  void _goToSlide(int index) {
    if (!_heroPages.hasClients || index < 0 || index >= widget.onDeck.length) return;
    _heroElapsed = Duration.zero;
    _heroProgress.value = 0;
    _heroAction.value = 0;
    unawaited(
      _heroPages.animateToPage(
        index,
        duration: KMotion.d(context, const Duration(milliseconds: 600)),
        curve: Curves.easeInOut,
      ),
    );
  }

  KeyEventResult _onHeroKey(FocusNode node, KeyEvent event) {
    final items = widget.onDeck;
    if (items.isEmpty) return KeyEventResult.ignored;
    final current = items[_heroIndex.value.clamp(0, items.length - 1)];
    final select = handleOneShotSelect(
      event,
      () => _heroAction.value == 1 ? widget.onOpen(current) : widget.onPlay(current),
    );
    if (select != KeyEventResult.ignored) return select;
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_heroAction.value == 1) {
        _heroAction.value = 0;
        _heroElapsed = Duration.zero;
        _heroProgress.value = 0;
      } else if (_heroIndex.value > 0) {
        _goToSlide(_heroIndex.value - 1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_heroAction.value == 0) {
        _heroAction.value = 1;
        _heroElapsed = Duration.zero;
        _heroProgress.value = 0;
      } else if (_heroIndex.value < items.length - 1) {
        _goToSlide(_heroIndex.value + 1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _nav.move(_heroTarget, up: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.onFocusTopBar();
      return KeyEventResult.handled;
    }
    if (key.isContextMenuKey) {
      widget.onOpen(current);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _heroArtwork(BuildContext context, int index, bool active, Size artSize) {
    if (index >= widget.onDeck.length) return const ColoredBox(color: KColors.surface);
    final item = widget.onDeck[index];
    final paths = item.heroArtCandidates(containerAspectRatio: artSize.width / artSize.height);
    if (paths.isEmpty) return const ColoredBox(color: KColors.surface);
    // Requested at the size it is shown: the canvas' 1920 x hero height.
    return OptimizedMediaImage(
      client: widget.clientFor(item),
      imagePath: paths.first,
      width: artSize.width,
      height: artSize.height,
      imageType: ImageType.art,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => const ColoredBox(color: KColors.surface),
      errorWidget: (_, _, _) => const ColoredBox(color: KColors.surface),
    );
  }

  Widget _buildHero(BuildContext context) {
    final items = widget.onDeck;
    final height = kinoraTvHeroHeight(MediaQuery.sizeOf(context));
    return Focus(
      focusNode: _heroNode,
      onKeyEvent: _onHeroKey,
      child: KinoraHomeHero(
        tv: true,
        itemCount: items.length,
        height: height,
        controller: _heroPages,
        pageIndex: _heroIndex,
        indicatorProgress: _heroProgress,
        scrollController: _scroll,
        artworkBuilder: _heroArtwork,
        onPageChanged: (index) {
          if (index < 0 || index >= items.length) return;
          _heroIndex.value = index;
          _heroAction.value = 0;
          _heroElapsed = Duration.zero;
          _heroProgress.value = 0;
        },
        onTouchStart: () {},
        onTouchEnd: () {},
        pageBuilder: (context, index) {
          final item = items[index];
          return ListenableBuilder(
            listenable: _heroListenables,
            builder: (context, _) => KinoraHeroPage(
              item: widget.resolveItem?.call(context, item) ?? item,
              client: widget.clientFor(item),
              tv: true,
              tvFocused: _heroFocused.value,
              tvFocusedAction: _heroAction.value,
              onPlay: () => widget.onPlay(item),
              onOpen: () => widget.onOpen(item),
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ rows ---

  /// Row builders in page order, with the focus target of each.
  List<(String, KTvFocusTarget, WidgetBuilder)> _rowSpecs() {
    final specs = <(String, KTvFocusTarget, WidgetBuilder)>[];
    void add(String id, WidgetBuilder builder) => specs.add((id, _rowFocus(id), builder));

    if (widget.onDeck.isNotEmpty) {
      add('continue_watching', (context) {
        final items = widget.onDeck;
        return KTvCardRow(
          focus: _rowFocus('continue_watching'),
          nav: _nav,
          topGap: 10,
          title: widget.continueWatchingTitle ?? t.discover.continueWatching,
          itemCount: items.length,
          cardHeight: KTv.rowWideH,
          itemExtent: KTv.rowWideW,
          itemBuilder: (context, i) => KTvMediaCard(
            item: items[i],
            client: widget.clientFor(items[i]),
            index: i,
            width: KTv.rowWideW,
            height: KTv.rowWideH,
            wide: true,
            continueOverlay: true,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      });
    }
    final top10 = widget.top10;
    if (top10 != null && top10.visible) {
      add('top10', (context) {
        final items = top10.items;
        return KTvCardRow(
          focus: _rowFocus('top10'),
          nav: _nav,
          title: t.kinoraHome.top10Title,
          subtitle: top10.recent ? t.kinoraHome.top10SubtitleMonth : t.kinoraHome.top10Subtitle,
          itemCount: items.length,
          cardHeight: KTv.rowPosterH,
          itemBuilder: (context, i) => KTvTop10Item(
            item: items[i],
            client: widget.clientFor(items[i]),
            rank: i + 1,
            index: i,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      });
    }
    final featured = widget.featuredBuilder;
    if (featured != null) {
      add('featured', (context) {
        final focus = _rowFocus('featured');
        return KTvRowHost(
          focus: focus,
          nav: _nav,
          child: Padding(
            padding: const EdgeInsets.only(top: KTv.sectionGap - KTv.focusBleed),
            child: featured(context, _scroll),
          ),
        );
      });
    }
    final visibleHubs = [
      for (final hub in widget.hubs)
        if (hub.items.isNotEmpty) hub,
    ];
    final channels = widget.channelsBuilder;
    final channelsAt = visibleHubs.isEmpty ? 0 : (visibleHubs.length ~/ 2).clamp(1, visibleHubs.length);
    void addChannels() {
      if (channels == null) return;
      add('channels', (context) {
        return KTvRowHost(focus: _rowFocus('channels'), nav: _nav, child: channels(context, _scroll));
      });
    }

    final seen = <String>{};
    for (var idx = 0; idx < visibleHubs.length; idx++) {
      if (idx == channelsAt) addChannels();
      final hub = visibleHubs[idx];
      var id = 'hub:${hub.serverId ?? ''}:${hub.identifier ?? hub.id}';
      if (!seen.add(id)) id = '$id#${seen.length}';
      final seasonTheme = KSeasonTheme.forHub(hub);
      if (seasonTheme != null) {
        add(id, (context) {
          return KTvFeaturedCollection(
            hub: hub,
            theme: seasonTheme,
            focus: _rowFocus(id),
            nav: _nav,
            clientFor: widget.clientFor,
            onOpen: widget.onOpen,
            onExplore: widget.onExploreHub == null ? null : () => widget.onExploreHub!(hub),
          );
        });
        continue;
      }
      final wide = hub.items.every((item) => item.isEpisode);
      add(id, (context) {
        final items = hub.items;
        return KTvCardRow(
          focus: _rowFocus(id),
          nav: _nav,
          title: hub.title,
          itemCount: items.length,
          cardHeight: wide ? KTv.rowWideH : KTv.rowPosterH,
          itemExtent: wide ? KTv.rowWideW : KTv.rowPosterW,
          captionHeight: wide ? 0 : KTv.captionHeight,
          itemBuilder: (context, i) => KTvMediaCard(
            item: items[i],
            client: widget.clientFor(items[i]),
            index: i,
            width: wide ? KTv.rowWideW : KTv.rowPosterW,
            height: wide ? KTv.rowWideH : KTv.rowPosterH,
            wide: wide,
            label: !wide,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      });
    }
    if (channelsAt == visibleHubs.length) addChannels();
    // Rows that left take their focus memory with them.
    final live = {for (final spec in specs) spec.$1};
    for (final id in _rows.keys.where((id) => !live.contains(id)).toList()) {
      _rows.remove(id)?.dispose();
    }
    return specs;
  }

  @override
  Widget build(BuildContext context) {
    final specs = _rowSpecs();
    _nav.targets = [if (_hasHero) _heroTarget, for (final spec in specs) spec.$2];
    final top = _hasHero ? null : const SizedBox(height: KTv.barReserve);
    // The host-owned rows (featured, channels) are always in [specs] but can
    // collapse to nothing, so loading and error are judged on the data rows
    // only; otherwise the skeleton and Retry could never show.
    final top10 = widget.top10;
    final hasContent =
        widget.onDeck.isNotEmpty || (top10 != null && top10.visible) || widget.hubs.any((hub) => hub.items.isNotEmpty);
    // Nothing to show from the server: the host rows (which may be empty
    // themselves) are followed by the "no content" line, never a blank page.
    final noData = !hasContent && !widget.loading && widget.errorMessage == null;
    return ColoredBox(
      color: KColors.bg,
      child: CustomScrollView(
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
        slivers: [
          SliverToBoxAdapter(child: _hasHero ? _buildHero(context) : top),
          if (widget.loading && !hasContent)
            const SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [KTvRowSkeleton(wide: true, topGap: 10), KTvRowSkeleton(hasCaption: true)],
              ),
            )
          else if (widget.errorMessage != null && !hasContent)
            SliverToBoxAdapter(child: _buildError(context))
          else if (specs.isEmpty && !widget.loading)
            SliverToBoxAdapter(child: _buildEmpty(context))
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) => RepaintBoundary(
                  key: ValueKey(specs[i].$1),
                  child: Builder(builder: specs[i].$3),
                ),
                childCount: specs.length,
                findChildIndexCallback: (key) {
                  final id = (key as ValueKey<String>).value;
                  final index = specs.indexWhere((s) => s.$1 == id);
                  return index < 0 ? null : index;
                },
              ),
            ),
          if (noData && specs.isNotEmpty) SliverToBoxAdapter(child: _buildEmpty(context)),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return SizedBox(
      height: 360,
      child: Center(
        child: Text(
          widget.emptyMessage ?? t.discover.noContentAvailable,
          style: KText.title.copyWith(color: KColors.textSecondary),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    return SizedBox(
      height: 420,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(widget.errorMessage!, style: KText.title.copyWith(color: KColors.textSecondary)),
          if (widget.onRetry != null) ...[
            const SizedBox(height: 28),
            KTvFocusable(
              focusNode: _retryNode,
              scrollIntoView: false,
              borderRadius: BorderRadius.circular(32),
              onSelect: widget.onRetry,
              onKeyEvent: (_, event) {
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  widget.onFocusTopBar();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(32)),
                child: SizedBox(
                  height: 64,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 48),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        t.common.retry,
                        style: KText.button.copyWith(fontSize: 24, color: const Color(0xFF000000)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
