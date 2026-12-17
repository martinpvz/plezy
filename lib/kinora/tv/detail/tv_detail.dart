import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary, ScrollCacheExtent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent;
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../screens/video_player/player_intro.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../home/image_slot.dart';
import '../../detail/detail_info.dart';
import '../../detail/playback_choice.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_detail_parts.dart';

/// The Kinora movie / series page on a TV (Pelicula.dc.html and
/// Detalle.dc.html): the backdrop full bleed, the logo (or the title in big
/// type), kind, meta line, badges, the Reanudar / Reproducir capsule with the
/// circle buttons, and the synopsis with "MÁS"; below it, for a movie
/// Tráileres y extras, Reparto and Más como esto, for a series the season
/// capsule, the episode row and Reparto.
///
/// Data-less like [KinoraTvHome]: [MediaDetailScreen] owns the data, the
/// playback and the navigation, and hands over plain values and callbacks.
/// Drawn at canvas size: put it in a [KTvCanvas].
///
/// Focus, top to bottom: the back button, the play capsule and circle buttons
/// (Left / Right), MÁS, then each row of cards. The page opens on the play
/// capsule. MÁS and the season capsule open the right side panel
/// ([showKTvSidePanel]); Back closes a panel first, then (the route's) the
/// page. The trailer only autoplays when asked to ([heroTrailerBuilder]); the content itself autoplays
/// after a short idle ([onAutoPlay]): the player takes over with stills of this page and dissolves them.
///
/// Performance: no blur, one static backdrop requested at the canvas size, no
/// transform animation but the focus scale, rows built lazily.
class KinoraTvDetail extends StatefulWidget {
  const KinoraTvDetail({
    super.key,
    required this.item,
    required this.client,
    required this.kindLabel,
    required this.playLabel,
    required this.onPlay,
    required this.onBack,
    this.logo,
    this.metaLine,
    this.badges = const [],
    this.progress,
    this.remaining,
    this.actions = const [],
    this.synopsis,
    this.synopsisLead,
    this.synopsisTitle,
    this.extras = const [],
    this.extraKind,
    this.onPlayExtra,
    this.seasons = const [],
    this.selectedSeason = 0,
    this.onSelectSeason,
    this.episodes,
    this.episodesTitle,
    this.episodesLoading = false,
    this.nextEpisodeId,
    this.onPlayEpisode,
    this.hideSpoilers = false,
    this.cast = const [],
    this.onCast,
    this.related = const [],
    this.onOpen,
    this.clientFor,
    this.loading = false,
    this.backdropPath,
    this.onMoreInfo,
    this.infoCards = const [],
    this.heroTrailerBuilder,
    this.onAutoPlay,
    this.playbackChoice,
    this.autoPlayReady = false,
    this.artworkWait = const Duration(milliseconds: 1500),
  });

  final MediaItem item;
  final MediaServerClient? client;

  /// "PELÍCULA" / "SERIE".
  final String kindLabel;

  /// The clear logo (or the title as a [Widget]); null draws the title in 112 / 800.
  final Widget? logo;

  /// "2025 · Ciencia ficción · 2 h 14 min".
  final String? metaLine;
  final List<Widget> badges;

  final String playLabel;
  final double? progress;
  final String? remaining;
  final VoidCallback onPlay;
  final VoidCallback onBack;
  final List<KTvDetailAction> actions;

  final String? synopsis;

  /// Bold lead of a show's episode synopsis ("T1, E3 · Title: ").
  final String? synopsisLead;

  /// Title of the synopsis panel ("Sinopsis").
  final String? synopsisTitle;

  /// Replaces the synopsis panel (the information sheet): called by MÁS.
  final VoidCallback? onMoreInfo;

  final List<MediaItem> extras;
  final String Function(MediaItem extra)? extraKind;
  final void Function(MediaItem extra)? onPlayExtra;

  /// A series' seasons; empty for a movie.
  final List<KTvSeasonOption> seasons;
  final int selectedSeason;
  final ValueChanged<int>? onSelectSeason;

  /// The episode row of the selected season (null: none).
  final List<MediaItem>? episodes;

  /// Heading of an episode row that is not under a season capsule.
  final String? episodesTitle;
  final bool episodesLoading;
  final String? nextEpisodeId;
  final void Function(MediaItem episode)? onPlayEpisode;
  final bool hideSpoilers;

  final List<KTvCastEntry> cast;
  final ValueChanged<int>? onCast;

  /// "Más como esto" and the other related hubs.
  final List<MediaHub> related;
  final void Function(MediaItem item)? onOpen;
  final MediaServerClient? Function(MediaItem item)? clientFor;

  /// The record is still on its way: a spinner where the content goes.
  final bool loading;

  /// Overrides the backdrop picked from the item.
  final String? backdropPath;

  /// "Información" cards placed at the bottom of the page.
  final List<KInfoCardData> infoCards;

  /// Optional auto-playing trailer video layered over the hero backdrop.
  final Widget Function(BuildContext context, ScrollController scroll, double heroHeight)? heroTrailerBuilder;

  /// Starts the page's content (what Play plays) with [PlayerIntro] stills of
  /// this page for the player to dissolve; completes when the player is left.
  /// Null: no autoplay (setting off, nothing playable, phone).
  final Future<void> Function(PlayerIntro? intro)? onAutoPlay;

  /// The page has settled: route transition done, data loaded, item playable.
  final bool autoPlayReady;

  /// What Play will start (version / quality, picked for this visit): drives
  /// the round quality button after Play and its side panel. Null: no button.
  final KPlaybackChoice? playbackChoice;

  /// The longest [onAutoPlay] waits for the hero artwork to load before the
  /// stills are captured; it starts anyway after that.
  final Duration artworkWait;

  @override
  State<KinoraTvDetail> createState() => KinoraTvDetailState();
}

/// Up / Down between the rows of the detail page, deterministically: the page
/// knows its rows in order and how many cards each holds, so a step goes to
/// the neighbouring row that has cards, whether or not the lazy list has built
/// it yet (the hero is scrolled to when Up needs it; a card the row's own list
/// has scrolled away is brought back first). It never skips a row for being
/// off screen and never gives up silently.
class _DetailNav extends KTvNav {
  _DetailNav(this._state);

  final KinoraTvDetailState _state;
  int _token = 0;

  @override
  void move(KTvFocusTarget from, {required bool up}) {
    final index = targets.indexOf(from);
    if (index < 0) return;
    final dir = up ? -1 : 1;
    // A held Up stops on the action row: the back button is one deliberate press away.
    if (up && KTvKeyRepeat.active && identical(from, _state._row('actions'))) return;
    for (var j = index + dir; j >= 0 && j < targets.length; j += dir) {
      final target = targets[j];
      if (!_state._hasCards(target)) continue;
      _reach(target, dir, ++_token, 0);
      return;
    }
    if (up) onTopBoundary?.call();
  }

  /// Stops any step still waiting for a lazy row (the page is going away).
  void cancel() => _token++;

  void _reach(KTvFocusTarget target, int dir, int token, int tries) {
    // A newer step replaced this one, or the page was disposed between frames:
    // its scroll controller and row focus nodes are gone.
    if (token != _token || !_state.mounted) return;
    if (target.mounted && target.canFocus) {
      if (target.requestFocus()) return;
      // Built, but the card it remembers is scrolled out of its own list: back to the start.
      if (target is KTvRowFocus && target.scroll.hasClients) {
        target.last = 0;
        target.scroll.jumpTo(0);
      }
    } else if (!target.mounted) {
      // Not built: bring it into the lazy list. The hero is at the very top.
      final scroll = _state._scroll;
      if (!scroll.hasClients) return;
      if (dir < 0 && _state._isHeroRow(target)) {
        scroll.jumpTo(0);
      } else {
        _state._nudge(dir);
      }
    }
    if (tries >= 10) return;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _reach(target, dir, token, tries + 1))
      ..scheduleFrame();
  }
}

class KinoraTvDetailState extends State<KinoraTvDetail> {
  final ScrollController _scroll = ScrollController();
  late final _DetailNav _nav = _DetailNav(this);
  final Map<String, KTvRowFocus> _rows = {};
  bool _hasMore = false;

  KTvRowFocus _row(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: id));

  // ------------------------------------------------------------ autoplay ---

  /// Armed until the page has autoplayed or the visit was cancelled: one
  /// attempt per page visit, never again after coming back from the player.
  bool _autoPlayArmed = true;

  /// The launch is under way (waiting for the artwork / capturing): a press,
  /// a choice or a scroll in this window still cancels it.
  bool _autoPlayFiring = false;
  Timer? _autoPlayTimer;
  final GlobalKey _backdropKey = GlobalKey(debugLabel: 'ktv-detail-backdrop');
  final GlobalKey _foregroundKey = GlobalKey(debugLabel: 'ktv-detail-foreground');
  final KImageSlot _artwork = KImageSlot();
  final FocusNode _guard = FocusNode(debugLabel: 'ktv-detail-guard', canRequestFocus: false, skipTraversal: true);

  /// Where the hero artwork's provider lands once built (see [_awaitArtwork]).
  @visibleForTesting
  KImageSlot get artworkSlot => _artwork;

  bool get _autoPlayPending => _autoPlayTimer != null || _autoPlayFiring;

  /// Starts the launch as soon as the page may autoplay (settled, usable, not
  /// cancelled); stops a countdown that no longer applies.
  void _syncAutoPlay() {
    if (_autoPlayFiring) return;
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
    if (!_autoPlayArmed || widget.onAutoPlay == null || !widget.autoPlayReady) return;
    _autoPlayTimer = Timer(Duration.zero, () => unawaited(_fireAutoPlay()));
  }

  AppLifecycleListener? _lifecycle;

  void _cancelAutoPlay() {
    _autoPlayArmed = false;
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
  }

  bool _onAnyKey(KeyEvent event) {
    // Any press while the launch is pending is the viewer taking the page:
    // leave it alone (a global handler, since the focused button consumes the
    // key before any ancestor sees it).
    if (event is KeyDownEvent && _autoPlayPending && _autoPlayArmed) _cancelAutoPlay();
    return false;
  }

  /// Any button the user picks (Play, Trailer, ⋯, Watched…) is a choice made on
  /// the page: the autoplay must not start behind it or after coming back.
  VoidCallback _choosing(VoidCallback onSelect) => () {
    _cancelAutoPlay();
    onSelect();
  };

  void _onLifecycle(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancelAutoPlay();
  }

  /// Focus left the page while the launch waits: a menu, panel or route took it.
  void _onGuardFocus() {
    if (!_guard.hasFocus && _autoPlayFiring && _autoPlayArmed) _cancelAutoPlay();
  }

  bool get _pageOwnsFocus => ModalRoute.of(context)?.isCurrent != false && _guard.hasFocus;

  /// Resolves once the hero artwork has loaded, or after [KinoraTvDetail.artworkWait]
  /// (also when there is nothing to wait for: no artwork, or none that can load).
  Future<void> _awaitArtwork() async {
    final provider = _artwork.current;
    if (provider == null) return;
    final done = Completer<bool>();
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, synchronous) {
        if (!done.isCompleted) done.complete(synchronous);
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(true);
      },
    );
    stream.addListener(listener);
    try {
      final synchronous = await done.future.timeout(widget.artworkWait, onTimeout: () => true);
      // Loaded just now: the widget's own fade-in is still running.
      if (!synchronous) await Future<void>.delayed(const Duration(milliseconds: 260));
    } finally {
      stream.removeListener(listener);
    }
  }

  Future<void> _fireAutoPlay({int focusRetries = 0}) async {
    _autoPlayTimer = null;
    final play = widget.onAutoPlay;
    if (!mounted || !_autoPlayArmed || play == null || !widget.autoPlayReady) return;
    final scrolled = _scroll.hasClients && _scroll.offset > 1;
    if (ModalRoute.of(context)?.isCurrent == false || scrolled) {
      _cancelAutoPlay();
      return;
    }
    // The page's focus lands a frame after it settles; a panel or menu that
    // owns it instead cancels the visit.
    if (!_guard.hasFocus) {
      if (focusRetries >= 10) {
        _cancelAutoPlay();
        return;
      }
      _autoPlayTimer = Timer(
        const Duration(milliseconds: 50),
        () => unawaited(_fireAutoPlay(focusRetries: focusRetries + 1)),
      );
      return;
    }
    _autoPlayFiring = true;
    _guard.addListener(_onGuardFocus);
    PlayerIntro? intro;
    try {
      await _awaitArtwork();
      if (!mounted || !_autoPlayArmed || !_pageOwnsFocus || (_scroll.hasClients && _scroll.offset > 1)) return;
      intro = await _captureIntro();
      if (!mounted || !_autoPlayArmed || !_pageOwnsFocus || (_scroll.hasClients && _scroll.offset > 1)) {
        intro?.dispose();
        return;
      }
      // One attempt per visit: never again after coming back from the player.
      _cancelAutoPlay();
      await play(intro);
    } finally {
      _autoPlayFiring = false;
      if (mounted) _guard.removeListener(_onGuardFocus);
      // The player disposes its stills; this covers a launch that never opened one.
      final leftEarly = intro?.leftEarly ?? false;
      intro?.dispose();
      // Left during the intro: the viewer is back on the page and Play is where they expect to be.
      if (leftEarly) _focusPlayWhenBack();
    }
  }

  void _focusPlayWhenBack() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      focusInitial();
    });
  }

  /// Stills of the hero: artwork with its scrims, and the logo / text / buttons.
  Future<PlayerIntro?> _captureIntro() async {
    ui.Image? backdrop;
    ui.Image? foreground;
    try {
      final back = _backdropKey.currentContext?.findRenderObject();
      final front = _foregroundKey.currentContext?.findRenderObject();
      if (back is! RenderRepaintBoundary || front is! RenderRepaintBoundary) return null;
      // Canvas pixels at most: what the TV actually shows, never a 4K copy.
      final ratio = MediaQuery.devicePixelRatioOf(context).clamp(0.5, 1.0);
      backdrop = await back.toImage(pixelRatio: ratio);
      foreground = await front.toImage(pixelRatio: ratio);
      return PlayerIntro(backdrop: backdrop, foreground: foreground);
    } catch (_) {
      backdrop?.dispose();
      foreground?.dispose();
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _nav.nudge = _nudge;
    _scroll.addListener(_onScrolled);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncAutoPlay();
    });
  }

  void _onScrolled() {
    if (_autoPlayArmed && _scroll.offset > 1) _cancelAutoPlay();
  }

  @override
  void didUpdateWidget(KinoraTvDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoPlayReady != widget.autoPlayReady ||
        (oldWidget.onAutoPlay == null) != (widget.onAutoPlay == null)) {
      _syncAutoPlay();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _lifecycle?.dispose();
    _autoPlayTimer?.cancel();
    _guard.dispose();
    _nav.cancel();
    for (final row in _rows.values) {
      row.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _nudge(int dir) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo((_scroll.offset + dir * 500).clamp(0.0, _scroll.position.maxScrollExtent));
  }

  /// Focus the play capsule (the page's first stop).
  bool focusInitial() => _row('actions').focusAt(0);

  /// Rows whose cards are known before the lazy list builds them.
  final Map<KTvFocusTarget, int> _declared = {};

  /// Whether [target] holds something focusable: declared by the page for the
  /// lazily built rows, read off the row itself for the hero's.
  bool _hasCards(KTvFocusTarget target) {
    final declared = _declared[target];
    if (declared != null) return declared > 0;
    return target is KTvRowFocus ? target.count > 0 : true;
  }

  bool _isHeroRow(KTvFocusTarget target) =>
      identical(target, _rows['back']) || identical(target, _rows['actions']) || identical(target, _rows['more']);

  void _heroFocus(bool focused) {
    if (!focused || !_scroll.hasClients || _scroll.offset <= 0) return;
    unawaited(KMotion.scrollTo(_scroll, 0, duration: KMotion.d(context, const Duration(milliseconds: 250))));
  }

  MediaServerClient? _clientFor(MediaItem item) => widget.clientFor?.call(item) ?? widget.client;

  // ---------------------------------------------------------------- panels ---

  void _openSynopsis() {
    _cancelAutoPlay();
    final more = widget.onMoreInfo;
    if (more != null) {
      more();
      return;
    }
    final item = widget.item;
    final text = '${widget.synopsisLead ?? ''}${widget.synopsis ?? ''}';
    final subtitle = [item.displayTitle, if (item.year != null) item.year.toString()].join(' · ');
    unawaited(
      showKTvSidePanel<void>(
        context,
        builder: (panelContext) => KTvPanelScaffold(
          title: widget.synopsisTitle ?? t.discover.overview,
          subtitle: subtitle,
          body: Text(
            text,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 26, height: 1.5, color: Color(0xEBFFFFFF)),
          ),
          footer: KTvPanelButton(
            label: t.common.close,
            autofocus: true,
            onSelect: () => Navigator.of(panelContext).maybePop(),
          ),
        ),
      ),
    );
  }

  void _openPlaybackChoice() {
    _cancelAutoPlay();
    final choice = widget.playbackChoice;
    if (choice == null) return;
    unawaited(
      showKTvSidePanel<void>(
        context,
        builder: (panelContext) => KTvPanelScaffold(
          title: t.kinoraDetail.playInTitle,
          subtitle: t.kinoraDetail.playInSubtitle,
          body: KPlaybackChoiceSections(
            choice: choice,
            onQualityPicked: () {
              if (ModalRoute.isCurrentOf(panelContext) ?? false) Navigator.of(panelContext).pop();
            },
          ),
          footer: KTvPanelButton(
            label: t.common.close,
            primary: false,
            onSelect: () => Navigator.of(panelContext).maybePop(),
          ),
        ),
      ),
    );
  }

  Future<void> _openSeasons() async {
    _cancelAutoPlay();
    final seasons = widget.seasons;
    final selected = widget.selectedSeason.clamp(0, seasons.isEmpty ? 0 : seasons.length - 1);
    final picked = await showKTvSidePanel<int>(
      context,
      builder: (panelContext) => KTvPanelScaffold(
        title: t.kinoraDetail.seasons,
        body: KTvListGroup(
          children: [
            for (final (i, season) in seasons.indexed)
              KTvListRow(
                key: ValueKey('ktv-season-$i'),
                label: season.label,
                value: season.count,
                selected: i == selected,
                autofocus: i == selected,
                onSelect: () => Navigator.of(panelContext).pop(i),
              ),
          ],
        ),
        footer: KTvPanelButton(
          label: t.common.close,
          primary: false,
          onSelect: () => Navigator.of(panelContext).maybePop(),
        ),
      ),
    );
    if (picked != null && picked != widget.selectedSeason) widget.onSelectSeason?.call(picked);
  }

  // ------------------------------------------------------------------ hero ---

  Widget _backdrop(Size size) {
    final item = widget.item;
    final paths = widget.backdropPath != null
        ? [widget.backdropPath!]
        : item.heroArtCandidates(containerAspectRatio: size.width / size.height);
    if (paths.isEmpty) return const ColoredBox(color: KColors.surface);
    // Requested at the size it is shown: the canvas' 1920 x height.
    return OptimizedMediaImage(
      client: widget.client,
      heroImageSlot: _artwork,
      imagePath: paths.first,
      width: size.width,
      height: size.height,
      imageType: ImageType.art,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => const ColoredBox(color: KColors.surface),
      errorWidget: (_, _, _) => const ColoredBox(color: KColors.surface),
    );
  }

  Widget _title(BuildContext context) {
    if (widget.logo != null) return widget.logo!;
    return Text(
      widget.item.displayTitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 112,
        fontWeight: FontWeight.w800,
        height: 1,
        letterSpacing: -4,
        color: KColors.text,
        shadows: [Shadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 4))],
      ),
    );
  }

  Widget _heroContent(BuildContext context) {
    final actionsRow = _row('actions');
    final moreRow = _row('more');
    final choice = widget.playbackChoice;
    final synopsis = widget.synopsis;
    return SizedBox(
      width: 980,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900, maxHeight: 230), child: _title(context)),
          const SizedBox(height: 34),
          Text(
            widget.kindLabel.toUpperCase(),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.5,
              color: Color(0xB3FFFFFF),
            ),
          ),
          if (widget.metaLine != null && widget.metaLine!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              widget.metaLine!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 26,
                fontWeight: FontWeight.w500,
                color: Color(0xCCFFFFFF),
              ),
            ),
          ],
          if (widget.badges.isNotEmpty) ...[
            const SizedBox(height: 22),
            Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: widget.badges),
          ],
          // KTvFocusable bleed: the ring and the 1.06 scale need room around the row.
          const SizedBox(height: 38 - 8),
          KTvRowHost(
            focus: actionsRow,
            nav: _nav,
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[?choice]),
              builder: (context, _) {
                final hasQuality = choice != null && choice.available;
                final qualityOffset = hasQuality ? 2 : 1;
                actionsRow.count = qualityOffset + widget.actions.length;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      KTvPlayCapsule(
                        index: 0,
                        autofocus: true,
                        label: widget.playLabel,
                        progress: widget.progress,
                        remaining: widget.remaining,
                        onSelect: _choosing(widget.onPlay),
                        onFocusChange: _heroFocus,
                      ),
                      if (hasQuality) ...[
                        const SizedBox(width: 22),
                        KTvCircleButton(
                          key: const ValueKey('ktv-quality-button'),
                          index: 1,
                          icon: Symbols.tune_rounded,
                          text: choice.label,
                          label: t.kinoraDetail.qualityButton(label: choice.label ?? t.videoControls.qualityOriginal),
                          onSelect: _choosing(_openPlaybackChoice),
                          onFocusChange: _heroFocus,
                        ),
                      ],
                      for (final (i, action) in widget.actions.indexed) ...[
                        const SizedBox(width: 22),
                        action.wrap?.call(_actionButton(i + qualityOffset, action)) ??
                            _actionButton(i + qualityOffset, action),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          if (synopsis != null && synopsis.isNotEmpty) ...[
            const SizedBox(height: 26),
            KTvRowHost(
              focus: moreRow,
              nav: _nav,
              child: KTvClampedSynopsis(
                text: synopsis,
                lead: widget.synopsisLead,
                moreLabel: t.kinoraDetail.more,
                onHasMore: (has) {
                  moreRow.count = has ? 1 : 0;
                  if (has != _hasMore) {
                    // Only the nav's view of the row changes; no rebuild needed.
                    _hasMore = has;
                  }
                },
                moreBuilder: (context) =>
                    KTvMoreLink(label: t.kinoraDetail.more, onSelect: _openSynopsis, onFocusChange: _heroFocus),
              ),
            ),
          ] else
            KTvRowHost(focus: moreRow..count = 0, nav: _nav, child: const SizedBox.shrink()),
        ],
      ),
    );
  }

  Widget _actionButton(int index, KTvDetailAction action) => KTvCircleButton(
    index: index,
    icon: action.icon,
    label: action.label,
    fill: action.fill,
    onSelect: _choosing(action.onSelect),
    onFocusChange: _heroFocus,
  );

  Widget _hero(BuildContext context, Size size) {
    final backRow = _row('back')..count = 1;
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            key: _backdropKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _backdrop(size),
                if (widget.heroTrailerBuilder != null) widget.heroTrailerBuilder!(context, _scroll, size.height),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [Color(0xE0000000), Color(0x8C000000), Color(0x00000000)],
                      stops: [0, 0.45, 0.8],
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x8C000000), Color(0x00000000), Color(0x00000000), Color(0xFF000000)],
                      stops: [0, 0.2, 0.55, 1],
                    ),
                  ),
                ),
              ],
            ),
          ),
          RepaintBoundary(
            key: _foregroundKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: KTv.barTop - 8,
                  left: KTv.padH - 8,
                  child: KTvRowHost(
                    focus: backRow,
                    nav: _nav,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: KTvBackButton(
                        label: MaterialLocalizations.of(context).backButtonTooltip,
                        onSelect: widget.onBack,
                        onFocusChange: _heroFocus,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: KTv.padH,
                  top: 250 - 80,
                  child: widget.loading ? const KTvDetailHeroSkeleton() : _heroContent(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ rows ---

  List<(String, KTvFocusTarget, WidgetBuilder)> _rowSpecs() {
    final specs = <(String, KTvFocusTarget, WidgetBuilder)>[];
    void add(String id, WidgetBuilder builder) => specs.add((id, _row(id), builder));
    final item = widget.item;

    if (widget.seasons.isNotEmpty) {
      add('season', (context) {
        final focus = _row('season')..count = 1;
        final index = widget.selectedSeason.clamp(0, widget.seasons.length - 1);
        final season = widget.seasons[index];
        return KTvRowHost(
          focus: focus,
          nav: _nav,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KTv.padH, KTv.sectionGap - 8, 0, KTv.focusBleed),
            child: KTvSeasonCapsule(
              label: season.label,
              count: season.count,
              onSelect: widget.seasons.length > 1 ? _openSeasons : null,
            ),
          ),
        );
      });
    }
    final episodes = widget.episodes;
    if (widget.seasons.isNotEmpty || widget.episodesTitle != null) {
      add('episodes', (context) {
        final focus = _row('episodes');
        if (widget.episodesLoading) {
          focus.count = 0;
          return KTvRowHost(focus: focus, nav: _nav, child: const KTvRowSkeleton(wide: true, topGap: 8));
        }
        if (episodes == null || episodes.isEmpty) {
          focus.count = 0;
          return KTvRowHost(
            focus: focus,
            nav: _nav,
            child: SizedBox(
              height: 200,
              child: Center(
                child: Text(
                  t.messages.noEpisodesFoundGeneral,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 24, color: Color(0x8CFFFFFF)),
                ),
              ),
            ),
          );
        }
        focus.slot = kTvEpisodeW + KTv.cardGap;
        return KTvCardRow(
          // A new season is a new list: it starts at its first episode.
          key: ValueKey('episodes-${widget.selectedSeason}'),
          focus: focus,
          nav: _nav,
          topGap: widget.seasons.isNotEmpty ? 8 : KTv.sectionGap,
          title: widget.seasons.isNotEmpty ? null : widget.episodesTitle,
          itemCount: episodes.length,
          cardHeight: kTvEpisodeH,
          itemExtent: kTvEpisodeW,
          itemBuilder: (context, i) => KTvEpisodeCard(
            episode: episodes[i],
            client: _clientFor(episodes[i]),
            index: i,
            isNext: widget.nextEpisodeId != null && episodes[i].id == widget.nextEpisodeId,
            hideSpoilers: widget.hideSpoilers,
            onSelect: () => widget.onPlayEpisode?.call(episodes[i]),
          ),
        );
      });
    }
    if (widget.extras.isNotEmpty) {
      add('extras', (context) {
        final extras = widget.extras;
        _row('extras').slot = kTvExtraW + KTv.cardGap;
        return KTvCardRow(
          focus: _row('extras'),
          nav: _nav,
          title: t.discover.extras,
          itemCount: extras.length,
          cardHeight: kTvExtraH,
          itemExtent: kTvExtraW,
          itemBuilder: (context, i) => KTvExtraCard(
            item: extras[i],
            client: _clientFor(extras[i]),
            index: i,
            kind: widget.extraKind?.call(extras[i]) ?? t.common.mediaKind.clip,
            onSelect: () => widget.onPlayExtra?.call(extras[i]),
          ),
        );
      });
    }
    if (widget.cast.isNotEmpty) {
      add('cast', (context) {
        final cast = widget.cast;
        _row('cast').slot = KTvCastCard.photo + KTv.cardGap;
        return KTvCardRow(
          focus: _row('cast'),
          nav: _nav,
          title: t.kinoraDetail.castAndCrew,
          itemCount: cast.length,
          cardHeight: KTvCastCard.height,
          itemExtent: KTvCastCard.photo,
          itemBuilder: (context, i) =>
              KTvCastCard(entry: cast[i], client: widget.client, index: i, onSelect: () => widget.onCast?.call(i)),
        );
      });
    }
    final seen = <String>{};
    for (final hub in widget.related) {
      if (hub.items.isEmpty) continue;
      var id = 'hub:${hub.serverId ?? ''}:${hub.identifier ?? hub.id}';
      if (!seen.add(id)) id = '$id#${seen.length}';
      add(id, (context) {
        final items = hub.items;
        final wide = items.every((i) => i.kind == MediaKind.episode);
        _row(id).slot = (wide ? KTv.wideCardW : kTvRelatedW) + KTv.cardGap;
        return KTvCardRow(
          focus: _row(id),
          nav: _nav,
          title: hub.title,
          itemCount: items.length,
          cardHeight: wide ? KTv.wideCardH : kTvRelatedH,
          itemExtent: wide ? KTv.wideCardW : kTvRelatedW,
          itemBuilder: (context, i) => wide
              ? KTvMediaCard(
                  item: items[i],
                  client: _clientFor(items[i]),
                  index: i,
                  wide: true,
                  onSelect: () => widget.onOpen?.call(items[i]),
                )
              : KTvRelatedCard(
                  item: items[i],
                  client: _clientFor(items[i]),
                  index: i,
                  onSelect: () => widget.onOpen?.call(items[i]),
                ),
        );
      });
    }
    if (widget.infoCards.isNotEmpty) {
      add('info', (context) {
        final cards = widget.infoCards;
        _row('info').slot = KTvInfoCard.width + KTv.cardGap;
        return KTvCardRow(
          focus: _row('info'),
          nav: _nav,
          title: t.kinoraDetail.information,
          itemCount: cards.length,
          cardHeight: KTvInfoCard.height,
          itemExtent: KTvInfoCard.width,
          itemBuilder: (context, i) => KTvInfoCard(card: cards[i], index: i, onSelect: _openSynopsis),
        );
      });
    }
    _declared.clear();
    final episodeList = widget.episodes;
    if (widget.seasons.isNotEmpty) _declared[_row('season')] = 1;
    if (widget.seasons.isNotEmpty || widget.episodesTitle != null) {
      _declared[_row('episodes')] = widget.episodesLoading || episodeList == null ? 0 : episodeList.length;
    }
    if (widget.extras.isNotEmpty) _declared[_row('extras')] = widget.extras.length;
    if (widget.cast.isNotEmpty) _declared[_row('cast')] = widget.cast.length;
    for (final spec in specs) {
      if (spec.$1.startsWith('hub:')) _declared[spec.$2] = 1;
    }
    if (widget.infoCards.isNotEmpty) _declared[_row('info')] = widget.infoCards.length;
    // Rows that left take their focus memory with them.
    final live = {'back', 'actions', 'more', for (final spec in specs) spec.$1};
    for (final id in _rows.keys.where((id) => !live.contains(id)).toList()) {
      _rows.remove(id)?.dispose();
    }
    assert(item.id.isNotEmpty || true);
    return specs;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final specs = _rowSpecs();
    _nav.targets = [_row('back'), _row('actions'), _row('more'), for (final spec in specs) spec.$2];
    return Focus(
      focusNode: _guard,
      child: ColoredBox(
        color: KColors.bg,
        child: CustomScrollView(
          controller: _scroll,
          scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
          slivers: [
            SliverToBoxAdapter(child: _hero(context, size)),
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
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }
}
