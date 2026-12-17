import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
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
import '../../home/image_slot.dart';
import '../../home/top10.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_chrome.dart';
import '../tv_focus.dart';
import '../tv_perf.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_featured_collection.dart';
import 'tv_hero.dart';
import 'tv_home_follow.dart';
import 'tv_home_info.dart';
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
/// Two states, both on one page. With the hero focused the page is the hero
/// (Main.dc.html): left-aligned block, buttons that give way to tags while the
/// top bar has focus. With focus in the rows the page scrolls so the focused
/// row sits under an info header of the focused title, whose backdrop follows
/// focus on the right (Inicio2.dc.html) and the top bar slides away.
///
/// Performance: no blur anywhere, no parallax, no drift (the hero crossfades),
/// artwork requested at the size shown, rows built lazily, and every
/// repainting layer (pager bars, trailer video, the followed backdrop) in its
/// own boundary. Following focus is debounced and cross-fades by opacity.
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

class KinoraTvHomeState extends State<KinoraTvHome> with SingleTickerProviderStateMixin, StagedReveal<KinoraTvHome> {
  final ScrollController _scroll = ScrollController();
  final PageController _heroPages = PageController();
  final ValueNotifier<int> _heroIndex = ValueNotifier<int>(0);
  final ValueNotifier<double> _heroProgress = ValueNotifier<double>(0);
  final ValueNotifier<bool> _heroFocused = ValueNotifier<bool>(false);
  final ValueNotifier<int> _heroAction = ValueNotifier<int>(0);
  late final Listenable _heroListenables = Listenable.merge([_heroFocused, _heroAction, KTvChrome.barFocused]);
  final FocusNode _heroNode = FocusNode(debugLabel: 'ktv-home-hero');
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  late final _HeroTarget _heroTarget = _HeroTarget(_heroNode, () => _hasHero);
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-home-retry');

  /// The title the header and the backdrop show while focus is in the rows
  /// (debounced), and what is waiting to become it.
  final ValueNotifier<MediaItem?> _follow = ValueNotifier<MediaItem?>(null);
  Timer? _followTimer;

  /// 0 (hero state) to 1 (rows state): the header and backdrop opacity, and
  /// how much of the page's top is clipped away.
  late final AnimationController _info = AnimationController(vsync: this);
  bool _homeHasFocus = false;
  bool _inRows = false;

  /// Rows whose cards report the item they are on (the others follow nothing).
  final Set<String> _followRows = {};

  /// A focus move rests this long before the header and backdrop follow it.
  static const Duration followDebounce = Duration(milliseconds: 250);

  Timer? _heroTimer;
  bool _inForeground = true;
  late final AppLifecycleListener _lifecycle;
  Duration _heroElapsed = Duration.zero;
  ValueListenable<TickerModeData>? _tickerMode;

  /// The providers of the hero's slides, to drop their artwork with the page.
  final Map<int, KImageSlot> _heroSlots = {};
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
    _followTimer?.cancel();
    if (KTvChrome.barAway.value) KTvChrome.clearBarAwaySoon();
    _follow.dispose();
    _info.dispose();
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
    KTvPerf.evict([for (final slot in _heroSlots.values) slot.current]);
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

  /// The page is in its rows state when the D-pad is in a row (not on the
  /// hero, not on Retry, not off the page).
  void _syncMode() {
    final inRows = _homeHasFocus && !_heroNode.hasFocus && !_retryNode.hasFocus;
    if (inRows == _inRows) return;
    _inRows = inRows;
    final away = inRows && _hasHero;
    if (KTvChrome.barAway.value != away) KTvChrome.barAway.value = away;
    if (!inRows) {
      _followTimer?.cancel();
      _follow.value = null;
    }
    _updateInfo();
  }

  void _updateInfo() {
    if (!mounted) return;
    final target = _hasHero && _inRows && _follow.value != null ? 1.0 : 0.0;
    if (_info.value == target && !_info.isAnimating) return;
    final duration = KMotion.d(context, const Duration(milliseconds: 250));
    if (duration == Duration.zero) {
      _info.value = target;
    } else {
      unawaited(_info.animateTo(target, duration: duration, curve: Curves.easeOut));
    }
  }

  /// A card of a row has focus (null: a row with nothing to follow). The
  /// first title shows at once; the next ones once focus has rested a moment,
  /// so holding the D-pad does not decode a backdrop per card.
  void _setFollow(MediaItem? item) {
    _followTimer?.cancel();
    _followTimer = null;
    final current = _follow.value;
    if (item == null || current == null || current.globalKey == item.globalKey || KMotion.reduced(context)) {
      _applyFollow(item);
      return;
    }
    _followTimer = Timer(followDebounce, () => _applyFollow(item));
  }

  void _applyFollow(MediaItem? item) {
    if (!mounted) return;
    _follow.value = item;
    _updateInfo();
  }

  /// The title the header and backdrop follow right now (tests).
  @visibleForTesting
  MediaItem? get followed => _follow.value;

  void _onRowFocus(String id, bool focused) {
    if (focused && !_followRows.contains(id)) _setFollow(null);
  }

  void _onHeroFocus() {
    final focused = _heroNode.hasFocus;
    _syncMode();
    if (_heroFocused.value != focused) _heroFocused.value = focused;
    if (_heroAction.value != 0) _heroAction.value = 0;
    if (focused && _scroll.hasClients && _scroll.offset > 0) {
      unawaited(KMotion.scrollTo(_scroll, 0, duration: KMotion.d(context, const Duration(milliseconds: 250))));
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
    unawaited(KMotion.toPage(_heroPages, index, duration: KMotion.d(context, const Duration(milliseconds: 600))));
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
      heroImageSlot: _heroSlots.putIfAbsent(index, KImageSlot.new),
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => const ColoredBox(color: KColors.surface),
      errorWidget: (_, _, _) => const ColoredBox(color: KColors.surface),
    );
  }

  Widget? _heroWidget;
  List<Object?>? _heroInputs;

  /// The hero, rebuilt only when what it shows changes: the Discover screen
  /// rebuilds this page for every provider notification (a watch state after
  /// a pop, a refresh), and the hero's pages are the costliest widgets above
  /// the rows.
  Widget _cachedHero(BuildContext context) {
    final top10 = widget.top10;
    final inputs = <Object?>[
      kinoraTvHeroHeight(MediaQuery.sizeOf(context)),
      Localizations.localeOf(context),
      top10 != null && top10.visible,
      ...widget.onDeck,
      ...?top10?.items,
    ];
    final cached = _heroWidget;
    final old = _heroInputs;
    if (cached != null && old != null && old.length == inputs.length) {
      var same = true;
      for (var i = 0; i < inputs.length && same; i++) {
        same = identical(inputs[i], old[i]) || inputs[i] == old[i];
      }
      if (same) return cached;
    }
    _heroInputs = inputs;
    return _heroWidget = _buildHero(context);
  }

  Widget _buildHero(BuildContext context) {
    final items = widget.onDeck;
    final height = kinoraTvHeroHeight(MediaQuery.sizeOf(context));
    return Focus(
      focusNode: _heroNode,
      onKeyEvent: _onHeroKey,
      child: KTvHero(
        itemCount: items.length,
        height: height,
        controller: _heroPages,
        pageIndex: _heroIndex,
        progress: _heroProgress,
        artworkBuilder: _heroArtwork,
        onPageChanged: (index) {
          if (index < 0 || index >= items.length) return;
          _heroIndex.value = index;
          _heroAction.value = 0;
          _heroElapsed = Duration.zero;
          _heroProgress.value = 0;
        },
        pageBuilder: (context, index) {
          final item = items[index];
          return ListenableBuilder(
            listenable: _heroListenables,
            builder: (context, _) {
              final fresh = widget.resolveItem?.call(context, item) ?? item;
              final top10 = widget.top10;
              return KTvHeroPage(
                item: fresh,
                client: widget.clientFor(item),
                focused: _heroFocused.value,
                focusedAction: _heroAction.value,
                barFocused: KTvChrome.barFocused.value,
                rank: top10 != null && top10.visible ? KTvHomeInfo.rankIn(item, top10.items) : null,
                onPlay: () => widget.onPlay(item),
                onOpen: () => widget.onOpen(item),
              );
            },
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ rows ---

  /// Under a Continue Watching card: the gap, the title and the detail line.
  static const double _continueCaptionHeight = 76;

  /// Row builders in page order, with the focus target of each.
  List<(String, KTvFocusTarget, WidgetBuilder)> _rowSpecs() {
    final specs = <(String, KTvFocusTarget, WidgetBuilder)>[];
    _followRows.clear();
    final rowTop = _hasHero ? kTvFollowRowTop : KTv.rowScrollTop;
    void add(String id, WidgetBuilder builder, {bool follows = false}) {
      specs.add((id, _rowFocus(id), builder));
      if (follows) _followRows.add(id);
    }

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
          captionHeight: _continueCaptionHeight,
          scrollTop: rowTop,
          itemBuilder: (context, i) => KTvMediaCard(
            item: items[i],
            client: widget.clientFor(items[i]),
            index: i,
            width: KTv.rowWideW,
            height: KTv.rowWideH,
            wide: true,
            continueCaption: true,
            onFocused: _setFollow,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      }, follows: true);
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
          scrollTop: rowTop,
          itemBuilder: (context, i) => KTvTop10Item(
            item: items[i],
            client: widget.clientFor(items[i]),
            rank: i + 1,
            index: i,
            onFocused: _setFollow,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      }, follows: true);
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
            scrollTop: rowTop,
            clientFor: widget.clientFor,
            onFocused: _setFollow,
            onOpen: widget.onOpen,
            onExplore: widget.onExploreHub == null ? null : () => widget.onExploreHub!(hub),
          );
        }, follows: true);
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
          scrollTop: rowTop,
          itemBuilder: (context, i) => KTvMediaCard(
            item: items[i],
            client: widget.clientFor(items[i]),
            index: i,
            width: wide ? KTv.rowWideW : KTv.rowPosterW,
            height: wide ? KTv.rowWideH : KTv.rowPosterH,
            wide: wide,
            label: !wide,
            onFocused: _setFollow,
            onSelect: () => widget.onOpen(items[i]),
          ),
        );
      }, follows: true);
    }
    if (channelsAt == visibleHubs.length) addChannels();
    // Rows that left take their focus memory with them.
    final live = {for (final spec in specs) spec.$1};
    for (final id in _rows.keys.where((id) => !live.contains(id)).toList()) {
      _rows.remove(id)?.dispose();
    }
    return specs;
  }

  /// What the rows are drawn from. The page rebuilds for reasons the rows do
  /// not care about (the Discover screen notifies on every provider change,
  /// including the ones that follow a pop); while this stays equal the list
  /// does not rebuild a single row.
  List<Object?> _rowsSignature(
    List<(String, KTvFocusTarget, WidgetBuilder)> specs,
    int shown, {
    required double rowTop,
  }) {
    final top10 = widget.top10;
    return [
      shown,
      rowTop,
      widget.continueWatchingTitle,
      widget.onExploreHub == null,
      widget.featuredBuilder == null,
      widget.channelsBuilder == null,
      top10 != null && top10.visible,
      top10?.recent,
      for (final spec in specs) spec.$1,
      ...widget.onDeck,
      ...?top10?.items,
      for (final hub in widget.hubs) ...[hub, hub.items],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final specs = _rowSpecs();
    // Data lands: on the reduced tier the rows build a few at a time over the
    // next frames, never the whole page in one.
    final shown = revealCount(
      specs.length,
      initial: KTvPerf.initialRows,
      perFrame: KTvPerf.rowsPerFrame,
      enabled: KTvPerf.tight,
    );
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
    final scroll = CustomScrollView(
      controller: _scroll,
      scrollCacheExtent: KTvPerf.pageCacheExtent(),
      slivers: [
        SliverToBoxAdapter(child: _hasHero ? _cachedHero(context) : top),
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
            delegate: _RowsDelegate(
              signature: _rowsSignature(specs, shown, rowTop: _hasHero ? kTvFollowRowTop : KTv.rowScrollTop),
              (context, i) => RepaintBoundary(
                key: ValueKey(specs[i].$1),
                child: _RowTrack(
                  id: specs[i].$1,
                  onFocus: _onRowFocus,
                  child: Builder(builder: specs[i].$3),
                ),
              ),
              childCount: shown,
              findChildIndexCallback: (key) {
                final id = (key as ValueKey<String>).value;
                final index = specs.indexWhere((s) => s.$1 == id);
                return index < 0 || index >= shown ? null : index;
              },
            ),
          ),
        if (noData && specs.isNotEmpty) SliverToBoxAdapter(child: _buildEmpty(context)),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        _homeHasFocus = focused;
        _syncMode();
      },
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: KColors.bg)),
          // Under the page: the followed title's backdrop. The page is
          // transparent between its rows, so it shows through behind them.
          if (_hasHero) KTvFollowBackdrop(item: _follow, visible: _info, clientFor: widget.clientFor),
          Positioned.fill(
            child: KTvTopClip(amount: _info, child: scroll),
          ),
          if (_hasHero) KTvFollowHeader(item: _follow, visible: _info, clientFor: widget.clientFor),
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

/// Tracks whether the D-pad is in one row of the Home: the cards read it to
/// dim while their row is the active one ([KTvRowActive]), and the Home hears
/// it for rows that follow nothing (the featured trailers, the channels).
class _RowTrack extends StatefulWidget {
  const _RowTrack({required this.id, required this.onFocus, required this.child});

  final String id;
  final void Function(String id, bool focused) onFocus;
  final Widget child;

  @override
  State<_RowTrack> createState() => _RowTrackState();
}

class _RowTrackState extends State<_RowTrack> {
  final ValueNotifier<bool> _active = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        _active.value = focused;
        widget.onFocus(widget.id, focused);
      },
      child: KTvRowActive(active: _active, child: widget.child),
    );
  }
}

/// A row list that rebuilds its rows only when what they are drawn from
/// changes ([signature]); [SliverChildBuilderDelegate] otherwise rebuilds every
/// built row on each rebuild of its parent.
class _RowsDelegate extends SliverChildBuilderDelegate {
  _RowsDelegate(super.builder, {required this.signature, super.childCount, super.findChildIndexCallback});

  final List<Object?> signature;

  @override
  bool shouldRebuild(covariant _RowsDelegate oldDelegate) {
    final a = signature;
    final b = oldDelegate.signature;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (!identical(x, y) && x != y) return true;
    }
    return false;
  }
}
