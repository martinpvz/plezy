import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent;
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../screens/video_player/player_intro.dart';
import '../../detail/detail_traits.dart';
import '../../detail/playback_choice.dart';
import '../../home/image_slot.dart';
import '../tv_baked_art.dart';
import '../tv_focus.dart';
import '../tv_page_route.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_skeletons.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_tokens.dart';
import 'tv_detail_episodes.dart';
import 'tv_detail_info.dart';
import 'tv_detail_parts.dart';
import 'tv_detail_widgets.dart';

/// The Kinora movie / series page on a TV (Detalle.dc.html and Serie.dc.html):
/// Netflix-style and minimal, ONE screen with no scrolling. The artwork is
/// full bleed with a scrim only on the left and the bottom; bottom left, the
/// logo (or the title in big type), the meta line, the quality badges, the
/// synopsis (three lines) and the action row: the white play pill, then round
/// icon-only buttons (Temporadas y episodios, Mi lista, visto, Tráiler y
/// extras, Calidad, Más información, ⋯). The focused icon becomes a white
/// circle with its name in a tooltip above it.
///
/// Everything else lives on screens of its own, opened from the action row:
/// [KTvInfoScreen] (Más info, Reparto y créditos, Archivo y pistas) and
/// [KTvEpisodesScreen] (Temporadas y episodios). They are routes above the
/// page, fed live by this widget; Back returns to the button that opened them.
///
/// Data-less like [KinoraTvHome]: [MediaDetailScreen] owns the data, the
/// playback and the navigation, and hands over plain values and callbacks.
/// Drawn at canvas size: put it in a [KTvCanvas].
///
/// The content autoplays when the page settles ([onAutoPlay]): the player takes
/// over with stills of this page and dissolves them. A key press, the focus
/// leaving, a choice on the page or a screen above it cancels that.
///
/// Performance: no blur, one static backdrop requested at the canvas size, no
/// scrolling list, focus only touches the focused button.
class KinoraTvDetail extends StatefulWidget {
  const KinoraTvDetail({
    super.key,
    required this.item,
    required this.client,
    required this.playLabel,
    required this.onPlay,
    this.logo,
    this.logoSlot,
    this.metaParts = const [],
    this.contentRating,
    this.badges = const [],
    this.progress,
    this.actions = const [],
    this.trailingActions = const [],
    this.synopsis,
    this.directors = const [],
    this.traits = KMediaTraits.empty,
    this.extras = const [],
    this.extraKind,
    this.onPlayExtra,
    this.seasons = const [],
    this.selectedSeason = 0,
    this.onSelectSeason,
    this.episodes,
    this.directEpisodes = false,
    this.episodesLoading = false,
    this.episodesFailed = false,
    this.onRetryEpisodes,
    this.nextEpisodeId,
    this.onPlayEpisode,
    this.onLoadMoreEpisodes,
    this.hideSpoilers = false,
    this.cast = const [],
    this.onCast,
    this.clientFor,
    this.loading = false,
    this.backdropPath,
    this.heroTrailerBuilder,
    this.onAutoPlay,
    this.playbackChoice,
    this.autoPlayReady = false,
    this.artworkWait = const Duration(milliseconds: 1500),
    this.revealContent = true,
  });

  final MediaItem item;
  final MediaServerClient? client;

  /// The clear logo (or the title as a [Widget]); null draws the title in big bold type.
  final Widget? logo;

  /// Optional image slot for [logo], awaited with artwork before autoplay capture.
  final KImageSlot? logoSlot;

  /// "Película", "Misterio", "2024", "2 h 08 min": joined with bullets.
  final List<String> metaParts;

  /// "PG-13": the last item of the meta line, and the Clasificación of Más info.
  final String? contentRating;

  /// The quality / format badges row.
  final List<Widget> badges;

  /// "Reproducir" / "Continuar" / "Continuar T1: E3" / "Ver T1: E1".
  final String playLabel;

  /// Resume progress (0..1) drawn inside the pill; null when not in progress.
  final double? progress;
  final VoidCallback onPlay;

  /// Round buttons after Temporadas y episodios: Mi lista, visto.
  final List<KTvDetailAction> actions;

  /// Round buttons at the end of the row: the trailer's sound, ⋯.
  final List<KTvDetailAction> trailingActions;

  /// The full synopsis (the page shows three lines of it).
  final String? synopsis;

  /// Dirección of Más info.
  final List<String> directors;

  /// What the file really has: the video / audio / subtitle info of Archivo y pistas.
  final KMediaTraits traits;

  /// Trailers and extras behind their round button; empty: no button.
  final List<MediaItem> extras;
  final String Function(MediaItem extra)? extraKind;
  final void Function(MediaItem extra)? onPlayExtra;

  /// A series' seasons; empty for a movie (or when its episodes are direct).
  final List<KTvSeasonOption> seasons;
  final int selectedSeason;
  final ValueChanged<int>? onSelectSeason;

  /// The episodes of the selected season (null: none / not loaded).
  final List<MediaItem>? episodes;

  /// The episodes are the page's own (a season, or a show without season rows): the
  /// episodes button shows up without season tabs.
  final bool directEpisodes;
  final bool episodesLoading;

  /// The seasons or the selected season's episodes failed to load (not "there are none"): the episodes
  /// button stays and the screen offers [onRetryEpisodes].
  final bool episodesFailed;
  final VoidCallback? onRetryEpisodes;

  /// The episode Play would start: the episodes screen opens on it.
  final String? nextEpisodeId;
  final void Function(MediaItem episode)? onPlayEpisode;

  /// Asks for the next page of [episodes]: called as focus nears the end of the row (a season or a show
  /// of more than one page of episodes), as often as that happens, so it must ignore a call with nothing
  /// more to load or a page already on its way.
  final VoidCallback? onLoadMoreEpisodes;
  final bool hideSpoilers;

  final List<KTvCastEntry> cast;
  final ValueChanged<int>? onCast;
  final MediaServerClient? Function(MediaItem item)? clientFor;

  /// The record is still on its way: a skeleton where the content goes.
  final bool loading;

  /// Overrides the backdrop picked from the item.
  final String? backdropPath;

  /// Optional auto-playing trailer video layered over the backdrop.
  final Widget Function(BuildContext context, ScrollController scroll, double heroHeight)? heroTrailerBuilder;

  /// Starts the page's content (what Play plays) with [PlayerIntro] stills of
  /// this page for the player to dissolve; completes when the player is left.
  /// Null: no autoplay (setting off, nothing playable, phone).
  final Future<void> Function(PlayerIntro? intro)? onAutoPlay;

  /// The page has settled: route transition done, data loaded, item playable.
  final bool autoPlayReady;

  /// What Play will start (version / quality, picked for this visit): drives
  /// the round quality button and its side panel. Null: no button.
  final KPlaybackChoice? playbackChoice;

  /// The longest [onAutoPlay] waits for the hero artwork to load before the
  /// stills are captured; it starts anyway after that.
  final Duration artworkWait;

  /// False while the route that opened the page is still landing: only the
  /// backdrop is drawn (the text, the badges and the buttons are not even built,
  /// so none of their work lands in the transition's frames); true brings them
  /// in with a short fade of their own small area. Pages built outside a
  /// transition pass true (the default) and show everything at once.
  final bool revealContent;

  bool get hasEpisodesScreen => seasons.isNotEmpty || directEpisodes || episodesFailed;

  @override
  State<KinoraTvDetail> createState() => KinoraTvDetailState();
}

class KinoraTvDetailState extends State<KinoraTvDetail> with SingleTickerProviderStateMixin {
  final KTvRowFocus _actionsRow = KTvRowFocus(debugLabel: 'actions');
  final KTvNav _nav = KTvNav();

  /// Only for [KinoraTvDetail.heroTrailerBuilder]: the page does not scroll.
  final ScrollController _scroll = ScrollController();

  /// The widget as the screens above the page see it (they are fed from here,
  /// so a season switch or a refreshed item reaches them).
  late final ValueNotifier<KinoraTvDetail> _live = ValueNotifier<KinoraTvDetail>(widget);
  int _screensOpen = 0;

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
  final GlobalKey<KTvBakedArtState> _bakeKey = GlobalKey<KTvBakedArtState>(debugLabel: 'ktv-detail-bake');
  final KImageSlot _artwork = KImageSlot();

  /// The foreground's own fade (text, badges, buttons): 1 whenever the page is
  /// not being revealed, so a settled page has no opacity layer at all.
  late final AnimationController _foregroundFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: widget.revealContent ? 1 : 0,
  );
  Animation<double>? _routeAnimation;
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

  /// Resolves once [slot]'s image has loaded (and finished its fade-in), or
  /// after [KinoraTvDetail.artworkWait]. Resolves immediately when null/empty.
  Future<void> _awaitImageSlot(KImageSlot? slot) async {
    final provider = slot?.current;
    if (provider == null) return;
    final done = Completer<bool>();
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, synchronous) {
        info.dispose();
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

  /// Resolves once the hero artwork has loaded, or after [KinoraTvDetail.artworkWait].
  Future<void> _awaitArtwork() => _awaitImageSlot(_artwork);

  /// Waits until the foreground fade-in (title/logo/buttons) reaches 100%
  /// opacity so the captured intro still never freezes half-faded controls.
  Future<void> _awaitForegroundReveal() async {
    if (!mounted || _foregroundFade.value >= 1.0) return;
    final done = Completer<void>();
    void onFade() {
      if (_foregroundFade.value >= 1.0 && !done.isCompleted) done.complete();
    }

    _foregroundFade.addListener(onFade);
    try {
      if (_foregroundFade.value >= 1.0 && !done.isCompleted) done.complete();
      await done.future.timeout(const Duration(milliseconds: 300), onTimeout: () {});
    } finally {
      if (mounted) _foregroundFade.removeListener(onFade);
    }
  }

  Future<void> _fireAutoPlay({int focusRetries = 0}) async {
    _autoPlayTimer = null;
    final play = widget.onAutoPlay;
    if (!mounted || !_autoPlayArmed || play == null || !widget.autoPlayReady) return;
    if (ModalRoute.of(context)?.isCurrent == false) {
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
      await Future.wait([
        _awaitArtwork(),
        if (widget.logoSlot != null) _awaitImageSlot(widget.logoSlot),
        _awaitForegroundReveal(),
      ]);
      if (!mounted || !_autoPlayArmed || !_pageOwnsFocus) return;
      intro = await _captureIntro();
      if (!mounted || !_autoPlayArmed || !_pageOwnsFocus) {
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
  /// The artwork's still is the page's baked backdrop when there is one (a
  /// clone of the same bitmap: free), otherwise the backdrop layer is rendered.
  Future<PlayerIntro?> _captureIntro() async {
    ui.Image? backdrop;
    ui.Image? foreground;
    try {
      final front = _foregroundKey.currentContext?.findRenderObject();
      if (front is! RenderRepaintBoundary) return null;
      // Canvas pixels at most: what the TV actually shows, never a 4K copy.
      final ratio = MediaQuery.devicePixelRatioOf(context).clamp(0.5, 1.0);
      final bake = _bakeKey.currentState;
      if (bake != null) {
        await bake.whenBaked();
        backdrop = bake.image?.clone();
      }
      if (backdrop == null) {
        final back = _backdropKey.currentContext?.findRenderObject();
        if (back is! RenderRepaintBoundary) return null;
        backdrop = await back.toImage(pixelRatio: ratio);
      }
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
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncAutoPlay();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = KTvRouteRevealScope.maybeOf(context)?.route;
    if (!identical(route, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteStatus);
      _routeAnimation = route?..addStatusListener(_onRouteStatus);
    }
  }

  /// Going back: the text leaves at once, the backdrop with the route.
  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse && mounted) {
      _foregroundFade.animateBack(0, duration: KMotion.d(context, const Duration(milliseconds: 100)));
    }
  }

  @override
  void didUpdateWidget(KinoraTvDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.revealContent && widget.revealContent) {
      if (KMotion.reduced(context)) {
        _foregroundFade.value = 1;
      } else {
        unawaited(_foregroundFade.forward(from: 0));
      }
    } else if (oldWidget.revealContent && !widget.revealContent) {
      _foregroundFade.value = 0;
    }
    if (oldWidget.autoPlayReady != widget.autoPlayReady ||
        (oldWidget.onAutoPlay == null) != (widget.onAutoPlay == null)) {
      _syncAutoPlay();
    }
    if (_screensOpen == 0) {
      _live.value = widget;
    } else {
      // A screen above listens: it is not in this build's scope, tell it after the frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _live.value = widget;
      });
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _foregroundFade.dispose();
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _lifecycle?.dispose();
    _autoPlayTimer?.cancel();
    _guard.dispose();
    _actionsRow.dispose();
    _scroll.dispose();
    _live.dispose();
    super.dispose();
  }

  /// Focus the play pill (the page's first stop).
  bool focusInitial() => _actionsRow.focusAt(0);

  // --------------------------------------------------------------- screens ---

  Future<void> _pushScreen(Widget Function(ValueListenable<KinoraTvDetail> live) build) async {
    _cancelAutoPlay();
    _live.value = widget;
    _screensOpen++;
    try {
      await Navigator.of(context).push<void>(kTvDetailRoute<void>(builder: (_) => build(_live)));
    } finally {
      _screensOpen--;
    }
  }

  void _openInfo() => unawaited(_pushScreen((live) => KTvInfoScreen(detail: live)));

  void _openEpisodes() => unawaited(_pushScreen((live) => KTvEpisodesScreen(detail: live)));

  Future<void> _openExtras() async {
    _cancelAutoPlay();
    final extras = widget.extras;
    if (extras.length == 1) {
      widget.onPlayExtra?.call(extras.first);
      return;
    }
    final picked = await showKTvSidePanel<int>(
      context,
      builder: (panelContext) => KTvPanelScaffold(
        title: t.tvDetail.extrasButton,
        body: KTvListGroup(
          children: [
            for (final (i, extra) in extras.indexed)
              KTvListRow(
                key: ValueKey('ktv-extra-$i'),
                label: extra.displayTitle,
                value: widget.extraKind?.call(extra) ?? t.tvDetail.extraKind,
                autofocus: i == 0,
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
    if (picked != null && picked >= 0 && picked < extras.length) widget.onPlayExtra?.call(extras[picked]);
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

  // ---------------------------------------------------------------- content ---

  /// Widest the title may be, and the sizes a text title steps down through.
  static const double _titleWidth = 900;
  static const List<double> _titleSizes = [104, 80, 64];

  TextStyle _titleStyle(double size) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: FontWeight.w800,
    height: 1,
    letterSpacing: -3,
    color: KColors.text,
    shadows: const [Shadow(color: Color(0x73000000), blurRadius: 30, offset: Offset(0, 6))],
  );

  /// The biggest size of [_titleSizes] at which [title] fits on one line; the
  /// smallest one (then up to two lines) when none does.
  double _titleSizeFor(String title, TextScaler scaler, TextDirection direction) {
    for (final size in _titleSizes) {
      final painter = TextPainter(
        text: TextSpan(text: title, style: _titleStyle(size)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout(maxWidth: _titleWidth);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) return size;
    }
    return _titleSizes.last;
  }

  Widget _title(BuildContext context) {
    if (widget.logo != null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _titleWidth, maxHeight: 190),
        child: widget.logo!,
      );
    }
    final title = widget.item.displayTitle;
    final size = _titleSizeFor(title, MediaQuery.textScalerOf(context), Directionality.of(context));
    return SizedBox(
      width: _titleWidth,
      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _titleStyle(size)),
    );
  }

  Widget _metaLine() {
    final parts = [...widget.metaParts, if (widget.contentRating != null) widget.contentRating!];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, part) in parts.indexed) ...[
            if (i > 0)
              const TextSpan(
                text: '   •   ',
                style: TextStyle(color: Color(0x8CFFFFFF)),
              ),
            TextSpan(text: part),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w700, color: KColors.text),
    );
  }

  /// The action row: the pill and every round button, in order.
  Widget _actionRow() {
    final choice = widget.playbackChoice;
    return KTvRowHost(
      focus: _actionsRow,
      nav: _nav,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[?choice]),
        builder: (context, _) {
          final buttons = <Widget Function(int index)>[
            (i) => KTvPrimaryPill(
              index: i,
              autofocus: true,
              label: widget.playLabel,
              progress: widget.progress,
              onSelect: _choosing(widget.onPlay),
            ),
            if (widget.hasEpisodesScreen)
              (i) => KTvIconButton(
                key: const ValueKey('ktv-episodes-button'),
                index: i,
                icon: Symbols.video_library_rounded,
                label: t.tvDetail.episodesButton,
                onSelect: _choosing(_openEpisodes),
              ),
            for (final action in widget.actions) (i) => _actionButton(i, action),
            if (widget.extras.isNotEmpty)
              (i) => KTvIconButton(
                key: const ValueKey('ktv-extras-button'),
                index: i,
                icon: Symbols.movie_rounded,
                label: t.tvDetail.extrasButton,
                onSelect: _choosing(_openExtras),
              ),
            if (choice != null && choice.available)
              (i) => KTvIconButton(
                key: const ValueKey('ktv-quality-button'),
                index: i,
                icon: Symbols.tune_rounded,
                text: choice.label,
                label: t.kinoraDetail.qualityButton(label: choice.label ?? t.videoControls.qualityOriginal),
                onSelect: _choosing(_openPlaybackChoice),
              ),
            (i) => KTvIconButton(
              key: const ValueKey('ktv-info-button'),
              index: i,
              icon: Symbols.info_rounded,
              label: t.tvDetail.moreInfoButton,
              onSelect: _choosing(_openInfo),
            ),
            for (final action in widget.trailingActions) (i) => _actionButton(i, action),
          ];
          _actionsRow.count = buttons.length;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, build) in buttons.indexed) ...[
                if (i == 1) const SizedBox(width: 16) else if (i > 1) const SizedBox(width: 14),
                build(i),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _actionButton(int index, KTvDetailAction action) {
    final button = KTvIconButton(
      index: index,
      icon: action.icon,
      label: action.label,
      fill: action.fill,
      onSelect: _choosing(action.onSelect),
    );
    return action.wrap?.call(button) ?? button;
  }

  Widget _content() {
    if (widget.loading) return const KTvDetailHeroSkeleton();
    final synopsis = widget.synopsis;
    return SizedBox(
      width: 960,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // What does not change while focus moves (title, meta line, badges, synopsis): its own layer, so a
          // button's focus animation does not record and paint it again every frame.
          RepaintBoundary(
            key: const ValueKey('ktv-detail-static'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _title(context),
                const SizedBox(height: 26),
                _metaLine(),
                if (widget.badges.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: widget.badges,
                  ),
                ],
                if (synopsis != null && synopsis.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  SizedBox(
                    width: 860,
                    child: Text(
                      synopsis,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 26,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                        color: Color(0xE6FFFFFF),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Room for the focused icon's tooltip (64 high, 12 above the button) plus a breath: it floats in this
          // gap, never over the synopsis.
          const SizedBox(height: 100),
          _actionRow(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    _nav.targets = [_actionsRow];
    final trailer = widget.heroTrailerBuilder;
    return Focus(
      focusNode: _guard,
      child: KTvRevealBackground(
        color: KColors.bg,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Artwork and scrims: one baked bitmap once the artwork has loaded, so a button's focus
              // does not recomposite a full-screen image and two full-screen gradients every frame.
              RepaintBoundary(
                key: _backdropKey,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    kTvDetailBakedBackdrop(
                      key: _bakeKey,
                      item: widget.item,
                      client: widget.client,
                      size: size,
                      backdropPath: widget.backdropPath,
                      slot: _artwork,
                      // A trailer plays between the artwork and the scrims: live layers.
                      scrims: trailer == null ? kTvDetailScrims : const [],
                      enabled: trailer == null,
                    ),
                    if (trailer != null) ...[trailer(context, _scroll, size.height), const KTvDetailScrim()],
                  ],
                ),
              ),
              // The fade only wraps the foreground while it runs: an Opacity keeps an offscreen layer even at
              // full opacity, so a settled page has none (the keyed boundary carries its state across the swap).
              AnimatedBuilder(
                animation: _foregroundFade,
                builder: (context, child) =>
                    _foregroundFade.value >= 1 ? child! : Opacity(opacity: _foregroundFade.value, child: child),
                child: RepaintBoundary(
                  key: _foregroundKey,
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [if (widget.revealContent) Positioned(left: 96, bottom: 100, child: _content())],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
