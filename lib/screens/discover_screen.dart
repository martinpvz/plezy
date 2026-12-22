import 'dart:async';
import '../media/ids.dart';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:plezy/widgets/app_icon.dart';
import '../widgets/server_activities_button.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import '../focus/covered_route_focus_boundary.dart';
import '../focus/focusable_action_bar.dart';
import '../focus/hub_vertical_navigation.dart';
import '../focus/locked_hub_controller.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/key_event_utils.dart';

import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../media/media_hub.dart';
import '../utils/media_image_helper.dart';
import '../utils/content_utils.dart';
import '../widgets/cycling_media_backdrop.dart';
import '../widgets/hero_carousel_backdrop.dart';
import '../widgets/optimized_media_image.dart' show ClearLogoImage, blurArtwork;
import '../widgets/rasterized_gradient.dart';
import '../widgets/toolbar_scrim.dart';
import '../widgets/system_clock.dart';
import '../providers/discover_provider.dart';
import '../providers/multi_server_provider.dart';
import '../providers/watch_state_store.dart';
import '../widgets/card_inflation_budget.dart';
import '../widgets/hub_section.dart';
import '../widgets/row_proximity.dart';
import '../kinora/glass.dart';
import '../kinora/glyph_warmup.dart';
import '../kinora/phone_layout.dart';
import '../kinora/profile_entry.dart';
import '../kinora/channels/channel_widgets.dart';
import '../kinora/home/featured_collection.dart';
import '../kinora/home/featured_trailer_row.dart';
import '../kinora/home/home_header.dart';
import '../kinora/home/home_hero.dart';
import '../kinora/home/home_refresh.dart';
import '../kinora/route_cover.dart';
import '../kinora/route_status_probe.dart';
import '../kinora/home/phone_layout.dart';
import '../kinora/home/top10_row.dart';
import '../kinora/home/press_scale.dart';
import '../kinora/motion.dart';
import '../kinora/profile_menu_sheet.dart';
import '../kinora/shell/shell_menu.dart';
import '../kinora/splash/kinora_launch_reveal.dart';
import '../kinora/tokens.dart';
import '../widgets/app_menu.dart';
import '../widgets/overlay_sheet.dart';
import '../widgets/clickable_cursor.dart';
import '../widgets/loading_indicator_box.dart';
import '../widgets/profile_switching_overlay.dart';
import 'profile/profile_switch_screen.dart';
import 'profile/profile_teardown.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile.dart';
import '../profiles/profile_activation.dart';
import '../profiles/profile_avatar.dart';
import '../services/settings_service.dart';
import '../widgets/settings_builder.dart';
import '../widgets/fitting_title_text.dart';
import '../widgets/tv_browse_rail.dart';
import '../kinora/tv/home/tv_channels.dart';
import '../kinora/tv/home/tv_home.dart';
import '../kinora/tv/tv_layout.dart';
import '../kinora/tv/tv_perf.dart';
import '../kinora/tv/tv_tokens.dart';
import '../widgets/tv_spotlight_scaffold.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_visibility_aware.dart';
import '../i18n/strings.g.dart';
import '../utils/app_logger.dart';
import '../utils/dialogs.dart';
import '../utils/formatters.dart';
import '../utils/hub_icons.dart';
import '../utils/media_navigation_helper.dart';
import 'hub_detail_screen.dart';
import '../utils/provider_extensions.dart';
import '../utils/snackbar_helper.dart';
import '../utils/video_player_navigation.dart';
import '../utils/layout_constants.dart';
import '../utils/platform_detector.dart';
import '../utils/tone_mapped_logo_image.dart';
import '../theme/mono_tokens.dart';
import 'libraries/content_state_builder.dart';
import 'libraries/state_messages.dart';
import 'main_screen.dart';
import '../navigation/settings_shortcut.dart';
import '../watch_together/watch_together.dart';
import '../providers/companion_remote_provider.dart';
import '../widgets/companion_remote/remote_session_dialog.dart';
import 'companion_remote/mobile_remote_screen.dart';
import '../kinora/loader.dart';
import '../kinora/tv/tv_page_route.dart' show kinoraTvAwareRoute;

/// Everything Home's build reads from [DiscoverProvider]: Continue Watching,
/// the hubs, "has more", the two loading flags and the error.
typedef _DiscoverRender = (List<MediaItem>, List<MediaHub>, bool, bool, bool, String?);

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, TabVisibilityAware, FocusableTab, WidgetsBindingObserver {
  /// Kinora phone heroes advance every 7s; other layouts keep Plezy's 8s.
  Duration get _heroAutoScrollDuration => _phoneLayout ? const Duration(seconds: 7) : const Duration(seconds: 8);

  /// Whether the last build used the Kinora phone layout.
  bool _phoneLayout = false;

  /// Whether the last build used the Kinora TV Home ([kinoraTvLayout]).
  bool _kinoraTv = false;
  final _tvHomeKey = GlobalKey<KinoraTvHomeState>();

  /// A finger is on the phone hero: hold the auto-advance until it lifts.
  bool _heroTouching = false;
  static const Duration _indicatorUpdateInterval = Duration(milliseconds: 200);

  /// Data + refresh policy live in [DiscoverProvider]; this state keeps only
  /// UI concerns (hero carousel, focus, spotlight). The proxy getters keep
  /// the build code reading naturally.
  late final DiscoverProvider _discover;
  int _seenLoadGeneration = 0;

  List<MediaItem> get _onDeck => _held?.$1 ?? _discover.onDeck;
  List<MediaHub> get _hubs => _held?.$2 ?? _discover.hubs;
  bool get _hasMoreContinueWatching => _held?.$3 ?? _discover.hasMoreContinueWatching;
  bool get _isLoading => _held?.$4 ?? _discover.isLoading;
  bool get _areHubsLoading => _held?.$5 ?? _discover.areHubsLoading;
  String? get _shownError => _held != null ? _held!.$6 : _discover.errorMessage;
  String? get _errorMessage => _shownError == null ? null : t.errors.unableToLoad(context: t.discover.title);

  /// Phone Home keeps the rows it has while a refresh is in flight and swaps
  /// them when the answer lands. A pass marks the provider as loading from
  /// its first notify; taking that at its word unmounted every row for the
  /// spinner and, one answer later, built all of them again from nothing —
  /// in the middle of the refresh control's own retraction.
  bool get _showLoading => _isLoading && !(_phoneLayout && (_onDeck.isNotEmpty || _hubs.isNotEmpty));

  /// The phone only shows hub placeholders where there are no hubs yet.
  bool get _showHubsLoading => _phoneLayout ? _areHubsLoading && _hubs.isEmpty : _areHubsLoading;

  /// Phone Home keeps what it shows while a page covers it and until that
  /// page has completely left (see [KRouteCover]): this is what it showed
  /// when the page went up. Whatever the provider has loaded meanwhile is
  /// applied when the cover is gone.
  ///
  /// Returning from a detail page refreshes Continue Watching, and the answer
  /// (what was just watched moves to the front) used to land while the page
  /// was still flying back into its card: the card was no longer where the
  /// page was heading, and the row changed under the user's finger.
  _DiscoverRender? _held;
  final KRouteCover _cover = KRouteCover();

  void _onCoverChanged() {
    if (!mounted) return;
    // Rows out of sight get their cards a frame at a time while Home is at
    // rest; not in the frames of a page flying in or out over it.
    CardInflationBudget.background.setHeld(this, _cover.moving);
    if (_cover.covered) {
      if (_phoneLayout && !PlatformDetector.isTV()) _held ??= _liveRender;
      return;
    }
    if (_held == null) return;
    _held = null;
    // Applies what arrived under the cover, if anything did.
    _onDiscoverChanged();
    final refreshOwed = _refreshOwed;
    final staleCheckOwed = _staleCheckOwed;
    _refreshOwed = false;
    _staleCheckOwed = false;
    if (refreshOwed) {
      refresh();
    } else if (staleCheckOwed) {
      _discover.refreshIfStale();
    }
  }

  /// Refreshes asked for while a page still covered Home; they start when it
  /// has left ([_onCoverChanged]).
  ///
  /// Coming back from a page asks for Continue Watching again the moment the
  /// page's way out begins. On a local server the answer is back within that
  /// flight, and decoding it, mapping it and telling every listener about it
  /// ran on the UI thread in the middle of the animation. Home could not show
  /// it before the page had left anyway.
  bool _refreshOwed = false;
  bool _staleCheckOwed = false;

  /// The phone Home's "Fila destacada". One instance for the screen's life,
  /// so a rebuild of Home hands the row back the same widget and it is not
  /// rebuilt; it follows the provider and the setting on its own.
  late final Widget _featuredTrailerRow = KFeaturedTrailerRow(
    scrollController: _scrollController,
    refreshListenable: _discover,
    refreshToken: () => _discover.hubs,
    onOpenItem: (item) => unawaited(navigateToMediaItem(context, item, onRefresh: _discover.updateItem)),
  );

  bool _switchingProfile = false;
  final PageController _heroController = PageController();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _heroIndex = ValueNotifier<int>(0);
  Timer? _autoScrollTimer;
  final ValueNotifier<double> _indicatorProgress = ValueNotifier(0.0);
  bool _isAutoScrollPaused = false;
  bool _heroFocusPausedAutoScroll = false;
  final TvSpotlightController _spotlight = TvSpotlightController();
  bool _isTabVisible = true;

  bool _initialLoadComplete = false;
  bool _pendingTvBrowseRailFocus = false;

  /// The armed rail claim is the screen's first focus (its initial load),
  /// which a root route covering the session holds for the uncover instead of
  /// dropping; see [TvBrowseRailState.requestInitialFocus].
  bool _pendingTvBrowseRailFocusIsInitial = false;

  /// Primary focus when the rail claim was armed, or the stand-in it parked
  /// on; see [_railClaimAbandoned] and [_parkRailClaim].
  FocusNode? _railClaimFocusOrigin;

  GlobalKey<HubSectionState>? _continueWatchingHubKey;
  final Map<String, GlobalKey<HubSectionState>> _hubKeysByIdentity = {};
  List<GlobalKey<HubSectionState>> _orderedHubKeys = const [];
  final _tvBrowseRailKey = GlobalKey<TvBrowseRailState>();
  final _hubFocusMemory = HubFocusMemory();

  late FocusNode _heroFocusNode;
  final _actionBarKey = GlobalKey<FocusableActionBarState>();
  final _serverActivitiesButtonKey = GlobalKey<ServerActivitiesButtonState>();
  final _userMenuKey = GlobalKey<AppMenuButtonState<String>>();

  /// The TV error state's Retry action, focusable by the rail claim and the
  /// toolbar's Down handoff.
  final _tvRetryFocusNode = FocusNode(debugLabel: 'discover_tv_retry');

  /// Backend-neutral hero client lookup. Returns the actual
  /// [MediaServerClient] for the item's server (Plex or Jellyfin) so
  /// [MediaImageHelper] uses the right transcoder for sized URLs.
  MediaServerClient? _getMediaClientForItem(MediaItem? item) {
    final serverId = item?.serverId;
    if (serverId == null) {
      return context.tryGetMediaClientForServer(null);
    }
    return context.tryGetMediaClientForServer(ServerId(serverId));
  }

  String _hubIdentity(MediaHub hub) => '${hub.serverId ?? ''}:${hub.identifier ?? hub.id}';

  /// Rebuild the per-hub focus keys, keyed by hub *identity* rather than
  /// list position so a row's focus memory follows it when the provider
  /// re-sorts hubs (library-order change). Existing keys are reused to avoid
  /// mass deep unmounts (ARM32 stack overflow during finalizeTree);
  /// duplicate identities get positional suffixes so two rows can never
  /// share a GlobalKey.
  void _updateHubKeys() {
    final occurrences = <String, int>{};
    final liveIdentities = <String>{};
    final ordered = <GlobalKey<HubSectionState>>[];
    for (final hub in _hubs) {
      var identity = _hubIdentity(hub);
      final occurrence = occurrences.update(identity, (n) => n + 1, ifAbsent: () => 0);
      if (occurrence > 0) identity = '$identity#$occurrence';
      liveIdentities.add(identity);
      ordered.add(_hubKeysByIdentity.putIfAbsent(identity, GlobalKey<HubSectionState>.new));
    }
    _hubKeysByIdentity.removeWhere((identity, _) => !liveIdentities.contains(identity));
    _orderedHubKeys = ordered;
    _continueWatchingHubKey ??= GlobalKey<HubSectionState>();
  }

  List<GlobalKey<HubSectionState>> get _allHubKeys {
    final keys = <GlobalKey<HubSectionState>>[];
    if (_continueWatchingHubKey != null && _onDeck.isNotEmpty) {
      keys.add(_continueWatchingHubKey!);
    }
    keys.addAll(_orderedHubKeys);
    return keys;
  }

  bool get _isHeroSectionVisible => _onDeck.isNotEmpty && context.settingsRead(SettingsService.showHeroSection);

  // Memoized on provider list identity (the provider always replaces _onDeck/
  // _hubs with fresh instances on change, never mutates in place) so unrelated
  // rebuilds hand TvBrowseRail the same hubs list and its didUpdateWidget
  // fast path — and the cached rail widget below — kick in.
  List<MediaHub>? _tvBrowseHubsCache;
  (List<MediaItem>, List<MediaHub>, bool, String)? _tvBrowseHubsCacheKey;

  List<MediaHub> get _tvBrowseHubs {
    final key = (_onDeck, _hubs, _hasMoreContinueWatching, t.discover.continueWatching);
    if (_tvBrowseHubsCache != null && key == _tvBrowseHubsCacheKey) return _tvBrowseHubsCache!;
    final hubs = <MediaHub>[];
    if (_onDeck.isNotEmpty) {
      hubs.add(_continueWatchingHub);
    }
    hubs.addAll(_hubs.where((hub) => hub.items.isNotEmpty));
    _tvBrowseHubsCache = hubs;
    _tvBrowseHubsCacheKey = key;
    return hubs;
  }

  /// The synthesized Continue Watching row, rendered ahead of the backend hubs
  /// on both the mobile list and the TV rail.
  MediaHub get _continueWatchingHub => MediaHub(
    id: 'continue_watching',
    title: t.discover.continueWatching,
    type: 'mixed',
    identifier: '_continue_watching_',
    size: _onDeck.length + (_hasMoreContinueWatching ? 1 : 0),
    more: _hasMoreContinueWatching,
    items: _onDeck,
  );

  void _setSpotlightItem(MediaItem item) => _spotlight.select(item);

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  void _focusTopActions() {
    if (!(_route?.isCurrent ?? false)) return;
    final actionBar = _actionBarKey.currentState;
    if (actionBar != null) {
      actionBar.requestFocusOnFirst();
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(_route?.isCurrent ?? false)) return;
      _actionBarKey.currentState?.requestFocusOnFirst();
    });
  }

  void _focusTopBoundary() {
    if (!(_route?.isCurrent ?? false)) return;
    if (PlatformDetector.isTV()) {
      _focusTopActions();
    } else if (_isHeroSectionVisible) {
      _heroFocusNode.requestFocus();
    } else {
      _focusTopActions();
    }
    _scrollToTop();
  }

  void _focusContentFromAppBar() {
    if (PlatformDetector.isTV()) {
      // Without a rail, Down reaches Retry on error and is a no-op on an empty
      // Home; arming a claim here would later snap focus off the toolbar.
      if (_tvBrowseHubs.isNotEmpty) {
        _focusTvBrowseRailWhenReady(immediate: true);
      } else if (_errorMessage != null) {
        _tvRetryFocusNode.requestFocus();
      }
      return;
    }

    if (_isHeroSectionVisible) {
      _heroFocusNode.requestFocus();
      return;
    }

    final keys = _allHubKeys;
    if (keys.isNotEmpty) {
      keys.first.currentState?.requestFocusFromMemory();
    }
  }

  void _focusTvBrowseRailWhenReady({bool immediate = false, bool initial = false}) {
    if (!PlatformDetector.isTV()) return;
    if (_kinoraTv) {
      _focusKinoraTvHomeWhenReady(initial: initial);
      return;
    }
    if (!_isTabVisible || !(_route?.isCurrent ?? false)) {
      _pendingTvBrowseRailFocus = false;
      return;
    }

    _pendingTvBrowseRailFocus = true;
    _pendingTvBrowseRailFocusIsInitial = initial;
    _railClaimFocusOrigin = FocusManager.instance.primaryFocus;
    if (immediate && _tvBrowseHubs.isNotEmpty) {
      final rail = _tvBrowseRailKey.currentState;
      if (rail != null) {
        _claimTvBrowseRail(rail);
        return;
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isTabVisible || !(_route?.isCurrent ?? false)) {
        _pendingTvBrowseRailFocus = false;
        return;
      }
      if (_tvBrowseHubs.isEmpty) {
        _parkRailClaim();
        return;
      }
      final rail = _tvBrowseRailKey.currentState;
      if (rail == null) return;
      _claimTvBrowseRail(rail);
    });
  }

  /// Kinora TV: hands the D-pad to the Home (hero, else the first row) once it
  /// is built. An initial claim (the first load landing) leaves focus alone
  /// when the user has already moved somewhere else, the top bar say.
  void _focusKinoraTvHomeWhenReady({bool initial = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isTabVisible || !(_route?.isCurrent ?? false)) return;
      final home = _tvHomeKey.currentState;
      if (home == null) return;
      if (initial) {
        final primary = FocusManager.instance.primaryFocus;
        final elsewhere =
            primary != null &&
            primary is! FocusScopeNode &&
            primary.context != null &&
            primary.context!.findAncestorStateOfType<KinoraTvHomeState>() == null;
        if (elsewhere) return;
      }
      home.focusInitial();
    });
  }

  void _claimTvBrowseRail(TvBrowseRailState rail) {
    _pendingTvBrowseRailFocus = false;
    if (_pendingTvBrowseRailFocusIsInitial) {
      rail.requestInitialFocus();
    } else {
      rail.requestFocus();
    }
  }

  /// While the rail has nothing to show, rest the armed claim on the control
  /// standing in for it — Retry on error, otherwise the toolbar, which holds
  /// the profile menu (#3117) — and keep it armed so hubs landing later still
  /// take focus. A spinner has nothing to rest on, so the claim just waits.
  void _parkRailClaim() {
    final FocusNode? node;
    if (_errorMessage != null) {
      node = _tvRetryFocusNode;
    } else if (_isLoading || _areHubsLoading) {
      return;
    } else {
      node = _actionBarKey.currentState?.firstEnabledFocusNode;
    }
    if (node == null || node.context == null) return;
    if (_pendingTvBrowseRailFocusIsInitial) {
      CoveredRouteFocusBoundary.requestInitialFocus(context, node);
    } else {
      node.requestFocus();
    }
    // A request held under a covering route leaves focus where the claim was
    // armed; that stays the origin until the cover lifts and replays it.
    if (node.canRequestFocus) _railClaimFocusOrigin = node;
  }

  /// Retry leaves the tree as soon as the pass starts, so arm the rail claim
  /// first: whatever replaces it — the rail, Retry again, or the toolbar on an
  /// empty result — inherits focus.
  void _retryTvLoad() {
    _focusTvBrowseRailWhenReady();
    unawaited(_discover.load());
  }

  /// A rail-focus request stays armed while the rail has no hubs to focus
  /// (empty first load), so hubs landing later still receive it. It must not
  /// outlive the user's own navigation: hubs arriving minutes later would
  /// yank the remote off a control the user has since moved to — a sidebar
  /// item, or the profile menu on the toolbar the claim parked on.
  ///
  /// Where focus *sits* cannot tell those apart — MainScreen hands a tab over
  /// while focus is still on the sidebar item that selected it, and that
  /// request is as live as one made from a bare scope. What distinguishes a
  /// stale claim is that focus *moved* off the node it was armed or parked
  /// on. A bare scope — MainScreen's content scope before any child has
  /// focus — is "nowhere yet", not a destination.
  bool get _railClaimAbandoned {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode || node.context == null) return false;
    return !identical(node, _railClaimFocusOrigin);
  }

  void _applyPendingTvBrowseRailFocus() {
    if (!_pendingTvBrowseRailFocus) return;
    if (_railClaimAbandoned) {
      _pendingTvBrowseRailFocus = false;
      return;
    }
    _focusTvBrowseRailWhenReady(initial: _pendingTvBrowseRailFocusIsInitial);
  }

  /// Handle vertical navigation between hubs
  /// Returns true if the navigation was handled
  bool _handleVerticalNavigation(int hubIndex, bool isUp) {
    final keys = _allHubKeys;
    return navigateVerticalHubRows(
      hubCount: keys.length,
      hubIndex: hubIndex,
      isUp: isUp,
      onTopBoundary: _focusTopBoundary,
      requestFocus: (targetIndex) {
        keys[targetIndex].currentState?.requestFocusFromMemory();
      },
    );
  }

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _heroFocusNode = FocusNode(debugLabel: 'hero_section');
    _heroFocusNode.addListener(_onHeroFocusChanged);
    _discover = context.read<DiscoverProvider>();
    _seenLoadGeneration = _discover.loadGeneration;
    _discover.addListener(_onDiscoverChanged);
    _cover.addListener(_onCoverChanged);
    _updateHubKeys();
    // Cold start: the launch cover stays up until Home has its rows, so the
    // reveal opens on content instead of a spinner (and the frame that builds
    // the rows is not one of the animation's).
    _releaseLaunchHold = KinoraLaunchReveal.holdForContent();
    ProfileEntryFlight.registerHome(this, _discover.profileId, _homeSettled);
    unawaited(_discover.load());
    _syncLaunchHold();
    _startAutoScroll();
  }

  /// The hero page that now holds the item page [_heroIndex] showed in
  /// [before], when that item has moved (null: nothing to follow).
  int? _heroPageFollowing(List<MediaItem>? before) {
    final now = _onDeck;
    final page = _heroIndex.value;
    if (before == null || identical(before, now) || page < 0 || page >= before.length) return null;
    final shown = before[page].globalKey;
    if (page < now.length && now[page].globalKey == shown) return null;
    final index = now.indexWhere((item) => item.globalKey == shown);
    return index < 0 ? null : index;
  }

  VoidCallback? _releaseLaunchHold;

  /// Home has its first content: the on-deck / hero pass is in (or failed).
  /// The hub rows fill in afterwards under the hubs skeleton, below the hero,
  /// so they do not move what is already on screen. With no on-deck content
  /// there is no hero to show, so the first rows are the content: wait for
  /// the hubs (a flight has its own timeout; the launch hold has a cap).
  bool _homeSettled() {
    final discover = _discover;
    if (discover.errorMessage != null) return true;
    if (discover.isLoading) return false;
    return discover.onDeck.isNotEmpty || !discover.areHubsLoading;
  }

  /// Tells a profile entry flight (see profile_entry.dart) that Home is ready,
  /// once the frame that builds the rows has been drawn. A static null check
  /// when no flight is on.
  void _reportHomeSettled() {
    if (_homeSettled() && _phoneLayout) KGlyphWarmup.requestAfterHomeSettled();
    if (ProfileEntryFlight.current == null || !_homeSettled()) return;
    final id = _discover.profileId;
    WidgetsBinding.instance.addPostFrameCallback((_) => ProfileEntryFlight.homeSettled(id));
  }

  void _syncLaunchHold() {
    final release = _releaseLaunchHold;
    if (release == null) return;
    if (!_homeSettled()) return;
    _releaseLaunchHold = null;
    release();
  }

  /// Mirror provider changes into this state's UI concerns: rebuild, apply
  /// pending TV-rail focus, and keep the hero carousel index in sync — a
  /// fresh [DiscoverProvider.load] resets it, a background Continue Watching
  /// refresh only clamps it.
  /// Everything the build reads from the provider (list identities — the
  /// provider replaces lists on change — plus the scalar flags). Notifies
  /// that leave this unchanged (e.g. a watch-state-driven Continue Watching
  /// refresh that found nothing new) skip the setState so the whole screen —
  /// TV rail included — is not rebuilt for nothing.
  _DiscoverRender get _liveRender => (
    _discover.onDeck,
    _discover.hubs,
    _discover.hasMoreContinueWatching,
    _discover.isLoading,
    _discover.areHubsLoading,
    _discover.errorMessage,
  );

  _DiscoverRender get _renderSignature =>
      (_onDeck, _hubs, _hasMoreContinueWatching, _showLoading, _showHubsLoading, _shownError);

  _DiscoverRender? _seenRenderSignature;

  void _onDiscoverChanged() {
    if (!mounted) return;
    _syncLaunchHold();
    _reportHomeSettled();
    // A page covers Home, or is still on its way out: keep what is on screen.
    // [_onCoverChanged] comes back here once it is gone.
    if (_held != null) return;
    final generation = _discover.loadGeneration;
    final isNewLoad = generation != _seenLoadGeneration;
    _seenLoadGeneration = generation;
    final heroOutOfBounds = _heroIndex.value >= _onDeck.length;
    final signature = _renderSignature;
    final renderChanged = isNewLoad || heroOutOfBounds || signature != _seenRenderSignature;
    // Phone hero: a background refresh that only reorders Continue Watching
    // keeps the hero on the item it is showing, at its new position, instead
    // of swapping its artwork for whatever now has that page number.
    final heroFollows = !isNewLoad && _phoneLayout ? _heroPageFollowing(_seenRenderSignature?.$1) : null;
    _seenRenderSignature = signature;

    if (renderChanged) {
      setState(() {
        if (isNewLoad || heroOutOfBounds) _heroIndex.value = 0;
        if (heroFollows != null) _heroIndex.value = heroFollows;
        _updateHubKeys();
      });
    }
    _applyPendingTvBrowseRailFocus();

    if (heroFollows != null && _heroController.hasClients) {
      _heroController.jumpToPage(heroFollows);
    }
    if ((isNewLoad || heroOutOfBounds) && _heroController.hasClients && _onDeck.isNotEmpty) {
      _heroController.jumpToPage(0);
    }
    // Focus hero when fresh content lands, but only if no modal route is on top
    if (isNewLoad && !PlatformDetector.isTV() && _onDeck.isNotEmpty && (_route?.isCurrent ?? false)) {
      _heroFocusNode.requestFocus();
    }

    // On initial load, focus content so the user doesn't start on the toolbar.
    // TV also claims once the first pass settles without content — the claim
    // then parks on Retry or the toolbar — since an empty Home otherwise
    // leaves the D-pad nothing to focus (#3117).
    if (!_initialLoadComplete) {
      final hasContent = _onDeck.isNotEmpty || _hubs.isNotEmpty;
      if (PlatformDetector.isTV() && (hasContent || (!_isLoading && !_areHubsLoading))) {
        _initialLoadComplete = true;
        _focusTvBrowseRailWhenReady(initial: true);
      } else if (!PlatformDetector.isTV() && _onDeck.isNotEmpty) {
        _initialLoadComplete = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !(_route?.isCurrent ?? false)) return;
          if (_heroFocusNode.canRequestFocus) {
            _heroFocusNode.requestFocus();
          }
        });
      }
    }
  }

  void _onHeroFocusChanged() {
    if (!PlatformDetector.isTV()) return;

    if (_heroFocusNode.hasFocus) {
      _heroFocusPausedAutoScroll = true;
      _autoScrollTimer?.cancel();
      _stopIndicatorProgress();
      return;
    }

    if (_heroFocusPausedAutoScroll) {
      _heroFocusPausedAutoScroll = false;
      if (_isTabVisible && !_isAutoScrollPaused) _startAutoScroll();
    }
  }

  /// Handle key events for the hero section.
  KeyEventResult _handleHeroKeyEvent(FocusNode node, KeyEvent event) {
    final backResult = handleBackKeyAction(event, _navigateToSidebar);
    if (backResult != KeyEventResult.ignored) return backResult;

    return dpadKeyHandler(
      onDown: () {
        final keys = _allHubKeys;
        if (keys.isNotEmpty) keys.first.currentState?.requestFocusFromMemory();
      },
      onUp: _focusTopActions,
      onLeft: () {
        if (_heroIndex.value > 0) {
          _heroController.previousPage(duration: tokens(context).slow, curve: Curves.easeInOut);
        } else {
          _navigateToSidebar();
        }
      },
      onRight: () {
        if (_heroIndex.value < _onDeck.length - 1) {
          _heroController.nextPage(duration: tokens(context).slow, curve: Curves.easeInOut);
        }
      },
      onSelect: () {
        final heroIndex = _heroIndex.value;
        if (_onDeck.isNotEmpty && heroIndex < _onDeck.length) {
          navigateToMediaItem(context, _onDeck[heroIndex], playDirectly: true);
        }
      },
    )(node, event);
  }

  @override
  void dispose() {
    ProfileEntryFlight.unregisterHome(this);
    _releaseLaunchHold?.call();
    _releaseLaunchHold = null;
    _discover.removeListener(_onDiscoverChanged);
    _cover.dispose();
    CardInflationBudget.background.setHeld(this, false);
    WidgetsBinding.instance.removeObserver(this);
    _autoScrollTimer?.cancel();
    _spotlight.dispose();
    _indicatorProgress.dispose();
    _heroIndex.dispose();
    _heroController.dispose();
    _scrollController.dispose();
    _heroFocusNode.removeListener(_onHeroFocusChanged);
    _heroFocusNode.dispose();
    _tvRetryFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Restart auto-scroll only if discover tab is visible
      if (_isTabVisible && !_isAutoScrollPaused) _startAutoScroll();
      // Stale hubs refetch on every resume — cheap timestamp check, and a
      // desktop window-focus gain after hours away should refresh too (#1646).
      final startedFullPass = _discover.refreshIfStale();
      // Refresh continue watching on mobile only
      // (on desktop, "resumed" fires on every window focus gain)
      if (!startedFullPass && (Platform.isIOS || Platform.isAndroid)) {
        unawaited(_discover.refreshContinueWatching());
      }
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      // Stop animations to prevent scroll state corruption while backgrounded
      _autoScrollTimer?.cancel();
      _stopIndicatorProgress();
    }
  }

  bool _tickersEnabled = true;

  /// The route Home lives in, as last reported by its [RouteStatusProbe].
  /// Read it instead of `ModalRoute.of(context)`: that call, anywhere in this
  /// state (a timer, a callback), subscribes the whole screen to the route's
  /// status, and every flip of it (a page pushed, offstage, leaving, gone)
  /// then rebuilds every row and card in the frames the page flies in.
  ModalRoute<dynamic>? _route;
  bool _routeStatusApplyScheduled = false;

  void _onRouteStatus(ModalRoute<dynamic>? route, bool tickersEnabled) {
    _route = route;
    _probedTickersEnabled = tickersEnabled;
    // Reported mid-build (the probe is below this state): apply after it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_routeStatusApplyScheduled) return;
      _routeStatusApplyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _routeStatusApplyScheduled = false;
        _applyRouteStatus();
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    } else {
      _applyRouteStatus();
    }
  }

  bool _probedTickersEnabled = true;

  void _applyRouteStatus() {
    if (!mounted) return;
    _cover.attach(_route);
    final enabled = _probedTickersEnabled;
    if (enabled == _tickersEnabled) return;
    _tickersEnabled = enabled;
    if (!enabled) {
      _autoScrollTimer?.cancel();
      _stopIndicatorProgress();
    } else if (_isTabVisible && !_isAutoScrollPaused && !_heroTouching) {
      _startAutoScroll();
    }
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    if (PlatformDetector.isTV()) return;
    if (_isAutoScrollPaused) return;
    if (_heroTouching) return;
    if (!_isTabVisible || !_tickersEnabled) return;
    // Kinora: reduced motion / the reduced device tier get a still hero.
    if (_phoneLayout && mounted && KMotion.reduced(context)) return;

    _startHeroClock();
  }

  /// The hero carousel's one clock: it fills the indicator and, when the fill
  /// is complete, turns the page, so the two cannot drift apart. While nobody
  /// can see the hero (another route, another tab, scrolled past it) it stands
  /// still as a whole: the fill holds and the page does not turn, and both
  /// pick up where they were.
  void _startHeroClock() {
    if (!mounted) return;
    _autoScrollTimer?.cancel();
    _indicatorProgress.value = 0.0;
    final totalSteps = _heroAutoScrollDuration.inMilliseconds ~/ _indicatorUpdateInterval.inMilliseconds;
    var step = 0;
    _autoScrollTimer = Timer.periodic(_indicatorUpdateInterval, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_onDeck.isEmpty || !_heroController.hasClients || _isAutoScrollPaused || _heroOutOfSight) {
        return;
      }
      step++;
      _indicatorProgress.value = (step / totalSteps).clamp(0.0, 1.0);
      if (step < totalSteps) return;
      // The fill is complete: turn the page. A page change restarts the clock
      // ([_resetAutoScrollTimer]); with a single page nothing changes and the
      // fill simply starts over.
      step = 0;

      // Validate current index is within bounds before calculating next page
      if (_heroIndex.value >= _onDeck.length) _heroIndex.value = 0;

      final nextPage = (_heroIndex.value + 1) % _onDeck.length;
      if (_phoneLayout) {
        _heroController.animateToPage(nextPage, duration: KMotion.slow, curve: Curves.easeInOutCubicEmphasized);
      } else {
        _heroController.animateToPage(nextPage, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
      }
    });
  }

  /// The hero is not visible: another route covers Home (detail page, the
  /// player), another tab is active, or the page has scrolled past it.
  bool get _heroOutOfSight {
    if (!mounted) return true;
    if (!_isTabVisible || !_tickersEnabled) return true;
    if (!(_route?.isCurrent ?? true)) return true;
    if (!_scrollController.hasClients || _scrollController.positions.length != 1) return false;
    final position = _scrollController.position;
    if (!position.hasPixels || !position.hasViewportDimension) return false;
    // The phone hero is shorter than the screen: it is gone once the page has
    // scrolled its height, not a whole viewport.
    final heroExtent = _phoneLayout ? kinoraHeroHeightFor(context) : position.viewportDimension;
    return position.pixels > heroExtent;
  }

  void _stopIndicatorProgress() {
    _autoScrollTimer?.cancel();
  }

  void _resetAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    _startAutoScroll();
  }

  void _onHeroTouchStart() {
    _heroTouching = true;
    _autoScrollTimer?.cancel();
    _stopIndicatorProgress();
  }

  void _onHeroTouchEnd() {
    if (!_heroTouching) return;
    _heroTouching = false;
    if (_isTabVisible && !_isAutoScrollPaused) _startAutoScroll();
  }

  void _pauseAutoScroll() {
    setState(() {
      _isAutoScrollPaused = true;
    });
    _autoScrollTimer?.cancel();
    _stopIndicatorProgress();
  }

  void _resumeAutoScroll() {
    setState(() {
      _isAutoScrollPaused = false;
    });
    _startAutoScroll();
  }

  @override
  void onTabHidden() {
    _isTabVisible = false;
    _pendingTvBrowseRailFocus = false;
    _autoScrollTimer?.cancel();
    _stopIndicatorProgress();
  }

  @override
  void onTabShown() {
    _isTabVisible = true;
    if (_held != null) {
      _staleCheckOwed = true;
    } else {
      _discover.refreshIfStale();
    }
    if (!_isAutoScrollPaused) {
      _startAutoScroll();
    }
  }

  @override
  void focusActiveTabIfReady() {
    if (_kinoraTv) {
      _focusKinoraTvHomeWhenReady();
      return;
    }
    if (PlatformDetector.isTV()) {
      _focusTvBrowseRailWhenReady();
      return;
    }
    _focusTopBoundary();
  }

  // Helper method to calculate visible dot range (max 5 dots)
  ({int start, int end}) _getVisibleDotRange() {
    final totalDots = _onDeck.length;
    if (totalDots <= 5) {
      return (start: 0, end: totalDots - 1);
    }

    // Center the active dot when possible
    final center = _heroIndex.value;
    final int start = (center - 2).clamp(0, totalDots - 5);
    final int end = start + 4; // 5 dots total (0-4 inclusive)

    return (start: start, end: end);
  }

  // Helper method to determine dot size based on position
  double _getDotSize(int dotIndex, int start, int end) {
    final totalDots = _onDeck.length;

    // If we have 5 or fewer dots, all are full size (8px)
    if (totalDots <= 5) {
      return 8.0;
    }

    // First and last visible dots are smaller if there are more items beyond them
    final isFirstVisible = dotIndex == start && start > 0;
    final isLastVisible = dotIndex == end && end < totalDots - 1;

    if (isFirstVisible || isLastVisible) {
      return 5.0; // Smaller edge dots
    }

    return 8.0; // Normal size
  }

  @override
  void manualRefresh() => unawaited(_refreshFromToolbar());

  Future<void> _refreshFromToolbar() async {
    final outcome = await _discover.refreshNow();
    if (!mounted) return;
    switch (outcome) {
      case DiscoverRefreshOutcome.failed:
        showErrorSnackBar(context, t.errors.unableToLoad(context: t.discover.title));
      case DiscoverRefreshOutcome.degraded:
        appLogger.w('Discover refresh completed with partial server failures');
      case DiscoverRefreshOutcome.cancelled:
      case DiscoverRefreshOutcome.refreshed:
        break;
    }
  }

  // Public method to refresh content (for normal navigation)
  @override
  void refresh() {
    if (_held != null) {
      _refreshOwed = true;
      return;
    }
    // A stale-resume refresh must also refetch the home hubs; otherwise new
    // server-side media never appears until a restart (#1646). When fresh,
    // only Continue Watching refetches — one on-deck call, zero hub calls.
    if (_discover.refreshIfStale()) return;
    unawaited(_discover.refreshContinueWatching());
  }

  // Public method to fully reload all content (for profile switches)
  @override
  void fullRefresh() {
    unawaited(_discover.load());
  }

  @override
  void primeRefresh() {
    // `initState` already fired `load()`. On cold start that pass is still
    // running when the online-entry hook primes the tab, and asking again only
    // queues an identical trailing pass — the whole home fan-out twice (#1784).
    // When nothing is in flight (reconnect-from-offline, a first pass that
    // gave up because no server was online yet, or one skipped because the
    // profile was still binding) a real refresh is still owed.
    if (_discover.isLoadInFlight) return;
    fullRefresh();
  }

  /// Whether the loaded hubs span more than one connected server.
  bool _hubsSpanMultipleServers() {
    final serverIds = _hubs.where((hub) => hub.serverId != null).map((hub) => hub.serverId).toSet();
    return serverIds.length > 1;
  }

  Future<void> _handleLogout() async {
    final confirm = await showConfirmDialog(
      context,
      title: t.common.logout,
      message: t.messages.logoutConfirm,
      confirmText: t.common.logout,
      isDestructive: true,
    );

    if (confirm && mounted) {
      await logoutAllProfiles(context);
    }
  }

  void _handleSwitchProfile(BuildContext context) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute(builder: (context) => const ProfileSwitchScreen()));
  }

  void _handleOpenSettings(BuildContext context) {
    final mainScope = MainScreenFocusScope.of(context, listen: false);
    if (mainScope != null) {
      mainScope.openSettings?.call();
      return;
    }

    Navigator.push(context, buildSettingsRoute());
  }

  /// Build the [FocusableAction] wrapping the user menu.
  /// Pulls live state from [ActiveProfileProvider]; the menu reuses
  /// [_userMenuItems] for the menu contents so d-pad and tap paths
  /// stay in sync.
  FocusableAction _buildUserMenuAction(BuildContext context) {
    final activeProvider = context.watch<ActiveProfileProvider>();
    final active = activeProvider.active;
    final profiles = activeProvider.profiles;

    return FocusableAction(
      onPressed: _switchingProfile ? null : () => _userMenuKey.currentState?.showButtonMenu(focusFirstItem: true),
      child: AppMenuButton<String>(
        key: _userMenuKey,
        enabled: !_switchingProfile,
        icon: active != null
            ? ProfileAvatar(profile: active, size: 32, avatarUrl: activeProvider.avatarUrlFor(active.id))
            : const AppIcon(Symbols.account_circle_rounded, fill: 1, size: 32, color: Colors.white),
        tooltip: t.profiles.sectionTitle,
        adaptiveSheet: true,
        anchorAlignment: AppMenuAnchorAlignment.end,
        onSelected: (value) => unawaited(_handleUserMenuAction(context, value)),
        entriesBuilder: (context) =>
            _userMenuItems(context, activeProfile: active, profiles: profiles, activeProvider: activeProvider),
      ),
    );
  }

  List<AppMenuEntry<String>> _userMenuItems(
    BuildContext context, {
    required Profile? activeProfile,
    required List<Profile> profiles,
    required ActiveProfileProvider activeProvider,
  }) {
    final theme = Theme.of(context);
    final switchable = profiles.where((p) => p.id != activeProfile?.id).toList();

    return [
      for (final p in switchable)
        AppMenuItem<String>(
          value: 'profile:${p.id}',
          leading: ProfileAvatar(profile: p, size: 24, avatarUrl: activeProvider.avatarUrlFor(p.id)),
          label: p.displayName,
          trailing: p.isPinProtected
              ? AppIcon(Symbols.lock_rounded, fill: 1, size: 14, color: theme.colorScheme.onSurfaceVariant)
              : null,
        ),
      if (switchable.isNotEmpty) const AppMenuDivider(),
      // Kinora phone: the header has no toolbar, so its actions live here.
      if (_phoneLayout) ...[
        ...kinoraShellMenuEntries(this.context),
        AppMenuItem<String>(value: 'watch_together', icon: Symbols.group_rounded, label: t.watchTogether.title),
        AppMenuItem<String>(
          value: 'companion_remote',
          icon: Symbols.phone_android_rounded,
          label: t.companionRemote.title,
        ),
        const AppMenuDivider(),
      ],
      AppMenuItem<String>(value: 'manage_profiles', icon: Symbols.group_rounded, label: t.profiles.sectionTitle),
      AppMenuItem<String>(value: 'settings', icon: Symbols.settings_rounded, label: t.common.settings),
      AppMenuItem<String>(value: 'logout', icon: Symbols.logout_rounded, label: t.common.logout),
    ];
  }

  Future<void> _handleUserMenuAction(BuildContext context, String value) async {
    if (_switchingProfile) return;
    if (openKinoraShellMenuEntry(context, value)) return;
    if (value == 'logout') {
      unawaited(_handleLogout());
      return;
    }
    if (value == 'manage_profiles') {
      _handleSwitchProfile(context);
      return;
    }
    if (value == 'settings') {
      _handleOpenSettings(context);
      return;
    }
    if (value == 'watch_together') {
      unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const WatchTogetherScreen())));
      return;
    }
    if (value == 'companion_remote') {
      unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const MobileRemoteScreen())));
      return;
    }
    if (value.startsWith('profile:')) {
      final id = value.substring('profile:'.length);
      final active = context.read<ActiveProfileProvider>();
      final target = active.profiles.where((p) => p.id == id).firstOrNull;
      if (target == null) return;
      await _switchProfileFromMenu(target);
    }
  }

  Future<void> _switchProfileFromMenu(Profile profile) async {
    if (_switchingProfile) return;
    setState(() => _switchingProfile = true);
    try {
      await switchProfileFromUi(context, profile);
    } finally {
      if (mounted) {
        setState(() => _switchingProfile = false);
      }
    }
  }

  Widget _buildOverlaidAppBar() {
    final colorScheme = Theme.of(context).colorScheme;
    final foregroundColor = colorScheme.onSurface;
    return ToolbarScrim(
      child: Row(
        children: [
          if (!PlatformDetector.isTV())
            Text(
              t.discover.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(color: foregroundColor, fontWeight: .bold),
            ),
          const Spacer(),
          // TV only: a fullscreen leanback app hides the system clock, while a
          // phone status bar and a desktop menu bar already show one.
          if (PlatformDetector.isTV()) ...[
            SystemClock(
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: foregroundColor, fontWeight: .w500),
            ),
            const SizedBox(width: 12),
          ],
          Consumer2<WatchTogetherProvider, CompanionRemoteProvider>(
            builder: (context, watchTogether, companionRemote, _) {
              final isDesktop = PlatformDetector.shouldActAsRemoteHost(context);
              void openWatchTogether() =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const WatchTogetherScreen()));
              void openCompanionRemote() {
                if (isDesktop) {
                  RemoteSessionDialog.show(context);
                } else {
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const MobileRemoteScreen()));
                }
              }

              return FocusableActionBar(
                key: _actionBarKey,
                onNavigateLeft: _navigateToSidebar,
                onNavigateDown: _focusContentFromAppBar,
                actions: [
                  FocusableAction(icon: Symbols.refresh_rounded, iconColor: foregroundColor, onPressed: manualRefresh),
                  // Watch Together
                  FocusableAction(
                    onPressed: openWatchTogether,
                    child: Stack(
                      children: [
                        IconButton(
                          icon: AppIcon(
                            Symbols.group_rounded,
                            fill: watchTogether.isInSession ? 1 : 0,
                            color: watchTogether.isInSession ? colorScheme.primary : foregroundColor,
                          ),
                          onPressed: openWatchTogether,
                          tooltip: t.watchTogether.title,
                        ),
                        // Badges sit over the button they label, so they must
                        // not swallow its hover and clicks (#2846).
                        if (watchTogether.isInSession && watchTogether.participantCount > 1)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary,
                                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                                ),
                                child: Text(
                                  '${watchTogether.participantCount}',
                                  style: TextStyle(color: colorScheme.onPrimary, fontSize: 10, fontWeight: .bold),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Companion Remote
                  FocusableAction(
                    onPressed: openCompanionRemote,
                    child: Stack(
                      children: [
                        IconButton(
                          icon: AppIcon(
                            Symbols.phone_android_rounded,
                            fill: companionRemote.isConnected ? 1 : 0,
                            color: companionRemote.isConnected ? colorScheme.primary : foregroundColor,
                          ),
                          onPressed: openCompanionRemote,
                          tooltip: t.companionRemote.title,
                        ),
                        if (companionRemote.isConnected)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: IgnorePointer(
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                  border: Border.fromBorderSide(BorderSide(color: foregroundColor, width: 1)),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Server Tasks — Plex-only (`/activities` API has no
                  // Jellyfin equivalent), hide the button entirely on
                  // Jellyfin-only profiles so the chrome doesn't show
                  // a permanently empty popover.
                  if (PlatformDetector.isDesktop(context) &&
                      context.select<MultiServerProvider, bool>((p) => p.hasOnlinePlexServers))
                    FocusableAction(
                      onPressed: () => _serverActivitiesButtonKey.currentState?.togglePanel(),
                      child: ServerActivitiesButton(key: _serverActivitiesButtonKey),
                    ),
                  // User menu — profiles + sign out
                  _buildUserMenuAction(context),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RouteStatusProbe(
      onChanged: _onRouteStatus,
      child: SettingsBuilder(
        prefs: const [
          SettingsService.showServerNameOnHubs,
          SettingsService.showHeroSection,
          SettingsService.hideSpoilers,
          SettingsService.libraryDensity,
          SettingsService.episodePosterMode,
        ],
        builder: (context) => _buildContent(context),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final svc = SettingsService.instance;
    final showHeroSection = svc.read(SettingsService.showHeroSection);

    final kinoraTv = kinoraTvLayout(context);
    if (kinoraTv != _kinoraTv) _kinoraTv = kinoraTv;
    // Only the phone and the Kinora TV layouts show the Top 10 row; on any
    // other layout it is not fetched at all.
    if (kinoraTv && KTvPerf.tight) _discover.top10.firstRefreshDelay = KTvPerf.top10Delay;
    _discover.top10.enabled = kinoraTv || useKinoraPhoneLayout(context);
    if (kinoraTv) return _buildKinoraTvContent(context);

    if (PlatformDetector.isTV()) {
      return _buildTvContent(context);
    }

    final phoneLayout = useKinoraPhoneLayout(context);
    if (phoneLayout != _phoneLayout) {
      _phoneLayout = phoneLayout;
      // The hero timing differs per layout; restart it on a layout switch.
      if (_isTabVisible && !_isAutoScrollPaused) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startAutoScroll();
        });
      }
    }
    if (phoneLayout) return _buildPhoneContent(context, showHeroSection: showHeroSection);

    final showServerNameOnHubs = svc.read(SettingsService.showServerNameOnHubs);
    final hubsSpanMultipleServers = _hubsSpanMultipleServers();

    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final theme = Theme.of(context);
    final continueWatchingHub = _onDeck.isEmpty ? null : _continueWatchingHub;
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            slivers: [
              // Hero Section (Continue Watching) - at top of screen
              Builder(
                builder: (context) {
                  if (_onDeck.isNotEmpty && showHeroSection) {
                    return _buildHeroSection();
                  }
                  // Add top padding when hero is not shown
                  return SliverToBoxAdapter(
                    child: SizedBox(height: kToolbarHeight + MediaQuery.paddingOf(context).top + 16),
                  );
                },
              ),
              if (_isLoading) LoadingIndicatorBox.sliver,
              if (_errorMessage != null) SliverErrorState(message: _errorMessage!, onRetry: _discover.load),
              if (!_isLoading && _errorMessage == null) ...[
                if (continueWatchingHub != null)
                  SliverToBoxAdapter(
                    child: HubSection(
                      key: _continueWatchingHubKey,
                      hub: continueWatchingHub,
                      focusMemory: _hubFocusMemory,
                      icon: hubIconFor(continueWatchingHub),
                      onRefresh: _discover.updateItem,
                      onRemoveFromContinueWatching: _discover.refreshContinueWatching,
                      isInContinueWatching: true,
                      loadMoreItems: _discover.loadAllContinueWatching,
                      onVerticalNavigation: (isUp) => _handleVerticalNavigation(0, isUp),
                      onNavigateUp: _focusTopBoundary,
                      onNavigateToSidebar: _navigateToSidebar,
                    ),
                  ),

                // Recommendation Hubs (Trending, Top in Genre, etc.)
                for (int i = 0; i < _hubs.length; i++)
                  SliverToBoxAdapter(
                    child: HubSection(
                      key: i < _orderedHubKeys.length ? _orderedHubKeys[i] : null,
                      hub: _hubs[i],
                      focusMemory: _hubFocusMemory,
                      icon: hubIconFor(_hubs[i]),
                      showServerName: showServerNameOnHubs || hubsSpanMultipleServers,
                      onRefresh: _discover.updateItem,
                      // Hub index is i + 1 if continue watching exists, otherwise i
                      onVerticalNavigation: (isUp) => _handleVerticalNavigation(_onDeck.isNotEmpty ? i + 1 : i, isUp),
                      onNavigateUp: (i == 0 && _onDeck.isEmpty) ? _focusTopBoundary : null,
                      onNavigateToSidebar: _navigateToSidebar,
                    ),
                  ),

                // Show loading skeleton for hubs while they're loading
                if (_areHubsLoading && _hubs.isEmpty)
                  for (int i = 0; i < 3; i++)
                    SliverToBoxAdapter(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Container(
                              width: 200,
                              height: 24,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: const BorderRadius.all(Radius.circular(4)),
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              height: 200,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: 5,
                                itemBuilder: (context, index) {
                                  return Container(
                                    margin: const EdgeInsets.only(right: 12),
                                    width: 140,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                if (_onDeck.isEmpty && _hubs.isEmpty && !_areHubsLoading)
                  SliverEmptyState(
                    message: t.discover.noContentAvailable,
                    subtitle: t.discover.addMediaToLibraries,
                    icon: Symbols.movie_rounded,
                  ),

                SliverToBoxAdapter(child: SizedBox(height: 24 + bottomPadding)),
              ],
            ],
          ),
          // Overlaid app bar — excluded from default focus traversal so that
          // initial/tab-switch focus lands on content (hero/hubs), not the toolbar.
          // Toolbar buttons are still reachable via explicit UP from hero section.
          Positioned(top: 0, left: 0, right: 0, child: ExcludeFocusTraversal(child: _buildOverlaidAppBar())),
          if (_switchingProfile) const ProfileSwitchingOverlay(),
        ],
      ),
    );
  }

  /// The phone's hub rows as last built, by hub, with what each was built from.
  Map<MediaHub, (Object, Widget)> _phoneRows = Map.identity();

  /// Kinora phone Home (Main board): fixed logo + avatar header over a
  /// full-bleed hero, Plezy's hubs as rows, pull-to-refresh, iOS bounce.
  Widget _buildPhoneContent(BuildContext context, {required bool showHeroSection}) {
    final svc = SettingsService.instance;
    final showServerName = svc.read(SettingsService.showServerNameOnHubs) || _hubsSpanMultipleServers();
    final padding = MediaQuery.paddingOf(context);
    final continueWatchingHub = _onDeck.isEmpty ? null : _continueWatchingHub;
    final showHero = _onDeck.isNotEmpty && showHeroSection;

    // Each row is its own layer: scrolling the page moves the rows instead
    // of painting their titles and cards into the page's picture again. A
    // scroll view builds every sliver it is given, so each row is also told
    // how near the viewport it is and keeps its cards out until then.
    Widget row(Widget hub, {bool first = false}) => SliverPadding(
      padding: EdgeInsets.only(top: first && !showHero ? 0 : KSpace.sectionGap - 10),
      sliver: SliverProximityRow(child: RepaintBoundary(child: hub)),
    );

    // A row whose inputs are the ones it was last built from is handed back
    // as the same widget, and so is not rebuilt: of a refresh's three
    // notifies only the one carrying new hubs touches the hub rows.
    final staleRows = _phoneRows;
    final rows = _phoneRows = Map<MediaHub, (Object, Widget)>.identity();
    Widget cachedRow(MediaHub hub, Object inputs, Widget Function() build) {
      final cached = staleRows[hub];
      final entry = cached != null && cached.$1 == inputs ? cached : (inputs, build());
      rows[hub] = entry;
      return entry.$2;
    }

    final translations = t;

    // "Canales" sits halfway down the library rows, never above the first
    // one. Self-contained: takes no space until it has channels. Keyed, so it
    // keeps its state when rows arrive above it.
    const channels = KChannelsHomeSliver(key: ValueKey('kinora-channels'));
    final channelsAt = _hubs.isEmpty ? 0 : (_hubs.length ~/ 2).clamp(1, _hubs.length);

    return Material(
      color: KColors.bg,
      child: Stack(
        children: [
          // Bottom-most and covered by its own opaque rect: draws Home's
          // glyphs once so the first scroll does not grow the glyph atlas.
          const KGlyphWarmupLayer(),
          // Glass inside the scroll (the hero's info circle) stays flat: no
          // backdrop reads while scrolling. The header above keeps real glass.
          FlatGlassScope(
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                KinoraHomeRefreshSliver(onRefresh: _refreshFromToolbar),
                if (showHero)
                  _buildPhoneHero(context)
                else
                  SliverToBoxAdapter(child: SizedBox(height: padding.top + KinoraHomeHeader.contentHeight + 8)),
                if (_showLoading) LoadingIndicatorBox.sliver,
                if (_errorMessage != null) SliverErrorState(message: _errorMessage!, onRetry: _discover.load),
                if (!_showLoading && _errorMessage == null) ...[
                  if (continueWatchingHub != null)
                    row(
                      first: true,
                      HubSection(
                        key: _continueWatchingHubKey,
                        hub: continueWatchingHub,
                        focusMemory: _hubFocusMemory,
                        icon: hubIconFor(continueWatchingHub),
                        onRefresh: _discover.updateItem,
                        onRemoveFromContinueWatching: _discover.refreshContinueWatching,
                        isInContinueWatching: true,
                        loadMoreItems: _discover.loadAllContinueWatching,
                        onVerticalNavigation: (isUp) => _handleVerticalNavigation(0, isUp),
                        onNavigateUp: _focusTopBoundary,
                        onNavigateToSidebar: _navigateToSidebar,
                      ),
                    ),
                  KTop10HomeSliver(key: const ValueKey('kinora-top10'), onRefresh: _discover.updateItem),
                  // "Fila destacada": the collection chosen in Settings. Takes
                  // no space until it has cards.
                  SliverToBoxAdapter(key: const ValueKey('kinora-featured-trailer-row'), child: _featuredTrailerRow),
                  for (int i = 0; i < _hubs.length; i++) ...[
                    if (i == channelsAt) channels,
                    // A seasonal collection gets the canvas's featured
                    // section instead of a plain row.
                    if (KSeasonTheme.forHub(_hubs[i]) case final seasonTheme? when _hubs[i].items.isNotEmpty)
                      cachedRow(
                        _hubs[i],
                        (i, seasonTheme, translations),
                        () => SliverToBoxAdapter(
                          child: RepaintBoundary(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: KFeaturedCollection(
                                key: ValueKey('featured:${_hubs[i].id}'),
                                hub: _hubs[i],
                                theme: seasonTheme,
                                onItemTap: (item) =>
                                    unawaited(navigateToMediaItem(context, item, onRefresh: _discover.updateItem)),
                                onExplore: () => Navigator.push(
                                  context,
                                  kinoraTvAwareRoute<void>(builder: (context) => HubDetailScreen(hub: _hubs[i])),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      cachedRow(
                        _hubs[i],
                        (
                          i,
                          i < _orderedHubKeys.length ? _orderedHubKeys[i] : null,
                          showServerName,
                          showHero,
                          _onDeck.isEmpty,
                          translations,
                        ),
                        () => row(
                          first: i == 0 && continueWatchingHub == null,
                          HubSection(
                            key: i < _orderedHubKeys.length ? _orderedHubKeys[i] : null,
                            hub: _hubs[i],
                            focusMemory: _hubFocusMemory,
                            icon: hubIconFor(_hubs[i]),
                            showServerName: showServerName,
                            onRefresh: _discover.updateItem,
                            onVerticalNavigation: (isUp) =>
                                _handleVerticalNavigation(_onDeck.isNotEmpty ? i + 1 : i, isUp),
                            onNavigateUp: (i == 0 && _onDeck.isEmpty) ? _focusTopBoundary : null,
                            onNavigateToSidebar: _navigateToSidebar,
                          ),
                        ),
                      ),
                  ],
                  if (channelsAt == _hubs.length) channels,
                  if (_areHubsLoading && _hubs.isEmpty)
                    for (int i = 0; i < 3; i++)
                      SliverPadding(
                        padding: const EdgeInsets.only(top: KSpace.sectionGap - 10),
                        sliver: const SliverToBoxAdapter(child: _KinoraRowSkeleton()),
                      ),
                  if (_onDeck.isEmpty && _hubs.isEmpty && !_areHubsLoading)
                    SliverEmptyState(
                      message: t.discover.noContentAvailable,
                      subtitle: t.discover.addMediaToLibraries,
                      icon: Symbols.movie_rounded,
                    ),
                ],
                // The shell's padding.bottom already includes the floating tab bar.
                SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 16)),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ExcludeFocusTraversal(
              child: KinoraHomeHeader(
                scrollController: _scrollController,
                logoLabel: t.discover.title,
                avatar: kinoraDesktop(context) ? null : _buildPhoneAvatar(context),
              ),
            ),
          ),
          if (_switchingProfile) const ProfileSwitchingOverlay(),
        ],
      ),
    );
  }

  /// Profile avatar in the glass ring; opens Plezy's profile / settings menu.
  Widget _buildPhoneAvatar(BuildContext context) {
    final activeProvider = context.watch<ActiveProfileProvider>();
    final active = activeProvider.active;
    return Semantics(
      button: true,
      label: t.profiles.sectionTitle,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _switchingProfile ? null : () => unawaited(_showPhoneProfileSheet()),
        child: KPressScale(
          child: KProfileEntryHeaderAvatar(
            child: KGlassAvatarRing(
              child: active != null
                  ? ProfileAvatar(
                      profile: active,
                      size: 38,
                      showLockBadge: false,
                      avatarUrl: activeProvider.avatarUrlFor(active.id),
                      // A landing profile-entry flyer waits for the photo.
                      onPictureReady: (ready) => ProfileEntryFlight.headerPictureReady(active.id, ready),
                    )
                  : const ColoredBox(
                      color: Color(0x33FFFFFF),
                      child: Center(child: AppIcon(Symbols.person_rounded, fill: 1, size: 24, color: Colors.white)),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// Kinora phone profile menu: a [KSheet] with every profile, the shell
  /// destinations and the tools. Picks run through [_handleUserMenuAction].
  Future<void> _showPhoneProfileSheet() async {
    final provider = context.read<ActiveProfileProvider>();
    final shellEntries = [
      for (final e in kinoraShellMenuEntries(context))
        if (e is AppMenuItem<String>) e,
    ];
    final height = MediaQuery.sizeOf(context).height;
    final value = await OverlaySheetController.showAdaptive<String>(
      context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : double.infinity,
        maxHeight: height * 0.9,
      ),
      builder: (sheetContext) => KProfileMenuSheet(
        profiles: [
          for (final p in provider.profiles)
            KProfileChoice(
              id: p.id,
              name: p.displayName,
              active: p.id == provider.active?.id,
              avatar: ProfileAvatar(
                profile: p,
                size: KProfileMenuSheet.avatarSize,
                avatarUrl: provider.avatarUrlFor(p.id),
              ),
            ),
        ],
        shellEntries: shellEntries,
        onSelected: (value) => OverlaySheetController.closeAdaptive(sheetContext, value),
      ),
    );
    if (value != null && mounted) await _handleUserMenuAction(context, value);
  }

  /// Kinora TV Home (the Main board at 1920 x 1080): [KinoraTvHome] on the
  /// design canvas, fed by this screen's data. Selecting a card opens the
  /// usual detail page.
  Widget _buildKinoraTvContent(BuildContext context) {
    final showHero = SettingsService.instance.read(SettingsService.showHeroSection);
    return Material(
      color: KColors.bg,
      child: Stack(
        children: [
          Positioned.fill(
            child: FlatGlassScope(
              child: KTvCanvas(
                child: KinoraTvHome(
                  key: _tvHomeKey,
                  onDeck: _onDeck,
                  hubs: _hubs,
                  showHero: showHero,
                  loading: _isLoading || _areHubsLoading,
                  errorMessage: _errorMessage,
                  onRetry: () => unawaited(_discover.load()),
                  emptyMessage: t.discover.noContentAvailable,
                  continueWatchingTitle: t.discover.continueWatching,
                  top10: _discover.top10,
                  clientFor: _getMediaClientForItem,
                  resolveItem: (context, item) => context.withFreshWatchState(item),
                  onOpen: (item) => unawaited(navigateToMediaItem(context, item, onRefresh: _discover.updateItem)),
                  onPlay: (item) =>
                      unawaited(navigateToVideoPlayer(context, metadata: context.readFreshWatchState(item))),
                  onFocusTopBar: () => MainScreenFocusScope.focusSidebarOf(context),
                  channelsBuilder: (context, _) => const KTvChannelsRow(),
                  onExploreHub: (hub) => unawaited(
                    Navigator.push(context, kinoraTvAwareRoute<void>(builder: (context) => HubDetailScreen(hub: hub))),
                  ),
                  featuredBuilder: (context, scroll) => KFeaturedTrailerRow(
                    tv: true,
                    scrollController: scroll,
                    refreshListenable: _discover,
                    refreshToken: () => _discover.hubs,
                    onOpenItem: (item) =>
                        unawaited(navigateToMediaItem(context, item, onRefresh: _discover.updateItem)),
                  ),
                ),
              ),
            ),
          ),
          if (_switchingProfile) const ProfileSwitchingOverlay(),
        ],
      ),
    );
  }

  Widget _buildPhoneHero(BuildContext context) {
    final height = kinoraHeroHeightFor(context);
    return SliverToBoxAdapter(
      child: Focus(
        focusNode: _heroFocusNode,
        onKeyEvent: _handleHeroKeyEvent,
        child: KinoraHomeHero(
          itemCount: _onDeck.length,
          height: height,
          controller: _heroController,
          pageIndex: _heroIndex,
          indicatorProgress: _indicatorProgress,
          scrollController: _scrollController,
          artworkBuilder: (context, index, active, artSize) =>
              _buildHeroArtwork(_onDeck[index], height, artSize: artSize, active: active),
          onPageChanged: (index) {
            if (index >= 0 && index < _onDeck.length) {
              _heroIndex.value = index;
              _resetAutoScrollTimer();
            }
          },
          onTouchStart: _onHeroTouchStart,
          onTouchEnd: _onHeroTouchEnd,
          pageBuilder: (context, index) {
            final item = _onDeck[index];
            // Own context per page: the watch-state select must rebuild this
            // page only, not the PageView's whole sliver (provider asserts on
            // a select made with an item builder's context).
            Widget page(BuildContext context, {bool desktopFocused = false}) => KinoraHeroPage(
              item: context.withFreshWatchState(item),
              client: _getMediaClientForItem(item),
              desktopFocused: desktopFocused,
              onPlay: () => navigateToVideoPlayer(context, metadata: context.readFreshWatchState(item)),
              onOpen: () => navigateToMediaItem(context, item, onRefresh: _discover.updateItem),
            );
            return Builder(
              builder: (context) => !kinoraDesktop(context)
                  ? page(context)
                  // Desktop: the hero holds the keyboard focus (Enter plays),
                  // so the Play pill shows the ring while it does. Only
                  // there: phones add no listener to the page.
                  : ListenableBuilder(
                      listenable: Listenable.merge([_heroFocusNode, _heroIndex]),
                      builder: (context, _) => page(
                        context,
                        desktopFocused:
                            index == _heroIndex.value &&
                            _heroFocusNode.hasFocus &&
                            InputModeTracker.isKeyboardMode(context),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  // Cached so unrelated _buildTvContent rebuilds (loading flags, spotlight
  // geometry) hand Element.updateChild the identical widget instance and the
  // whole rail subtree is skipped. Rebuilt only when its actual inputs change.
  TvBrowseRail? _tvBrowseRailWidget;
  (List<MediaHub>, bool)? _tvBrowseRailWidgetKey;

  Widget _cachedTvBrowseRail(List<MediaHub> browseHubs, {required bool showServerName}) {
    final key = (browseHubs, showServerName);
    if (_tvBrowseRailWidget != null && key == _tvBrowseRailWidgetKey) return _tvBrowseRailWidget!;
    _tvBrowseRailWidgetKey = key;
    return _tvBrowseRailWidget = TvBrowseRail(
      key: _tvBrowseRailKey,
      hubs: browseHubs,
      initialHubId: 'continue_watching',
      focusMemory: _hubFocusMemory,
      showServerName: showServerName,
      iconForHub: (hub, _) => hubIconFor(hub),
      onFocusedItemChanged: _setSpotlightItem,
      onRefresh: _discover.updateItem,
      onRemoveFromContinueWatching: _discover.refreshContinueWatching,
      isContinueWatchingHub: (hub) => hub.isContinueWatchingHub,
      usesContinueWatchingAction: (hub) => hub.usesContinueWatchingAction,
      // Every other hub pages from its server in View All, as on phones; handing
      // it the preview items only showed that preview again.
      loadMoreItems: (hub) => hub.id == 'continue_watching' ? _discover.loadAllContinueWatching : null,
      onNavigateUp: _focusTopActions,
      onNavigateToSidebar: _navigateToSidebar,
      tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
      widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
    );
  }

  // Cached for the same reason: every provider notification (Continue
  // Watching refreshes on return from Detail or the player) rebuilds this
  // screen, and the toolbar was most of that rebuild. Its own content reads
  // only the theme, translations and _switchingProfile; the providers and
  // clock inside it rebuild themselves.
  Widget? _tvToolbarOverlayWidget;
  (ThemeData, Translations, bool)? _tvToolbarOverlayWidgetKey;

  Widget _cachedTvToolbarOverlay() {
    final key = (Theme.of(context), t, _switchingProfile);
    if (_tvToolbarOverlayWidget != null && key == _tvToolbarOverlayWidgetKey) return _tvToolbarOverlayWidget!;
    _tvToolbarOverlayWidgetKey = key;
    return _tvToolbarOverlayWidget = TvToolbarOverlay(child: _buildOverlaidAppBar());
  }

  Widget _buildTvContent(BuildContext context) {
    final svc = SettingsService.instance;
    final hideSpoilers = svc.read(SettingsService.hideSpoilers);
    final showServerNameOnHubs = svc.read(SettingsService.showServerNameOnHubs);
    final hubsSpanMultipleServers = _hubsSpanMultipleServers();
    final browseHubs = _tvBrowseHubs;

    return TvSpotlightScaffold(
      hubs: browseHubs,
      spotlightListenable: _spotlight,
      resolveSpotlight: () => _spotlight.resolve(browseHubs),
      resolveClient: _getMediaClientForItem,
      hideSpoilers: hideSpoilers,
      foreground: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (_isLoading || (_areHubsLoading && browseHubs.isEmpty)) const Center(child: KLoader()),
          if (_errorMessage != null)
            ErrorStateWidget(
              message: _errorMessage!,
              icon: Symbols.error_outline_rounded,
              onRetry: _retryTvLoad,
              actionFocusNode: _tvRetryFocusNode,
              onActionNavigateUp: _focusTopActions,
              onActionNavigateLeft: _navigateToSidebar,
              actionUseBackgroundFocus: true,
            ),
          if (!_isLoading && _errorMessage == null && browseHubs.isEmpty && !_areHubsLoading)
            EmptyStateWidget(
              message: t.discover.noContentAvailable,
              subtitle: t.discover.addMediaToLibraries,
              icon: Symbols.movie_rounded,
            ),
          if (browseHubs.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _cachedTvBrowseRail(browseHubs, showServerName: showServerNameOnHubs || hubsSpanMultipleServers),
            ),
          _cachedTvToolbarOverlay(),
          if (_switchingProfile) const ProfileSwitchingOverlay(),
        ],
      ),
    );
  }

  Widget _buildHeroSection() {
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final useSideNav = PlatformDetector.shouldUseSideNavigation(context);
    final isTv = PlatformDetector.isTV();
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    // Mobile keeps its fixed hero, except where that would swamp the screen.
    // A landscape phone is shorter than the hero itself: fill the viewport
    // and let the item compact. A short portrait viewport (iPhone Duo, compact
    // phones) caps it at about two thirds so the first hub row still shows.
    final heroHeight = isTv
        ? viewportHeight * 0.82
        : useSideNav
        ? viewportHeight * 0.75
        : isLandscape
        ? math.min(500 + statusBarHeight, viewportHeight)
        : math.min(500 + statusBarHeight, viewportHeight * 0.65);
    return SliverToBoxAdapter(
      child: Focus(
        focusNode: _heroFocusNode,
        onKeyEvent: _handleHeroKeyEvent,
        child: SizedBox(
          height: heroHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: _buildHeroBackdrop(heroHeight)),
              PageView.builder(
                controller: _heroController,
                itemCount: _onDeck.length,
                onPageChanged: (index) {
                  if (index >= 0 && index < _onDeck.length) {
                    _heroIndex.value = index;
                    _resetAutoScrollTimer();
                  }
                },
                itemBuilder: (context, index) {
                  return _buildHeroItem(_onDeck[index], heroHeight);
                },
              ),
              // Page indicators with animated progress and pause/play button.
              // Hidden on TV only (issue #600: pointer-only control unreachable
              // via d-pad) — never gated on transient input mode, which back-key
              // events, BT keyboards, and gamepads can flip on phones/desktop.
              if (!isTv)
                Positioned(
                  bottom: 16,
                  left: -26,
                  right: 0,
                  // Centered on the same safe width as the hero item above it.
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: Row(
                      mainAxisAlignment: .center,
                      children: [
                        // Pause/Play button
                        ClickableCursor(
                          child: GestureDetector(
                            onTap: () {
                              if (_isAutoScrollPaused) {
                                _resumeAutoScroll();
                              } else {
                                _pauseAutoScroll();
                              }
                            },
                            child: AppIcon(
                              _isAutoScrollPaused ? Symbols.play_arrow_rounded : Symbols.pause_rounded,
                              fill: 1,
                              color: Theme.of(context).colorScheme.onSurface,
                              size: 18,
                              semanticLabel: _isAutoScrollPaused
                                  ? t.accessibility.autoScrollPlay
                                  : t.accessibility.autoScrollPause,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<int>(
                          valueListenable: _heroIndex,
                          builder: (context, heroIndex, _) {
                            final range = _getVisibleDotRange();
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(range.end - range.start + 1, (i) {
                                final index = range.start + i;
                                final isActive = heroIndex == index;
                                final dotSize = _getDotSize(index, range.start, range.end);

                                return isActive
                                    ? ValueListenableBuilder<double>(
                                        valueListenable: _indicatorProgress,
                                        builder: (context, progress, child) {
                                          final maxWidth = dotSize * 3;
                                          final fillWidth = dotSize + ((maxWidth - dotSize) * progress);
                                          final onSurface = Theme.of(context).colorScheme.onSurface;
                                          return Container(
                                            margin: const EdgeInsets.symmetric(horizontal: 4),
                                            width: maxWidth,
                                            height: dotSize,
                                            decoration: BoxDecoration(
                                              color: onSurface.withValues(alpha: 0.4),
                                              borderRadius: BorderRadius.circular(dotSize / 2),
                                            ),
                                            child: Align(
                                              alignment: .centerLeft,
                                              child: Container(
                                                width: fillWidth,
                                                height: dotSize,
                                                decoration: BoxDecoration(
                                                  color: onSurface,
                                                  borderRadius: BorderRadius.circular(dotSize / 2),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      )
                                    : AnimatedContainer(
                                        duration: tokens(context).slow,
                                        curve: Curves.easeInOut,
                                        margin: const EdgeInsets.symmetric(horizontal: 4),
                                        width: dotSize,
                                        height: dotSize,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                                          borderRadius: BorderRadius.circular(dotSize / 2),
                                        ),
                                      );
                              }),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Artwork and scrim behind the hero pages. One shared layer instead of
  /// per-page artwork, so a swipe crossfades between backdrops rather than
  /// sliding two images past each other with a hard seam (#2660).
  Widget _buildHeroBackdrop(double heroHeight) {
    final isTv = PlatformDetector.isTV();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          // Vertical-scroll parallax plus a fade/zoom when the hero first shows.
          ClipRect(
            child: AnimatedBuilder(
              animation: _scrollController,
              builder: (context, child) {
                final scrollOffset = _scrollController.hasClients ? _scrollController.offset : 0.0;
                return Transform.translate(offset: Offset(0, scrollOffset * 0.3), child: child);
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeOut,
                builder: (context, value, child) {
                  return Transform.scale(
                    scale: 1.0 + (0.1 * (1 - value)),
                    child: Opacity(opacity: value, child: child),
                  );
                },
                child: ValueListenableBuilder<int>(
                  valueListenable: _heroIndex,
                  builder: (context, heroIndex, _) => HeroCarouselBackdrop(
                    controller: _heroController,
                    currentIndex: heroIndex,
                    itemCount: _onDeck.length,
                    backdropBuilder: (context, index, active, artSize) =>
                        _buildHeroArtwork(_onDeck[index], heroHeight, artSize: artSize, active: active),
                  ),
                ),
              ),
            ),
          ),
          // Gradient Overlay - blends into scaffold background. Rasterised:
          // Impeller's GLES gradient shader over the artwork pushed raster
          // frames past 30ms while scrolling a full-size Linux window; the
          // strip texture keeps the hero at flat-quad cost (~2ms).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: -4, // Extend past stack bounds to ensure coverage
            child: Builder(
              builder: (context) {
                final bgColor = Theme.of(context).scaffoldBackgroundColor;
                return RasterizedGradient(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // Reach full bg before the bottom edge so the hero
                    // blends seamlessly into the content below and the
                    // page dots sit on a solid band.
                    colors: [bgColor.withValues(alpha: 0), bgColor.withValues(alpha: 0.9), bgColor, bgColor],
                    stops: isTv ? const [0.25, 0.78, 0.94, 1.0] : const [0.5, 0.85, 0.94, 1.0],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroArtwork(MediaItem heroItem, double heroHeight, {required Size artSize, required bool active}) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final heroAspectRatio = screenWidth / heroHeight;
    final heroArtPaths = heroItem.heroArtCandidates(containerAspectRatio: heroAspectRatio);
    final fallbackColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    if (heroArtPaths.isEmpty) return ColoredBox(color: fallbackColor);
    // heroClient resolves to the actual server's client (Plex or Jellyfin) so
    // each backend's transcoder builds sized URLs. Size the request to the
    // drift box, which is wider than the hero, so the art stays sharp.
    return blurArtwork(
      CyclingMediaBackdrop(
        mediaKey: heroItem.globalKey,
        imagePaths: heroItem.heroRotationPaths(containerAspectRatio: heroAspectRatio),
        fallbackImagePaths: heroArtPaths,
        client: _getMediaClientForItem(heroItem),
        active: active && _isTabVisible,
        width: artSize.width,
        height: artSize.height,
        fallbackColor: fallbackColor,
      ),
    );
  }

  Widget _buildHeroItem(MediaItem heroItem, double heroHeight) {
    final heroClient = _getMediaClientForItem(heroItem);
    final isEpisode = heroItem.isEpisode;
    final showName = heroItem.grandparentTitle ?? heroItem.displayTitle;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isLargeScreen = ScreenBreakpoints.isWideTabletOrLarger(screenWidth);
    final isTv = PlatformDetector.isTV();
    final alignLeft = isTv || isLargeScreen;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // A landscape phone hands the hero its whole ~400dp viewport, and a short
    // portrait one its capped height; the usual logo and bottom offset would
    // push the content up into the top bar.
    final compact = !isTv && heroHeight < 450;
    final heroLogoWidth = isTv ? TvLayoutConstants.heroLogoWidth : 400.0;
    final heroLogoHeight = isTv
        ? TvLayoutConstants.heroLogoHeight
        : compact
        ? 80.0
        : 120.0;
    final heroTitleStyle = theme.textTheme.displaySmall?.copyWith(
      color: colorScheme.onSurface,
      fontWeight: .bold,
      fontSize: isTv ? 52 : null,
      shadows: [Shadow(color: colorScheme.surface.withValues(alpha: 0.8), blurRadius: 8)],
    );

    final contentTypeLabel = heroItem.isMovie ? t.discover.movie : t.discover.tvShow;

    final hideSpoilers = SettingsService.instance.read(SettingsService.hideSpoilers);
    final shouldHideSpoiler = hideSpoilers && heroItem.shouldHideSpoiler;

    final heroLabel = isEpisode ? "${heroItem.grandparentTitle}, ${heroItem.title}" : heroItem.title;

    return Semantics(
      label: heroLabel,
      button: true,
      hint: t.accessibility.tapToPlay,
      child: ClickableCursor(
        child: GestureDetector(
          // The artwork lives in the shared backdrop below the PageView, so
          // the page itself must claim taps on its empty area.
          behavior: HitTestBehavior.opaque,
          onTap: () {
            appLogger.d('Activating hero item: ${heroItem.title}');
            navigateToMediaItem(context, heroItem, playDirectly: true);
          },
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              // Content with responsive alignment. Compact trims the offset
              // but still clears the page indicator row (bottom 16, ~18 tall)
              // that sits over every handheld hero.
              Positioned(
                bottom: isTv
                    ? 88
                    : compact
                    ? 44
                    : isLargeScreen
                    ? 80
                    : 50,
                left: 0,
                right: isTv
                    ? screenWidth * 0.36
                    : isLargeScreen
                    ? 200
                    : 0,
                // Horizontal-only SafeArea: the PageView artwork behind stays
                // full-bleed; the foreground text/buttons clear the landscape
                // notch. Vertical placement is handled by `bottom` above.
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: Padding(
                    padding: .symmetric(
                      horizontal: isTv
                          ? TvLayoutConstants.horizontalInset
                          : isLargeScreen
                          ? 40
                          : 24,
                    ),
                    child: Align(
                      alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isTv ? TvLayoutConstants.heroContentMaxWidth : double.infinity,
                        ),
                        child: Column(
                          crossAxisAlignment: alignLeft ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                          mainAxisSize: .min,
                          children: [
                            // Show logo, falling back to the name/title. The
                            // logo keeps its slot; the title gets a wider one.
                            LayoutBuilder(
                              builder: (context, constraints) => ClearLogoImage(
                                client: heroClient,
                                logoPath: heroItem.clearLogoPath,
                                width: math.min(heroLogoWidth, constraints.maxWidth),
                                height: heroLogoHeight,
                                fallbackWidth: ClearLogoImage.fallbackWidthFor(
                                  logoWidth: heroLogoWidth,
                                  available: constraints.maxWidth,
                                ),
                                alignment: alignLeft ? Alignment.bottomLeft : Alignment.bottomCenter,
                                // The hero scrim washes artwork toward the scaffold
                                // background; light themes recolor light-toned logos.
                                logoToneTarget: logoToneTargetFor(
                                  surface: theme.scaffoldBackgroundColor,
                                  foreground: colorScheme.onSurface,
                                ),
                                fallbackBuilder: (context) => FittingTitleText(
                                  showName,
                                  style: heroTitleStyle,
                                  textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                                  alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
                                ),
                              ),
                            ),

                            // Metadata as dot-separated text with content type
                            if (heroItem.year != null || heroItem.contentRating != null || heroItem.rating != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                [
                                  contentTypeLabel,
                                  if (heroItem.rating != null) '★ ${formatRating(heroItem.rating!)}',
                                  if (heroItem.contentRating != null) formatContentRating(heroItem.contentRating!),
                                  if (heroItem.year != null) heroItem.year.toString(),
                                ].join(' • '),
                                style: TextStyle(
                                  color: colorScheme.onSurface,
                                  fontSize: isTv ? 18 : 14,
                                  fontWeight: .w600,
                                ),
                                textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                              ),
                            ],

                            if (!alignLeft) ...[const SizedBox(height: 20), _buildSmartPlayButton(heroItem)],

                            if (heroItem.summary != null && !shouldHideSpoiler) ...[
                              const SizedBox(height: 12),
                              RichText(
                                maxLines: isTv ? 3 : 2,
                                overflow: .ellipsis,
                                textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                                text: TextSpan(
                                  style: TextStyle(
                                    color: colorScheme.onSurface.withValues(alpha: 0.7),
                                    fontSize: isTv ? 18 : 14,
                                    height: isTv ? 1.45 : 1.4,
                                  ),
                                  children: [
                                    if (isEpisode && heroItem.parentIndex != null && heroItem.index != null)
                                      TextSpan(
                                        text: '${seasonEpisodeCode(heroItem.parentIndex!, heroItem.index!)}: ',
                                        style: TextStyle(fontWeight: .bold, color: colorScheme.onSurface),
                                      ),
                                    TextSpan(
                                      text: heroItem.summary?.isNotEmpty == true
                                          ? heroItem.summary!
                                          : t.messages.noDescriptionAvailable,
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (shouldHideSpoiler &&
                                isEpisode &&
                                heroItem.parentIndex != null &&
                                heroItem.index != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                '${seasonEpisodeCode(heroItem.parentIndex!, heroItem.index!)}: ${heroItem.title}',
                                maxLines: 2,
                                overflow: .ellipsis,
                                textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                                style: TextStyle(
                                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                                  fontSize: isTv ? 18 : 14,
                                  height: isTv ? 1.45 : 1.4,
                                ),
                              ),
                            ],

                            if (alignLeft) ...[SizedBox(height: isTv ? 28 : 20), _buildSmartPlayButton(heroItem)],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSmartPlayButton(MediaItem rawHeroItem) {
    return Builder(
      builder: (context) {
        // The on-deck snapshot refetches shortly after a watch event; the store
        // patch bridges the gap so "minutes left" never lags.
        final heroItem = context.withFreshWatchState(rawHeroItem);
        final hasProgress = heroItem.hasActiveProgress;
        final isTv = PlatformDetector.isTV();

        final minutesLeft = hasProgress ? ((heroItem.durationMs! - heroItem.viewOffsetMs!) / 60_000).round() : 0;

        final progress = hasProgress ? heroItem.viewOffsetMs! / heroItem.durationMs! : 0.0;

        return ListenableBuilder(
          listenable: _heroFocusNode,
          builder: (context, _) {
            final showFocus = isTv && _heroFocusNode.hasFocus && InputModeTracker.isKeyboardMode(context);
            final colorScheme = Theme.of(context).colorScheme;
            final backgroundColor = showFocus ? colorScheme.primary : Colors.white;
            final foregroundColor = showFocus ? colorScheme.onPrimary : Colors.black;
            return InkWell(
              onTap: () {
                appLogger.d('Playing: ${heroItem.title}');
                navigateToVideoPlayer(context, metadata: heroItem);
              },
              borderRadius: BorderRadius.all(Radius.circular(isTv ? 32 : 24)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: .symmetric(horizontal: isTv ? 34 : 24, vertical: isTv ? 16 : 12),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius: BorderRadius.all(Radius.circular(isTv ? 32 : 24)),
                  boxShadow: showFocus
                      ? [BoxShadow(color: colorScheme.primary.withValues(alpha: 0.35), blurRadius: 28, spreadRadius: 4)]
                      : null,
                ),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    AppIcon(Symbols.play_arrow_rounded, fill: 1, size: isTv ? 28 : 20, color: foregroundColor),
                    SizedBox(width: isTv ? 12 : 8),
                    if (hasProgress) ...[
                      // Progress bar
                      Container(
                        width: isTv ? 56 : 40,
                        height: isTv ? 8 : 6,
                        decoration: BoxDecoration(
                          color: foregroundColor.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.all(Radius.circular(isTv ? 4 : 3)),
                        ),
                        child: FractionallySizedBox(
                          alignment: .centerLeft,
                          widthFactor: progress,
                          child: Container(
                            decoration: BoxDecoration(
                              color: foregroundColor,
                              borderRadius: BorderRadius.all(Radius.circular(isTv ? 3 : 2)),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: isTv ? 12 : 8),
                      Text(
                        formatTimeLeft(Duration(minutes: minutesLeft)),
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: isTv ? 18 : 14,
                          fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ] else
                      Text(
                        t.common.play,
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: isTv ? 18 : 14,
                          fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Loading placeholder for one Kinora Home row: title bar + posters running
/// off the right edge like a real row.
class _KinoraRowSkeleton extends StatelessWidget {
  const _KinoraRowSkeleton();

  static const _fill = Color(0x14FFFFFF);
  static const _poster = DecoratedBox(
    decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.all(Radius.circular(KRadii.poster))),
    child: SizedBox(width: 104, height: 156),
  );

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: KSpace.screenH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.all(Radius.circular(6))),
            child: SizedBox(width: 168, height: 20),
          ),
          SizedBox(height: 12),
          SizedBox(
            height: 156,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: KSpace.rowGap,
                  children: [_poster, _poster, _poster, _poster],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
