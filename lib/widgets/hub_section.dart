import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../focus/dpad_navigator.dart';
import '../focus/dpad_select_long_press_controller.dart';
import '../focus/focus_theme.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/focus_navigation_intent.dart';
import '../focus/key_event_utils.dart';
import '../services/settings_service.dart';
import 'settings_builder.dart';
import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';
import '../theme/mono_tokens.dart';
import '../focus/locked_hub_controller.dart';
import '../media/media_hub.dart';
import '../media/library_query.dart';
import '../media/media_item.dart';
import '../mixins/mounted_set_state_mixin.dart';
import '../screens/hub_detail_screen.dart';
import '../utils/media_navigation_helper.dart';
import 'card_inflation_budget.dart';
import 'focus_builders.dart';
import 'media_card.dart';
import 'media_grid_delegate.dart';
import 'row_image_prefetch.dart';
import 'row_proximity.dart';
import 'skeleton_media_card.dart';
import 'sliver_child_memo.dart';
import '../utils/scroll_utils.dart';
import 'horizontal_scroll_with_arrows.dart';
import 'tv_browse_rail.dart';
import '../i18n/strings.g.dart';
import '../kinora/home/phone_layout.dart';
import '../kinora/desktop/geometry.dart';
import '../kinora/phone_layout.dart' show KTablet, kinoraTablet;
import '../kinora/motion.dart';
import '../kinora/tokens.dart';
import '../kinora/tv/tv_page_route.dart' show kinoraTvAwareRoute;

enum HubCardSizing {
  /// Larger cards optimized for top-level TV shelves.
  shelf,

  /// Grid-equivalent cards for shelves embedded in dense detail content.
  grid,
}

/// Shared hub section widget used in both discover and library screens
/// Displays a hub title with icon and a horizontal scrollable list of items
///
/// Uses a "locked" focus pattern where:
/// - A single Focus widget at the hub level intercepts ALL arrow keys
/// - Visual focus index is tracked in state (not Flutter's focus system)
/// - Children render focus visuals based on the passed index
/// - Focus never "escapes" to random elements
class HubSection extends StatefulWidget {
  final MediaHub hub;
  final HubFocusMemory focusMemory;
  final IconData icon;
  final void Function(MediaItem source)? onRefresh;
  final VoidCallback? onRemoveFromContinueWatching;
  final bool isInContinueWatching;
  final bool usesContinueWatchingAction;
  final bool showServerName;
  final Future<List<MediaItem>> Function()? loadMoreItems;

  /// Pages the "see all" grid as it is scrolled (see [HubDetailScreen.loadPage]).
  final Future<LibraryPage<MediaItem>> Function(int start, int size)? loadMorePage;

  /// Provider-reported result count shown alongside the existing hub title.
  final int? totalResults;

  /// Reports the current focused media item. Used by TV spotlight layouts.
  final ValueChanged<MediaItem>? onFocusedItemChanged;

  /// Overrides the default media navigation for an item.
  final ValueChanged<MediaItem>? onItemTap;

  /// Overrides the standard media context menu for an item.
  final ValueChanged<MediaItem>? onItemLongPress;

  /// Callback for vertical navigation (up/down). Return true if handled.
  final bool Function(bool isUp)? onVerticalNavigation;

  /// Called when the user presses BACK.
  /// Used to navigate focus back to the tab bar.
  final VoidCallback? onBack;

  /// Called when the user presses UP while at the topmost item (first hub).
  /// Used to navigate focus to the tab bar.
  final VoidCallback? onNavigateUp;

  /// Called when the user presses LEFT while at the leftmost item (index 0).
  /// Used to navigate focus to the sidebar.
  final VoidCallback? onNavigateToSidebar;

  /// When true, removes internal horizontal padding (header + list).
  /// Use when the parent already provides edge spacing (e.g. inside Padding(16)).
  final bool inset;

  /// Controls whether cards follow top-level shelf or grid geometry.
  final HubCardSizing cardSizing;

  /// Overrides the global episode artwork mode for this hub.
  final EpisodePosterMode? episodePosterModeOverride;

  /// Vertical viewport alignment when this hub is focused.
  final double focusScrollAlignment;

  const HubSection({
    super.key,
    required this.hub,
    required this.focusMemory,
    required this.icon,
    this.onRefresh,
    this.onRemoveFromContinueWatching,
    this.isInContinueWatching = false,
    bool? usesContinueWatchingAction,
    this.showServerName = false,
    this.loadMoreItems,
    this.loadMorePage,
    this.totalResults,
    this.onFocusedItemChanged,
    this.onItemTap,
    this.onItemLongPress,
    this.onVerticalNavigation,
    this.onBack,
    this.onNavigateUp,
    this.onNavigateToSidebar,
    this.inset = false,
    this.cardSizing = HubCardSizing.shelf,
    this.episodePosterModeOverride,
    this.focusScrollAlignment = 0.3,
  }) : usesContinueWatchingAction = usesContinueWatchingAction ?? isInContinueWatching;

  @override
  State<HubSection> createState() => HubSectionState();
}

class HubSectionState extends State<HubSection>
    with MountedSetStateMixin, SkeletonUpgradeScheduler, SingleTickerProviderStateMixin {
  late FocusNode _hubFocusNode;
  final _HubRowScrollController _scrollController = _HubRowScrollController();

  /// The row's place relative to the viewport, when the screen says (see
  /// [SliverProximityRow]); null wherever rows are built lazily anyway.
  RowProximity? _proximity;

  /// Whether the cards are in the tree. A row told it is far from the
  /// viewport keeps its title and its height but leaves the cards out until
  /// it comes near or the screen has a frame to spare (see [BudgetedRow]);
  /// from then on they stay, unless the row is handed new items while it is
  /// far away again — building cards nobody can see is what made a Home
  /// refresh cost a hundred cards in one frame.
  bool _cardsBuilt = false;

  /// Bumped when the cards are taken out again.
  int _cardsGeneration = 0;

  /// Bumped when the row's slots are no longer the items they were. Until
  /// then a card handed new data for its item stays on screen until the new
  /// one is built; across it the old card would share its item's keys with
  /// the card now in that item's new slot.
  int _slotGeneration = 0;

  /// Current visual focus index (not tied to Flutter's focus system)
  int _focusedIndex = 0;

  /// Media item visual focus was on when it left the hub with no replacement
  /// yet; the next refresh still follows it (see [followFocus]). Cleared once
  /// the user moves or acts on the selection.
  MediaItem? _displacedFocusItem;

  /// Reuses card widgets across rebuilds (parent setStates, focus moves) so
  /// only changed indices rebuild instead of every realized card in the row.
  final SliverChildMemo<MediaItem> _cardMemo = SliverChildMemo<MediaItem>();

  double _itemExtent = 0;

  /// Decode-only look-ahead for the cards off the row's trailing edge (touch
  /// rows build no off-screen card; see the row's `scrollCacheExtent`).
  final RowImagePrefetcher _prefetch = RowImagePrefetcher();
  ImageProvider? Function(BuildContext context, int index)? _prefetchProviderFor;
  Object? _prefetchSig;
  bool _prefetchWarmed = false;
  ValueNotifier<bool>? _verticalScrolling;

  /// Distance between the leading edges of two neighbouring cards, as laid out.
  double _cardPitch = 0;
  double _leadingPaddingFor(bool isTv, {bool phone = false}) => widget.inset
      ? 0.0
      : isTv
      ? TvLayoutConstants.shelfHorizontalInset
      : phone
      ? KSpace.screenH + _sidebarInset
      : 12.0;

  /// Kinora desktop: how far the glass sidebar covers the page's start edge
  /// (0 elsewhere); rows start after it and scroll under it.
  double _sidebarInset = 0;

  /// Kinora phone layout (cached per build; read by scroll helpers).
  bool _phone = false;
  double get _leadingPadding => _leadingPaddingFor(PlatformDetector.isTV(), phone: _phone);
  String get _focusMemoryKey {
    final serverId = widget.hub.serverId;
    return serverId == null ? widget.hub.id : '$serverId:${widget.hub.id}';
  }

  // Per-step scroll glide; platform-specific, see
  // FocusTheme.navigationScrollDuration. Successive steps retarget the
  // animation so a drag chains into one continuous glide.
  static Duration get _navigationScrollDuration => FocusTheme.navigationScrollDuration();
  final _selectLongPress = DpadSelectLongPressController();

  @override
  void initState() {
    super.initState();
    _hubFocusNode = LockedFocusRowNode(debugLabel: 'hub_${widget.hub.id}', focusedItemRect: _focusedItemRect);
    _hubFocusNode.addListener(_onFocusChange);
    _scrollController.addListener(_onRowScroll);
  }

  /// Total item count including the optional "View All" card
  int get _totalItemCount => widget.hub.items.length + (widget.hub.more ? 1 : 0);

  @override
  void didUpdateWidget(HubSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hub.id != oldWidget.hub.id) {
      _itemKeys.clear();
      _mediaCardKeys.clear();
      _displacedFocusItem = null;
      _reorderController?.stop();
      _reorder.stop();
      _slotGeneration++;
      _dropCardsIfFar();
    } else if (!identical(widget.hub.items, oldWidget.hub.items)) {
      _dropCardsIfFar();
      final before = _slotIdsOf(oldWidget.hub.items);
      final after = _slotIdsOf(widget.hub.items);
      if (!listEquals(before, after)) _slotGeneration++;
      _slideReorderedCards(before, after);
      final live = after.toSet()..add(_moreSlotId);
      _itemKeys.removeWhere((id, _) => !live.contains(id));
      _mediaCardKeys.removeWhere((id, _) => !live.contains(id));
    }

    if (widget.hub.id == oldWidget.hub.id) {
      _followFocusedItem(oldWidget.hub.items);
    }

    if (widget.hub.items.length != oldWidget.hub.items.length || widget.hub.more != oldWidget.hub.more) {
      final maxIndex = _totalItemCount == 0 ? 0 : _totalItemCount - 1;
      if (_focusedIndex > maxIndex) {
        _focusedIndex = maxIndex;
      }
    }
  }

  /// Whether the screen says this row is nowhere near the viewport (and it
  /// has no focus).
  bool _isFar() => !(_proximity?.near ?? true) && !_hubFocusNode.hasFocus;

  /// Whether the screen says none of this row is in the viewport.
  bool _isOffscreen() => !(_proximity?.visible ?? true) && !_hubFocusNode.hasFocus;

  /// New items for a row nobody can see: its cards go, and come back (at the
  /// offset the row was scrolled to) when the row nears the viewport or the
  /// screen is at rest.
  void _dropCardsIfFar() {
    final proximity = _proximity;
    if (!_cardsBuilt || proximity == null || proximity.near || _hubFocusNode.hasFocus) return;
    if (_scrollController.hasClients) _scrollController.resumeAt = _scrollController.offset;
    _cardsBuilt = false;
    _cardsGeneration++;
    _cardMemo.clear();
  }

  /// Keep visual focus on the media it was on when the hub's items reorder
  /// underneath it — a Continue Watching refresh after playback moves the
  /// just-played item to the front (#1987). The exact item wins; an episode
  /// that left the row follows its series' replacement entry (next episode),
  /// even when that entry lands a refresh later (#2814). When neither is
  /// present the positional clamp above applies unchanged.
  void _followFocusedItem(List<MediaItem> oldItems) {
    if (identical(oldItems, widget.hub.items)) return;
    final focused = _focusedIndex >= 0 && _focusedIndex < oldItems.length ? oldItems[_focusedIndex] : null;
    final followed = followFocus(widget.hub.items, focused: focused, displaced: _displacedFocusItem);
    _displacedFocusItem = followed.displaced;
    final followedIndex = followed.index;
    if (followedIndex == -1 || followedIndex == _focusedIndex) return;
    _focusedIndex = followedIndex;
    widget.focusMemory.remapForHub(_focusMemoryKey, followedIndex);
    if (_hubFocusNode.hasFocus) {
      // didUpdateWidget runs during the build phase; notifying listeners or
      // jumping scroll positions here could setState mid-build upstream.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _focusedIndex != followedIndex || !_hubFocusNode.hasFocus) return;
        _notifyFocusedItemChanged();
        _scrollToIndex(followedIndex, animate: false);
      });
    }
  }

  @override
  void dispose() {
    _selectLongPress.dispose();
    _reorderController?.dispose();
    _reorder.dispose();
    _hubFocusNode.removeListener(_onFocusChange);
    _hubFocusNode.dispose();
    _verticalScrolling?.removeListener(_onVerticalScrollIdle);
    _scrollController.removeListener(_onRowScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Warms the posters just past the visible cards in the scroll direction.
  /// Per scroll tick this is one division and a compare; it only does work
  /// when the visible window moved to other indices.
  void _onRowScroll() {
    final providerFor = _prefetchProviderFor;
    if (providerFor == null || _cardPitch <= 0 || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!position.hasPixels || !position.hasViewportDimension) return;
    final pixels = position.pixels;
    _prefetch.onScroll(
      context,
      pixels: pixels,
      firstVisible: math.max(0, (pixels / _cardPitch).floor()),
      lastVisible: math.max(0, ((pixels + position.viewportDimension) / _cardPitch).floor()),
      itemCount: widget.hub.items.length,
      providerFor: providerFor,
    );
  }

  /// First look-ahead for a row that just got its cards: the ones past its
  /// first screenful, once the Home's vertical scroll is at rest.
  void _scheduleInitialPrefetch() {
    if (_prefetchWarmed || _prefetchProviderFor == null) return;
    _prefetchWarmed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmInitialPrefetch());
  }

  void _warmInitialPrefetch() {
    final providerFor = _prefetchProviderFor;
    if (!mounted || providerFor == null || _cardPitch <= 0) return;
    final vertical = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (vertical != null && vertical.value) {
      if (_verticalScrolling == null) {
        _verticalScrolling = vertical;
        vertical.addListener(_onVerticalScrollIdle);
      }
      return;
    }
    final width = context.size?.width ?? MediaQuery.sizeOf(context).width;
    final scroll = _scrollController;
    final pixels = scroll.hasClients && scroll.position.hasPixels ? scroll.position.pixels : 0.0;
    _prefetch.warmInitial(
      context,
      firstVisible: math.max(0, (pixels / _cardPitch).floor()),
      lastVisible: math.max(0, ((pixels + width) / _cardPitch).floor()),
      itemCount: widget.hub.items.length,
      providerFor: providerFor,
    );
  }

  void _onVerticalScrollIdle() {
    final notifier = _verticalScrolling;
    if (notifier == null || notifier.value) return;
    notifier.removeListener(_onVerticalScrollIdle);
    _verticalScrolling = null;
    _warmInitialPrefetch();
  }

  void _onFocusChange() {
    // Reset long press state when focus is lost
    if (!_hubFocusNode.hasFocus) {
      _selectLongPress.reset();
    } else {
      _notifyFocusedItemChanged();
    }
    // ignore: no-empty-block - setState triggers rebuild to update focus styling
    setStateIfMounted(() {});
  }

  /// Request focus on this hub at a specific item index
  void requestFocusAt(int index) {
    if (_totalItemCount == 0) return;

    final clamped = index.clamp(0, _totalItemCount - 1).toInt();
    _focusedIndex = clamped;
    _displacedFocusItem = null;
    // Remember this position for this specific hub
    widget.focusMemory.setForHub(_focusMemoryKey, clamped);
    _notifyFocusedItemChanged();
    _scrollToIndex(clamped);
    _hubFocusNode.requestFocus();
    // ignore: no-empty-block - setState triggers rebuild to update focus styling
    setStateIfMounted(() {});

    _scrollHubIntoView();
  }

  /// Request focus using the stored memory for this hub
  void requestFocusFromMemory() {
    final index = widget.focusMemory.getForHub(_focusMemoryKey, _totalItemCount);
    requestFocusAt(index);
  }

  /// Scroll this hub into view in the parent scroll view
  void _scrollHubIntoView() {
    // Programmatic focus in touch/pointer mode (e.g. a tab switch handing focus
    // to the first hub) must not scroll the page; only keyboard/D-pad focus
    // scrolls, mirroring FocusableWrapper.autoScroll.
    if (InputModeTracker.currentMode != InputMode.keyboard) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: widget.focusScrollAlignment,
        duration: _navigationScrollDuration,
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Get the number of items in this hub
  int get itemCount => _totalItemCount;

  /// Scroll to center the item at the given index
  void _scrollToIndex(int index, {bool animate = true}) {
    scrollListToIndex(
      _scrollController,
      index,
      itemExtent: _itemExtent,
      leadingPadding: _leadingPadding,
      animate: animate,
      duration: _navigationScrollDuration,
      curve: Curves.easeOutCubic,
    );
    if (index >= 0 && index < _totalItemCount) {
      scrollKeyedChildToHorizontalCenter(
        _scrollController,
        _itemKeyFor(index),
        animate: animate,
        isCurrent: () => _focusedIndex == index && index < _totalItemCount,
        duration: _navigationScrollDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Handle ALL key events at the hub level
  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;

    final selectResult = _selectLongPress.handleKeyEvent(
      event,
      isOwnerActive: () => mounted,
      onShortPress: _activateCurrentItem,
      onLongPress: _showContextMenuForCurrentItem,
    );
    if (selectResult != KeyEventResult.ignored) return selectResult;

    if (widget.onBack != null) {
      final backResult = handleBackKeyAction(event, widget.onBack!);
      if (backResult != KeyEventResult.ignored) {
        return backResult;
      }
    }

    if (!event.isActionable) {
      return KeyEventResult.ignored;
    }

    final totalCount = _totalItemCount;
    if (totalCount == 0) return KeyEventResult.ignored;

    // Left: move to previous item, or navigate to sidebar at left edge
    if (key.isLeftKey) {
      if (_focusedIndex > 0) {
        setState(() {
          _focusedIndex--;
          _displacedFocusItem = null;
        });
        widget.focusMemory.setForHub(_focusMemoryKey, _focusedIndex);
        _notifyFocusedItemChanged();
        _scrollToIndex(_focusedIndex);
      } else if (widget.onNavigateToSidebar != null) {
        // At leftmost item: navigate to sidebar
        widget.onNavigateToSidebar!();
      }
      // Always consume to prevent focus escape
      return KeyEventResult.handled;
    }

    // Right: move to next item, ALWAYS consume to prevent escape
    if (key.isRightKey) {
      if (_focusedIndex < totalCount - 1) {
        setState(() {
          _focusedIndex++;
          _displacedFocusItem = null;
        });
        widget.focusMemory.setForHub(_focusMemoryKey, _focusedIndex);
        _notifyFocusedItemChanged();
        _scrollToIndex(_focusedIndex);
      }
      return KeyEventResult.handled;
    }

    // Up/Down: delegate to parent for vertical hub navigation, ALWAYS consume
    if (key.isUpKey) {
      final handled = widget.onVerticalNavigation?.call(true) ?? false;
      // If not handled (at top boundary) and we have onNavigateUp, call it
      if (!handled && widget.onNavigateUp != null) {
        widget.onNavigateUp!();
      }
      return KeyEventResult.handled;
    }
    if (key.isDownKey) {
      widget.onVerticalNavigation?.call(false);
      return KeyEventResult.handled;
    }

    // Context menu key: show context menu
    if (key.isContextMenuKey) {
      _showContextMenuForCurrentItem();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  /// Keys of the row's cards, by the *item* a slot shows (its `globalKey`),
  /// not by its position. When the row's items are reordered (Continue
  /// Watching moves what was just watched to the front) each card's element
  /// then moves with its item. Keyed by position, the elements stayed where
  /// they were and were handed other items: whatever a card held for its item
  /// (it is hidden while its detail page flies, see `KHeroSource`) ended up
  /// on another item's card.
  final Map<String, GlobalKey> _itemKeys = {};
  final Map<String, GlobalKey<MediaCardState>> _mediaCardKeys = {};

  static const String _moreSlotId = '\u0000more';

  List<MediaItem>? _slotIdsItems;
  List<String> _slotIdsCache = const [];

  /// One id per slot: the item's `globalKey`, with a suffix on repeats so two
  /// slots never share a GlobalKey.
  List<String> _slotIdsOf(List<MediaItem> items) {
    if (identical(items, _slotIdsItems)) return _slotIdsCache;
    final seen = <String, int>{};
    final ids = <String>[];
    for (final item in items) {
      final id = item.globalKey;
      final n = seen.update(id, (n) => n + 1, ifAbsent: () => 0);
      ids.add(n == 0 ? id : '$id\u0000$n');
    }
    // Only the current list is cached (the old one is asked for once, when
    // the row is handed new items).
    if (identical(items, widget.hub.items)) {
      _slotIdsItems = items;
      _slotIdsCache = ids;
    }
    return ids;
  }

  String? _slotId(int index) {
    if (index < 0) return null;
    final ids = _slotIdsOf(widget.hub.items);
    if (index < ids.length) return ids[index];
    return index == ids.length ? _moreSlotId : null;
  }

  GlobalKey _itemKeyFor(int index) {
    return _itemKeys.putIfAbsent(_slotId(index) ?? '\u0000$index', () => GlobalKey());
  }

  MediaCardState? _mediaCardStateAt(int index) => _mediaCardKeys[_slotId(index)]?.currentState;

  /// Slides the cards of a reordered row from where they were to where they
  /// are now (touch only: on TV the focus follows the item instead).
  final _HubRowReorder _reorder = _HubRowReorder();
  AnimationController? _reorderController;

  void _slideReorderedCards(List<String> before, List<String> after) {
    if (PlatformDetector.isTV() || _cardPitch <= 0 || KMotion.reduced(context)) return;
    if (listEquals(before, after)) return;
    final was = <String, int>{for (var i = 0; i < before.length; i++) before[i]: i};
    final rtl = Directionality.maybeOf(context) == TextDirection.rtl;
    final from = <String, double>{};
    for (var i = 0; i < after.length; i++) {
      final old = was[after[i]];
      if (old == null || old == i) continue;
      // From wherever the card is right now, a slide still running included.
      from[after[i]] = (old - i) * _cardPitch * (rtl ? -1 : 1) + _reorder.offsetOf(after[i]);
    }
    if (from.isEmpty) return;
    var controller = _reorderController;
    if (controller == null) {
      final c = AnimationController.unbounded(vsync: this, debugLabel: 'HubSection.reorder');
      c.addListener(() => _reorder.progress = c.value);
      controller = _reorderController = c;
    }
    _reorder.start(from);
    final run = controller;
    run.value = 0;
    run.animateWith(SpringSimulation(KMotion.smooth, 0, 1, 0)).whenCompleteOrCancel(() {
      if (mounted && !run.isAnimating) _reorder.stop();
    });
  }

  /// Global rect of the selected card, pricing one swipe step by the card's
  /// geometry instead of the row-wide focus node's (see [LockedFocusRowNode]).
  Rect? _focusedItemRect() {
    final context = _itemKeys[_slotId(_focusedIndex)]?.currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  GlobalKey<MediaCardState> _getMediaCardKey(int index) {
    return _mediaCardKeys.putIfAbsent(_slotId(index) ?? '\u0000$index', () => GlobalKey<MediaCardState>());
  }

  void _notifyFocusedItemChanged() {
    if (_focusedIndex < 0 || _focusedIndex >= widget.hub.items.length) return;
    widget.onFocusedItemChanged?.call(widget.hub.items[_focusedIndex]);
  }

  void _activateCurrentItem() {
    _displacedFocusItem = null;
    if (_focusedIndex == widget.hub.items.length && widget.hub.more) {
      _navigateToHubDetail(context);
      return;
    }
    if (_focusedIndex >= widget.hub.items.length) return;
    final item = widget.hub.items[_focusedIndex];
    if (widget.onItemTap case final onItemTap?) {
      onItemTap(item);
      return;
    }
    _navigateToItem(item);
  }

  void _showContextMenuForCurrentItem() {
    _displacedFocusItem = null;
    // No context menu for the "View All" card
    if (_focusedIndex >= widget.hub.items.length) return;
    final item = widget.hub.items[_focusedIndex];
    if (widget.onItemLongPress case final onItemLongPress?) {
      onItemLongPress(item);
      return;
    }
    _mediaCardStateAt(_focusedIndex)?.showContextMenu();
  }

  Future<void> _navigateToItem(MediaItem item) async {
    await navigateToMediaItem(
      context,
      item,
      onRefresh: widget.onRefresh,
      playDirectly: widget.usesContinueWatchingAction,
    );
  }

  void _navigateToHubDetail(BuildContext context) {
    Navigator.push(
      context,
      kinoraTvAwareRoute(
        builder: (context) => HubDetailScreen(
          hub: widget.hub,
          loadItems: widget.loadMoreItems,
          loadPage: widget.loadMorePage,
          isInContinueWatching: widget.isInContinueWatching,
          usesContinueWatchingAction: widget.usesContinueWatchingAction,
          onRemoveFromContinueWatching: widget.onRemoveFromContinueWatching,
        ),
      ),
    );
  }

  /// TV shelf cards share [TvBrowseRailLayout.cardWidthFor] so the two
  /// remaining HubSection-on-TV surfaces (live TV "What's On", catalog item
  /// related rows) match the rails every neighboring TV screen renders —
  /// including the rail's own wide-card target instead of a local multiplier.
  double _getTvCardWidth(
    BuildContext context,
    double availableWidth,
    int density,
    double leadingPadding,
    bool useWideLayout,
    double gridGap,
  ) {
    return TvBrowseRailLayout.cardWidthFor(
      availableWidth: availableWidth,
      density: density,
      useWideLayout: useWideLayout,
      scale: TvLayoutConstants.scaleOf(context),
      horizontalPadding: leadingPadding * 2,
      itemGap: gridGap,
    );
  }

  /// Kinora phone header: bold section title (KText.section) with a soft
  /// chevron that opens the hub, and the server / count as a quiet subtitle.
  Widget _buildKinoraHeader(BuildContext context) {
    final subtitle = [
      if (widget.totalResults case final totalResults?) t.explore.totalResults(n: totalResults),
      if (widget.showServerName && widget.hub.serverName != null) widget.hub.serverName!,
    ].join(' · ');
    final canOpen = widget.hub.items.isNotEmpty;
    final horizontal = widget.inset ? 0.0 : KSpace.screenH;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal + (widget.inset ? 0 : kinoraSidebarInset(context)), 4, horizontal, 10),
      child: ExcludeFocus(
        child: Semantics(
          header: true,
          button: canOpen,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canOpen ? () => _navigateToHubDetail(context) : null,
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Row(
                  mainAxisSize: .min,
                  children: [
                    Flexible(
                      child: Text(widget.hub.title, style: KText.section, overflow: .ellipsis, maxLines: 1),
                    ),
                    if (canOpen) ...[
                      const SizedBox(width: 3),
                      const AppIcon(
                        Symbols.chevron_right_rounded,
                        fill: 1,
                        weight: 700,
                        size: 22,
                        color: KColors.textTertiary,
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: KText.callout.copyWith(color: KColors.textTertiary), maxLines: 1),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasFocus = _hubFocusNode.hasFocus;
    final isKeyboardMode = InputModeTracker.isKeyboardMode(context);
    final isTv = PlatformDetector.isTV();
    final phone = !isTv && useKinoraPhoneLayout(context);
    _phone = phone;
    _sidebarInset = phone ? kinoraSidebarInset(context) : 0;
    final leadingPadding = _leadingPaddingFor(isTv, phone: phone);
    final titleStyle = Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontSize: isTv ? 26 : null, fontWeight: isTv ? FontWeight.w700 : null);

    return Padding(
      padding: .only(
        bottom: isTv && !widget.inset && widget.cardSizing == HubCardSizing.shelf
            ? TvLayoutConstants.shelfVerticalGap
            : 0,
      ),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          // Hub header (NOT focusable - titles should not be focusable)
          if (phone)
            _buildKinoraHeader(context)
          else
            Padding(
              padding: widget.inset
                  ? EdgeInsets.symmetric(vertical: isTv ? 6 : 2)
                  : EdgeInsets.fromLTRB(leadingPadding - 4, isTv ? 6 : 2, 8, isTv ? 8 : 2),
              child: ExcludeFocus(
                child: InkWell(
                  mouseCursor: widget.hub.more ? SystemMouseCursors.click : MouseCursor.defer,
                  onTap: widget.hub.more ? () => _navigateToHubDetail(context) : null,
                  borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                  child: Padding(
                    padding: widget.inset
                        ? const EdgeInsets.symmetric(vertical: 2)
                        : const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        AppIcon(widget.icon, fill: 1, size: isTv ? 28 : null),
                        SizedBox(width: isTv ? 12 : 8),
                        Flexible(
                          child: Text(widget.hub.title, style: titleStyle, overflow: .ellipsis, maxLines: 1),
                        ),
                        if (widget.totalResults case final totalResults?) ...[
                          SizedBox(width: isTv ? 12 : 8),
                          Text(
                            t.explore.totalResults(n: totalResults),
                            maxLines: 1,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.62),
                              fontSize: isTv ? 17 : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (widget.showServerName && widget.hub.serverName != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            '•',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            widget.hub.serverName!,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                        if (widget.hub.more && !isKeyboardMode) ...[
                          const SizedBox(width: 4),
                          AppIcon(Symbols.chevron_right_rounded, fill: 1, size: isTv ? 26 : 20),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

          if (widget.hub.items.isNotEmpty)
            Focus(
              focusNode: _hubFocusNode,
              onKeyEvent: _handleKeyEvent,
              child: SettingsBuilder(
                prefs: const [
                  SettingsService.libraryDensity,
                  SettingsService.episodePosterMode,
                  SettingsService.gridSpacing,
                ],
                builder: (context) => LayoutBuilder(
                  builder: (context, constraints) {
                    final svc = SettingsService.instanceOrNull;
                    if (svc == null) return const SizedBox.shrink();
                    final density = svc.read(SettingsService.libraryDensity);
                    final EpisodePosterMode episodePosterMode =
                        widget.episodePosterModeOverride ?? svc.read(SettingsService.episodePosterMode);

                    final hasEpisodes = widget.hub.items.any((item) => item.usesWideAspectRatio(episodePosterMode));
                    final hasNonEpisodes = widget.hub.items.any((item) => !item.usesWideAspectRatio(episodePosterMode));

                    final isMixedHub = hasEpisodes && hasNonEpisodes;

                    // 16:9 when every item is wide (episode thumbnails, clips,
                    // home videos), or for mixed hubs in episode-thumbnail
                    // mode. Clip-only hubs stay wide in the poster modes —
                    // same gate as TvBrowseRail — since episodes already fold
                    // the mode into usesWideAspectRatio (#2036).
                    // Kinora phone: Continue Watching is always a landscape
                    // row (episode stills, movie/show backdrops), as in the
                    // Apple TV app's "Up Next".
                    final kinoraWideRow = phone && widget.isInContinueWatching;
                    final useWideLayout =
                        kinoraWideRow ||
                        (hasEpisodes && (!hasNonEpisodes || episodePosterMode == EpisodePosterMode.episodeThumbnail));

                    // Music hubs render square album/artist artwork
                    final isSquareHub =
                        widget.hub.items.isNotEmpty &&
                        widget.hub.items.every((item) => item.cardShape(episodePosterMode) == CardShape.square);

                    // A hub row is one row of the grid: cells pack with the
                    // same gutter the grid uses, so a row and the "see all"
                    // grid behind it render the same card at equal width.
                    final gridGap = phone ? KSpace.rowGap - 6 : svc.read(SettingsService.gridSpacing).gridGap;
                    final cardWidth = phone
                        ? kinoraHubCardWidth(constraints.maxWidth, wide: useWideLayout, tablet: kinoraTablet(context))
                        : isTv && widget.cardSizing == HubCardSizing.shelf
                        ? _getTvCardWidth(
                            context,
                            constraints.maxWidth,
                            density,
                            leadingPadding,
                            useWideLayout,
                            gridGap,
                          )
                        : MediaGridDelegate.cellWidth(
                            context: context,
                            availableWidth: constraints.maxWidth,
                            density: density,
                            useWideAspectRatio: useWideLayout,
                          );
                    final posterWidth = cardWidth - 6; // 3px padding on each side
                    final posterHeight = kinoraWideRow
                        ? posterWidth *
                              (168 / 244) // canvas: taller, captions inside
                        : useWideLayout
                        ? posterWidth *
                              (9 / 16) // 16:9 for wide layout
                        : isSquareHub
                        ? posterWidth // 1:1 for music artwork
                        : posterWidth * 1.5; // 2:3 for poster layout

                    // Rendered gap between neighbouring cards. The row has
                    // always carried 4px (2px each side) on top of the card's
                    // own 3px padding, so Tight stays byte-identical and the
                    // wider settings render exactly the grid gutter (#2226).
                    final cardGap = phone ? gridGap : math.max(4.0, gridGap);
                    final cardPadding = widget.inset
                        ? EdgeInsets.only(right: cardGap)
                        : EdgeInsets.symmetric(horizontal: cardGap / 2);

                    final containerHeight = posterHeight + (isTv ? 48 : (kinoraWideRow ? 6 : 33));
                    final focusBorderWidth = FocusTheme.focusBorderWidth;
                    final focusExtra = focusBorderWidth * 2; // border on both sides
                    _itemExtent = cardWidth + focusExtra + cardGap;
                    _cardPitch = cardWidth + cardPadding.horizontal;

                    // Everything the card closures capture; a change flushes
                    // the memo so cached cards can't carry stale geometry.
                    final cardEpoch = (
                      cardWidth,
                      cardGap,
                      posterHeight,
                      useWideLayout,
                      isMixedHub,
                      episodePosterMode,
                      isKeyboardMode,
                      widget.inset,
                      widget.isInContinueWatching,
                      widget.usesContinueWatchingAction,
                      phone,
                    );

                    final proximity = _proximity = RowProximityScope.maybeOf(context);
                    if (proximity == null || proximity.near || hasFocus) _cardsBuilt = true;

                    if (isTv) {
                      _prefetchProviderFor = null;
                    } else {
                      final prefetchSig = (
                        widget.hub.items,
                        posterWidth,
                        posterHeight,
                        isMixedHub,
                        kinoraWideRow,
                        episodePosterMode,
                      );
                      if (prefetchSig != _prefetchSig) {
                        _prefetchSig = prefetchSig;
                        _prefetch.reset();
                        _prefetchWarmed = false;
                      }
                      _prefetchProviderFor = (ctx, index) => mediaCardPosterProvider(
                        ctx,
                        widget.hub.items[index],
                        posterWidth: posterWidth,
                        posterHeight: posterHeight,
                        mixedHubContext: isMixedHub || kinoraWideRow,
                        episodePosterModeOverride: kinoraWideRow
                            ? EpisodePosterMode.episodeThumbnail
                            : episodePosterMode,
                      );
                      if (_cardsBuilt) _scheduleInitialPrefetch();
                    }
                    final rowHeight = containerHeight + focusExtra + (isTv ? 12 : 4); // extra for scale + border

                    return SizedBox(
                      height: rowHeight,
                      child: BudgetedRow(
                        show: _cardsBuilt,
                        generation: _cardsGeneration,
                        onAdmitted: () {
                          _cardsBuilt = true;
                          _scheduleInitialPrefetch();
                        },
                        builder: (context) => HorizontalScrollWithArrows(
                          controller: _scrollController,
                          startInset: _sidebarInset,
                          // Vertical padding of the list (2) + half the artwork.
                          artworkCenter: isTv ? null : 2 + posterHeight / 2,
                          builder: (scrollController) => ListView.builder(
                            // Inert on media lists (no keep-alive clients): dropping the
                            // per-child wrappers shrinks build + semantics work per item.
                            addAutomaticKeepAlives: false,
                            addSemanticIndexes: false,
                            controller: scrollController,
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            // On touch, don't pre-inflate off-screen cards when a row
                            // enters the viewport — the default 250px realizes 2+ extra
                            // cards per side in the same frame, fattening the row-entry
                            // spike. Cards inflate as they scroll in instead (a few ms
                            // each). TV keeps the default: d-pad animateTo benefits from
                            // the prefetch and TV rows inflate via the focus path anyway.
                            scrollCacheExtent: isTv ? null : const ScrollCacheExtent.pixels(0),
                            // Every phone card is exactly one pitch wide (card + its
                            // padding; the "see all" tile of a different width exists
                            // only in keyboard mode), so the sliver skips measuring.
                            itemExtent: phone && !isKeyboardMode ? _cardPitch : null,
                            padding: widget.inset
                                ? EdgeInsets.symmetric(vertical: isTv ? 6 : 2)
                                : EdgeInsets.symmetric(
                                    horizontal: isTv
                                        ? leadingPadding
                                        : phone
                                        ? leadingPadding - cardGap / 2 - 3
                                        : 8,
                                    vertical: isTv ? 6 : 2,
                                  ),
                            itemCount: isKeyboardMode ? _totalItemCount : widget.hub.items.length,
                            itemBuilder: (context, index) {
                              final isItemFocused = hasFocus && index == _focusedIndex;

                              if (index == widget.hub.items.length) {
                                return Padding(
                                  key: _itemKeyFor(index),
                                  padding: cardPadding,
                                  child: FocusBuilders.buildLockedFocusWrapper(
                                    context: context,
                                    isFocused: isItemFocused,
                                    onTap: () {
                                      _onItemTapped(index);
                                      _navigateToHubDetail(context);
                                    },
                                    child: SizedBox(
                                      width: isTv ? 118 : 80,
                                      height: containerHeight - 10,
                                      child: Center(
                                        child: Column(
                                          mainAxisSize: .min,
                                          children: [
                                            AppIcon(
                                              Symbols.arrow_forward_rounded,
                                              size: isTv ? 42 : 32,
                                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              t.common.viewAll,
                                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                                fontSize: isTv ? 16 : null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final item = widget.hub.items[index];

                              // Budget fresh inflations while an enclosing
                              // scrollable is moving (rows enter on the parent's
                              // vertical scroll); skeletons upgrade a frame
                              // later.
                              return realizeBudgeted(
                                _cardMemo,
                                context,
                                index,
                                item,
                                epoch: cardEpoch,
                                // Focus moves only rebuild the two affected
                                // indices instead of the whole realized row.
                                salt: isItemFocused,
                                keyboardMode: isKeyboardMode,
                                far: _isFar,
                                offscreen: _isOffscreen,
                                farChanged: proximity,
                                swapEpoch: (cardEpoch, _slotGeneration),
                                skeleton: () => Padding(
                                  padding: cardPadding,
                                  child: SizedBox(width: cardWidth, child: const SkeletonMediaCard()),
                                ),
                                build: () => Padding(
                                  key: _itemKeyFor(index),
                                  padding: cardPadding,
                                  child: _HubReorderShift(
                                    reorder: _reorder,
                                    id: _slotId(index)!,
                                    child: FocusBuilders.buildLockedFocusWrapper(
                                      context: context,
                                      isFocused: isItemFocused,
                                      // Pointer/touch taps never reach these: MediaCard's own
                                      // tap region is deeper in the tree and always wins the
                                      // gesture arena. Passing null lets the wrapper collapse
                                      // to the bare card outside keyboard mode instead of
                                      // building a second dead gesture-detector stack per card.
                                      onTap: isKeyboardMode ? () => _onItemTapped(index) : null,
                                      onLongPress: isKeyboardMode
                                          ? () {
                                              _onItemTapped(index);
                                              _mediaCardStateAt(index)?.showContextMenu();
                                            }
                                          : null,
                                      delegateFocusBorder: true,
                                      child: MediaCard(
                                        key: _getMediaCardKey(index),
                                        item: item,
                                        width: cardWidth,
                                        height: posterHeight,
                                        onRefresh: widget.onRefresh,
                                        onRemoveFromContinueWatching: widget.onRemoveFromContinueWatching,
                                        onTap: widget.onItemTap == null
                                            ? null
                                            : () {
                                                _onItemTapped(index);
                                                widget.onItemTap!(item);
                                              },
                                        onLongPress: widget.onItemLongPress == null
                                            ? null
                                            : () {
                                                _onItemTapped(index);
                                                widget.onItemLongPress!(item);
                                              },
                                        viewModeOverride: ViewMode.grid,
                                        isInContinueWatching: widget.isInContinueWatching,
                                        usesContinueWatchingAction: widget.usesContinueWatchingAction,
                                        mixedHubContext: isMixedHub || kinoraWideRow,
                                        episodePosterModeOverride: kinoraWideRow
                                            ? EpisodePosterMode.episodeThumbnail
                                            : episodePosterMode,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            )
          else
            Padding(
              padding: widget.inset
                  ? const EdgeInsets.symmetric(vertical: 8)
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(t.messages.noItemsAvailable, style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }

  void _onItemTapped(int index) {
    if (_totalItemCount == 0) return;
    final clamped = index.clamp(0, _totalItemCount - 1).toInt();
    setState(() {
      _focusedIndex = clamped;
      _displacedFocusItem = null;
    });
    widget.focusMemory.setForHub(_focusMemoryKey, clamped);
    _notifyFocusedItemChanged();
    _scrollToIndex(clamped);
    _hubFocusNode.requestFocus();
  }
}

/// A row's scroll controller that can put a row built again where it was.
class _HubRowScrollController extends ScrollController {
  double resumeAt = 0;

  @override
  double get initialScrollOffset => resumeAt;
}

/// Where the cards of a reordered row are on their way to their new slots:
/// each card's distance (along the row) from where it now is laid out, going
/// to zero. Cards listen and repaint; nothing is rebuilt or laid out.
class _HubRowReorder extends ChangeNotifier {
  Map<String, double> _from = const {};
  double _progress = 1;

  bool get active => _from.isNotEmpty;

  double offsetOf(String id) {
    final from = _from[id];
    return from == null ? 0 : from * (1 - _progress);
  }

  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    if (_from.isNotEmpty) notifyListeners();
  }

  void start(Map<String, double> from) {
    _from = from;
    _progress = 0;
    notifyListeners();
  }

  void stop() {
    if (_from.isEmpty) return;
    _from = const {};
    _progress = 1;
    notifyListeners();
  }
}

/// Paints a hub card where [reorder] says it currently is. A paint offset
/// only (no layer, no layout), and it is part of the card's transform, so
/// whoever asks where the card is on screen gets where it is drawn.
class _HubReorderShift extends SingleChildRenderObjectWidget {
  const _HubReorderShift({required this.reorder, required this.id, super.child});

  final _HubRowReorder reorder;
  final String id;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHubReorderShift(reorder, id);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderHubReorderShift)
      ..reorder = reorder
      ..id = id;
  }
}

class _RenderHubReorderShift extends RenderProxyBox {
  _RenderHubReorderShift(this._reorder, this._id);

  _HubRowReorder _reorder;
  set reorder(_HubRowReorder value) {
    if (identical(value, _reorder)) return;
    if (attached) _reorder.removeListener(_changed);
    _reorder = value;
    if (attached) _reorder.addListener(_changed);
    _changed();
  }

  String _id;
  set id(String value) {
    if (value == _id) return;
    _id = value;
    _changed();
  }

  double _painted = 0;

  void _changed() {
    if (_reorder.offsetOf(_id) != _painted) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _reorder.addListener(_changed);
    _changed();
  }

  @override
  void detach() {
    _reorder.removeListener(_changed);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _painted = _reorder.offsetOf(_id);
    super.paint(context, _painted == 0 ? offset : offset.translate(_painted, 0));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final dx = _reorder.offsetOf(_id);
    if (dx != 0) transform.translateByDouble(dx, 0, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final dx = _reorder.offsetOf(_id);
    if (dx == 0) return super.hitTestChildren(result, position: position);
    return result.addWithPaintOffset(
      offset: Offset(dx, 0),
      position: position,
      hitTest: (result, position) => super.hitTestChildren(result, position: position),
    );
  }
}

/// Kinora phone card widths (the 6px of MediaCard's own padding included).
/// Posters: three across with the fourth peeking, as in the canvas (104pt
/// on a 390pt phone). Landscape: about two thirds of the screen (244pt).
///
/// [tablet]: the caps grow by [KTablet.cardScale] so rows keep their
/// proportion on a big screen (phones keep the exact values above).
@visibleForTesting
double kinoraHubCardWidth(double available, {required bool wide, bool tablet = false}) {
  final scale = tablet ? KTablet.cardScale : 1.0;
  if (wide) return (available * 0.64).clamp(200.0, 340.0 * scale) + 6;
  const visible = 3;
  const peek = 22.0;
  final poster = (available - KSpace.screenH - visible * KSpace.rowGap - peek) / visible;
  return poster.clamp(96.0, 150.0 * scale) + 6;
}
