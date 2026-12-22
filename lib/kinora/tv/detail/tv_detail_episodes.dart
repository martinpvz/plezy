import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../providers/watch_state_store.dart';
import '../../../utils/content_utils.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../detail/season_progress.dart';
import '../../motion.dart';
import '../../resume_progress.dart';
import '../home/tv_rows.dart' show KTvCardRow;
import '../tv_focus.dart';
import '../../tokens.dart';
import '../tv_tokens.dart';
import 'tv_detail.dart';
import 'tv_detail_parts.dart';
import 'tv_detail_widgets.dart';

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

/// An episode thumbnail of the row (16:9, like Netflix).
const double kTvEpisodeThumbW = 420;
const double kTvEpisodeThumbH = 236;

/// The next page is asked for when focus is this close to the end of the loaded episodes.
const int kTvEpisodesPrefetch = 20;

/// "Temporadas y episodios" (Episodios.dc.html): a dim, soft backdrop, the
/// show's title and totals, the season tabs (the selected one says how many
/// episodes it has), a row of 16:9 episode thumbnails and, below it, the
/// focused episode's title, synopsis and Duración / Te quedan / Clasificación.
///
/// Opens on the episode Play would start. OK plays the focused episode; Back
/// returns to the detail, on the episodes button. Focusing a season tab shows
/// its episodes (after a short pause, so a pass over the tabs loads nothing).
class KTvEpisodesScreen extends StatefulWidget {
  const KTvEpisodesScreen({super.key, required this.detail});

  /// The page's data, live (a season switch reloads the episodes).
  final ValueListenable<KinoraTvDetail> detail;

  @override
  State<KTvEpisodesScreen> createState() => _KTvEpisodesScreenState();
}

class _KTvEpisodesScreenState extends State<KTvEpisodesScreen> {
  static const Duration _seasonPause = Duration(milliseconds: 260);

  final KTvRowFocus _tabsRow = KTvRowFocus(debugLabel: 'episodes-tabs');
  final KTvRowFocus _epsRow = KTvRowFocus(debugLabel: 'episodes');

  /// The Reintentar button of a failed load (a row of one).
  final KTvRowFocus _retryRow = KTvRowFocus(debugLabel: 'episodes-retry');
  final KTvNav _nav = KTvNav();
  final ScrollController _tabsScroll = ScrollController();
  late final ValueNotifier<int> _focusedEp;

  /// How many season tabs the tab row was last brought into view for: the tabs may arrive after the page opens.
  int _tabsRevealedFor = 0;

  /// The tab focus last rested on, while the detail has not caught up with it.
  int? _shownSeason;
  Timer? _seasonTimer;
  bool _focusedInitial = false;
  int? _lastSeason;

  /// Whether the episodes were on screen at the last build: their arrival
  /// (a slow first load, a season picked from the row) places focus again.
  bool _wasReady = false;

  /// Whether the failure was on screen at the last build (its arrival takes the focus if nothing holds it).
  bool _wasFailed = false;

  /// Focus left the tabs for an episode of the old season, whose row is
  /// swapped for the new one's: focus lands on the new row once it loads.
  bool _refocusEpisodes = false;

  @override
  void initState() {
    super.initState();
    final d = widget.detail.value;
    _focusedEp = ValueNotifier(_onDeckIndex(d));
    _epsRow.last = _focusedEp.value;
    _lastSeason = d.selectedSeason;
    // Up from the episodes lands on the season that is open, not on the first tab.
    _tabsRow.last = d.selectedSeason;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusInitial());
  }

  @override
  void dispose() {
    _seasonTimer?.cancel();
    _tabsRow.dispose();
    _epsRow.dispose();
    _retryRow.dispose();
    _tabsScroll.dispose();
    _focusedEp.dispose();
    super.dispose();
  }

  static int _onDeckIndex(KinoraTvDetail d) {
    final id = d.nextEpisodeId;
    final episodes = d.episodes;
    if (id == null || episodes == null) return 0;
    final i = episodes.indexWhere((e) => e.id == id);
    return i < 0 ? 0 : i;
  }

  /// Opens on the on-deck episode; with none to show (still loading, none), on its season tab.
  void _focusInitial([int tries = 0]) {
    if (!mounted || _focusedInitial) return;
    final d = widget.detail.value;
    final episodes = d.episodes;
    if (episodes != null && episodes.isNotEmpty && !d.episodesLoading) {
      final index = _onDeckIndex(d).clamp(0, episodes.length - 1);
      _epsRow.last = index;
      _focusedEp.value = index;
      final scroll = _epsRow.scroll;
      if (scroll.hasClients && index > 0) {
        // Bring the card into the lazy list: only as far as it takes to show it (the row starts at the padding).
        final target = index * _epsRow.slot + kTvEpisodeThumbW + 2 * KTv.padH - KTv.designWidth;
        scroll.jumpTo(target.clamp(0.0, scroll.position.maxScrollExtent));
      }
      if (_epsRow.focusAt(index)) {
        _focusedInitial = true;
        return;
      }
    } else if (d.episodesFailed && !d.episodesLoading && _retryRow.canFocus && _retryRow.focusAt(0)) {
      _focusedInitial = true;
      return;
    } else if (tries >= 8 && _tabsRow.canFocus) {
      if (_tabsRow.focusAt(d.selectedSeason.clamp(0, math.max(0, d.seasons.length - 1)))) {
        _focusedInitial = true;
        return;
      }
    }
    if (tries < 40) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _focusInitial(tries + 1))
        ..scheduleFrame();
    }
  }

  void _selectSeason(int index) {
    _seasonTimer?.cancel();
    _seasonTimer = null;
    final d = widget.detail.value;
    if (index != d.selectedSeason) d.onSelectSeason?.call(index);
  }

  /// Scrolls the tab row so tab [index] sits whole inside the TV safe area: not past the page margin on the right
  /// (the row itself starts at the margin on the left).
  void _revealTab(int index, {bool animate = true}) {
    if (!mounted || !_tabsScroll.hasClients) return;
    final box = _tabsRow.nodeAt(index).context?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final position = _tabsScroll.position;
    final atStart = viewport.getOffsetToReveal(box, 0).offset;
    final atEnd = viewport.getOffsetToReveal(box, 1).offset;
    final min = atEnd + KTv.padH;
    final target = (position.pixels < min ? min : (position.pixels > atStart ? atStart : position.pixels)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.5) return;
    final duration = animate ? KMotion.d(context, const Duration(milliseconds: 200)) : Duration.zero;
    if (duration <= Duration.zero) {
      position.jumpTo(target);
    } else {
      KMotion.scrollTo(_tabsScroll, target, duration: duration, curve: Curves.easeOutCubic);
    }
  }

  /// OK on a tab: its season; on the open season whose load failed, the retry.
  void _onTabSelect(int index) {
    final d = widget.detail.value;
    if (index == d.selectedSeason && d.episodesFailed && !d.episodesLoading) {
      _retry();
    } else {
      _selectSeason(index);
    }
  }

  void _retry() {
    final d = widget.detail.value;
    _seasonTimer?.cancel();
    // The button goes away while it loads: focus waits on the tabs, and takes the episodes when they arrive.
    _focusedInitial = false;
    if (_tabsRow.canFocus) _tabsRow.focusAt(d.selectedSeason.clamp(0, math.max(0, d.seasons.length - 1)));
    d.onRetryEpisodes?.call();
  }

  void _onTabFocus(int index) {
    _revealTab(index);
    setState(() => _shownSeason = index);
    _seasonTimer?.cancel();
    _seasonTimer = Timer(_seasonPause, () => _selectSeason(index));
  }

  /// Focus moved down to the episodes: the season shown is the one picked.
  void _flushSeason() {
    final pending = _shownSeason;
    if (_seasonTimer?.isActive ?? false) {
      if (pending != null && pending != widget.detail.value.selectedSeason) _refocusEpisodes = true;
      if (pending != null) _selectSeason(pending);
    }
  }

  /// The episode row just appeared: focus it if nothing on the page holds focus yet.
  void _onEpisodesReady() {
    if (!mounted) return;
    if (!_focusedInitial) {
      _focusInitial();
      return;
    }
    if (!_refocusEpisodes) return;
    if (_epsRow.focusAt(0)) {
      _refocusEpisodes = false;
      return;
    }
    // The row builds its cards a frame later.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !_refocusEpisodes) return;
        _refocusEpisodes = false;
        if (!_epsRow.focusAt(0)) _tabsRow.focusAt(widget.detail.value.selectedSeason);
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<KinoraTvDetail>(
      valueListenable: widget.detail,
      builder: (context, d, _) {
        final episodes = d.episodes;
        final season = d.selectedSeason;
        if (_lastSeason != season) {
          // A new season is a new list: it starts at its first episode.
          _lastSeason = season;
          _epsRow.last = 0;
          if (!_tabsRow.hasFocus) _tabsRow.last = season;
          if (_shownSeason == season) _shownSeason = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _focusedEp.value = 0;
          });
        } else if (_shownSeason == season && !(_seasonTimer?.isActive ?? false)) {
          _shownSeason = null;
        }
        final shown = _shownSeason ?? season;
        final ready = !d.episodesLoading && episodes != null && episodes.isNotEmpty;
        _tabsRow.count = d.seasons.length;
        if (d.seasons.isNotEmpty && _tabsRevealedFor != d.seasons.length) {
          // The page opens with the open season's tab in view, however far along the row it is.
          _tabsRevealedFor = d.seasons.length;
          final open = season;
          WidgetsBinding.instance.addPostFrameCallback((_) => _revealTab(open, animate: false));
        }
        if (!ready) _epsRow.count = 0;
        if (ready && !_wasReady) WidgetsBinding.instance.addPostFrameCallback((_) => _onEpisodesReady());
        _wasReady = ready;
        final failed = d.episodesFailed && !d.episodesLoading && !ready;
        _retryRow.count = failed ? 1 : 0;
        if (failed && !_wasFailed) {
          // A failure with nothing holding the focus (the reload was started from the button, with no tabs):
          // the Reintentar button takes it.
          if (!_tabsRow.hasFocus && !_epsRow.hasFocus) _focusedInitial = false;
          WidgetsBinding.instance.addPostFrameCallback((_) => _focusInitial());
        }
        _wasFailed = failed;
        _nav.targets = [_tabsRow, failed ? _retryRow : _epsRow];
        final size = MediaQuery.sizeOf(context);
        return ColoredBox(
          color: const Color(0xFF050607),
          child: Stack(
            fit: StackFit.expand,
            children: [
              kTvDetailSoftBackdrop(
                context,
                d.item,
                d.client,
                size: size,
                backdropPath: d.backdropPath,
                scrims: kTvEpisodesScrims,
              ),
              SizedBox(
                width: size.width,
                height: size.height,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 84),
                    Padding(
                      padding: const EdgeInsets.only(left: 96),
                      child: _Header(d: d),
                    ),
                    const SizedBox(height: 34),
                    if (d.seasons.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 80),
                        child: KTvRowHost(
                          focus: _tabsRow,
                          nav: _nav,
                          child: SingleChildScrollView(
                            controller: _tabsScroll,
                            // The last tab can scroll in as far as the margin, like the rest.
                            padding: const EdgeInsets.only(right: KTv.padH),
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            child: Row(
                              children: [
                                for (final (i, s) in d.seasons.indexed) ...[
                                  if (i > 0) const SizedBox(width: 12),
                                  _SeasonTab(
                                    key: ValueKey('ktv-season-tab-$i'),
                                    index: i,
                                    label: s.label,
                                    count: i == shown ? s.count : null,
                                    progress: s.progress,
                                    selected: i == shown,
                                    onFocus: () => _onTabFocus(i),
                                    onSelect: () => _onTabSelect(i),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (ready)
                      KTvCardRow(
                        key: ValueKey('episodes-$season'),
                        focus: _epsRow,
                        nav: _nav,
                        topGap: 0,
                        itemCount: episodes.length,
                        cardHeight: kTvEpisodeThumbH,
                        itemExtent: kTvEpisodeThumbW,
                        itemBuilder: (context, i) => _EpisodeThumb(
                          episode: episodes[i],
                          client: d.clientFor?.call(episodes[i]) ?? d.client,
                          index: i,
                          hideSpoilers: d.hideSpoilers,
                          onFocus: () {
                            _flushSeason();
                            _focusedEp.value = i;
                            final live = widget.detail.value;
                            if (i >= (live.episodes?.length ?? 0) - kTvEpisodesPrefetch) {
                              live.onLoadMoreEpisodes?.call();
                            }
                          },
                          onSelect: () => d.onPlayEpisode?.call(episodes[i]),
                        ),
                      )
                    else if (failed)
                      _RowError(
                        row: _retryRow,
                        nav: _nav,
                        message: d.seasons.isEmpty && !d.directEpisodes
                            ? t.messages.seasonsLoadFailed
                            : t.messages.episodesLoadFailed,
                        onRetry: _retry,
                      )
                    else
                      _RowPlaceholder(loading: d.episodesLoading || episodes == null),
                    const SizedBox(height: 18),
                    if (ready)
                      Padding(
                        padding: const EdgeInsets.only(left: 96),
                        child: ValueListenableBuilder<int>(
                          valueListenable: _focusedEp,
                          builder: (context, i, _) => _EpisodeDetails(
                            episode: episodes[i.clamp(0, episodes.length - 1)],
                            hideSpoilers: d.hideSpoilers,
                            fallbackRating: d.contentRating,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ----------------------------------------------------------------- header ---

class _Header extends StatelessWidget {
  const _Header({required this.d});

  final KinoraTvDetail d;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[];
    if (d.seasons.isNotEmpty) parts.add(t.tvDetail.seasonCount(n: d.seasons.length));
    final counts = [for (final s in d.seasons) s.episodes];
    final total = counts.isNotEmpty && counts.every((c) => c != null)
        ? counts.fold<int>(0, (a, b) => a + b!)
        : (d.seasons.isEmpty ? d.episodes?.length : null);
    if (total != null && total > 0) parts.add(t.tvDetail.episodeCount(n: total));
    final loaded = [for (final e in d.episodes ?? const <MediaItem>[]) ?e.durationMs];
    final average = d.item.durationMs ?? (loaded.isEmpty ? null : loaded.reduce((a, b) => a + b) ~/ loaded.length);
    if (average != null && average > 0) {
      parts.add(t.tvDetail.averageDuration(duration: formatDurationTextual(average)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          d.item.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _inter.copyWith(fontSize: 72, fontWeight: FontWeight.w800, height: 1.05, letterSpacing: -2),
        ),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            parts.join('   •   '),
            maxLines: 1,
            style: _inter.copyWith(fontSize: 23, fontWeight: FontWeight.w600, color: const Color(0xD9FFFFFF)),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------------- tabs ---

class _SeasonTab extends StatefulWidget {
  const _SeasonTab({
    super.key,
    required this.index,
    required this.label,
    required this.selected,
    required this.onFocus,
    required this.onSelect,
    this.count,
    this.progress,
  });

  final int index;
  final String label;
  final String? count;

  /// How much of the season is watched: the mark at the tab's end.
  final KSeasonProgress? progress;
  final bool selected;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  State<_SeasonTab> createState() => _SeasonTabState();
}

class _SeasonTabState extends State<_SeasonTab> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final onLight = _focused;
    final progress = widget.progress;
    return KTvFocusable(
      index: widget.index,
      ring: false,
      shadow: false,
      scale: 1,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      semanticLabel: progress == null ? widget.label : '${widget.label}, ${progress.semanticLabel}',
      onSelect: widget.onSelect,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocus();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : (widget.selected ? const Color(0x33FFFFFF) : null),
          borderRadius: const BorderRadius.all(Radius.circular(14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  maxLines: 1,
                  style: _inter.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: onLight ? const Color(0xFF000000) : const Color(0xD9FFFFFF),
                  ),
                ),
                if (widget.count != null)
                  Text(
                    widget.count!,
                    maxLines: 1,
                    style: _inter.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: onLight ? const Color(0xB3000000) : const Color(0xBFFFFFFF),
                    ),
                  ),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(width: 14),
              KSeasonProgressMark(progress: progress, size: 28, onLight: onLight),
            ],
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- thumbs ---

class _EpisodeThumb extends StatefulWidget {
  const _EpisodeThumb({
    required this.episode,
    required this.client,
    required this.index,
    required this.hideSpoilers,
    required this.onFocus,
    required this.onSelect,
  });

  final MediaItem episode;
  final MediaServerClient? client;
  final int index;
  final bool hideSpoilers;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  State<_EpisodeThumb> createState() => _EpisodeThumbState();
}

class _EpisodeThumbState extends State<_EpisodeThumb> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final episode = context.withFreshWatchState(widget.episode);
    final hide = widget.hideSpoilers && episode.shouldHideSpoiler;
    final duration = episode.durationMs;
    final offset = episode.viewOffsetMs ?? 0;
    final progress = duration != null && hasMeaningfulProgress(offset, duration) && !episode.isWatched
        ? (offset / duration).clamp(0.0, 1.0)
        : null;
    final art = kinoraTvArtworkOf(episode);
    final number = episode.index;
    final String? numberLabel = number == null
        ? null
        : (_focused && episode.parentIndex != null
              ? t.tvDetail.episodeShort(season: episode.parentIndex.toString(), episode: number.toString())
              : number.toString());
    final fallback = const PlaceholderContainer(child: AppIcon(Symbols.movie_rounded, fill: 1, size: 44));
    return KTvFocusable(
      index: widget.index,
      scale: 1.08,
      scrollIntoView: true,
      // Starts at the page padding; scrolls only when the card would pass the right side.
      scrollInset: KTv.padH,
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      semanticLabel: episode.title ?? episode.displayTitle,
      onSelect: widget.onSelect,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocus();
      },
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        child: SizedBox(
          width: kTvEpisodeThumbW,
          height: kTvEpisodeThumbH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: KColors.surface),
              if (hide)
                kTvSpoilerArt(context, widget.client, art.path, art.type)
              else if (art.path == null || art.path!.isEmpty)
                fallback
              else
                OptimizedMediaImage(
                  client: widget.client,
                  imagePath: art.path,
                  width: kTvEpisodeThumbW,
                  height: kTvEpisodeThumbH,
                  imageType: art.type,
                  alignment: const Alignment(0, -0.35),
                  fadeInDuration: const Duration(milliseconds: 120),
                  placeholder: (_, _) => const PlaceholderContainer(),
                  errorWidget: (_, _, _) => fallback,
                ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x59000000), Color(0x00000000), Color(0x00000000), Color(0x73000000)],
                      stops: [0, 0.3, 0.65, 1],
                    ),
                  ),
                ),
              ),
              if (numberLabel != null)
                Positioned(
                  left: 16,
                  top: 12,
                  child: Text(
                    numberLabel,
                    maxLines: 1,
                    style: _inter.copyWith(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      shadows: const [Shadow(color: Color(0xB3000000), blurRadius: 10, offset: Offset(0, 2))],
                    ),
                  ),
                ),
              if (episode.isWatched)
                const Positioned(
                  top: 12,
                  right: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Color(0xE6FFFFFF), shape: BoxShape.circle),
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: AppIcon(Symbols.check_rounded, size: 22, weight: 700, color: Color(0xFF000000)),
                    ),
                  ),
                ),
              if (progress != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  height: 5,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0x4DFFFFFF),
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress.clamp(0.04, 1.0),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.all(Radius.circular(3)),
                          ),
                          child: SizedBox(height: 5),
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
}

class _RowPlaceholder extends StatelessWidget {
  const _RowPlaceholder({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kTvEpisodeThumbH + 2 * KTv.focusBleed,
      child: loading
          ? Padding(
              padding: const EdgeInsets.fromLTRB(96, KTv.focusBleed, 0, KTv.focusBleed),
              child: Row(
                children: [
                  for (var i = 0; i < 4; i++)
                    const Padding(
                      padding: EdgeInsets.only(right: KTv.cardGap),
                      child: SizedBox(
                        width: kTvEpisodeThumbW,
                        height: kTvEpisodeThumbH,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: KColors.surface,
                            borderRadius: BorderRadius.all(Radius.circular(14)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(left: 96),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t.tvDetail.noEpisodes,
                  style: _inter.copyWith(fontSize: 24, color: const Color(0x99FFFFFF)),
                ),
              ),
            ),
    );
  }
}

/// A failed load, in the page's own error look (message, then the Reintentar pill), where the row goes.
class _RowError extends StatelessWidget {
  const _RowError({required this.row, required this.nav, required this.message, required this.onRetry});

  final KTvRowFocus row;
  final KTvNav nav;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kTvEpisodeThumbH + 2 * KTv.focusBleed,
      child: Padding(
        padding: const EdgeInsets.only(left: 96),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message, style: _inter.copyWith(fontSize: 24, color: const Color(0x99FFFFFF))),
              const SizedBox(height: 20),
              KTvRowHost(
                focus: row,
                nav: nav,
                child: KTvFocusable(
                  index: 0,
                  scrollIntoView: false,
                  borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
                  semanticLabel: t.common.retry,
                  onSelect: onRetry,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xBF3C3C42),
                      borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
                    ),
                    child: SizedBox(
                      height: KTv.pillHeight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 30),
                        child: Center(
                          widthFactor: 1,
                          child: Text(t.common.retry, style: KText.button.copyWith(fontSize: 24, height: 1)),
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
}

// ---------------------------------------------------------------- details ---

class _EpisodeDetails extends StatelessWidget {
  const _EpisodeDetails({required this.episode, required this.hideSpoilers, this.fallbackRating});

  final MediaItem episode;
  final bool hideSpoilers;
  final String? fallbackRating;

  static Widget _stat(String label, Widget value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          label,
          style: _inter.copyWith(fontSize: 19, fontWeight: FontWeight.w600, color: const Color(0x99FFFFFF)),
        ),
      ),
      value,
    ],
  );

  static Widget _text(String text) => Text(text, style: _inter.copyWith(fontSize: 23, fontWeight: FontWeight.w700));

  @override
  Widget build(BuildContext context) {
    final fresh = context.withFreshWatchState(episode);
    final hide = hideSpoilers && fresh.shouldHideSpoiler;
    final summary = fresh.summary;
    final duration = fresh.durationMs;
    final offset = fresh.viewOffsetMs ?? 0;
    final remaining = duration != null && hasMeaningfulProgress(offset, duration) && !fresh.isWatched
        ? duration - offset
        : null;
    final rawRating = fresh.contentRating;
    final rating = rawRating != null && rawRating.isNotEmpty ? formatContentRating(rawRating) : fallbackRating;
    return SizedBox(
      width: 1000,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            fresh.title ?? fresh.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _inter.copyWith(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          if (!hide && summary != null && summary.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: _inter.copyWith(
                fontSize: 25,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: const Color(0xE6FFFFFF),
              ),
            ),
          ],
          if (duration != null || rating != null) ...[
            const SizedBox(height: 20),
            Wrap(
              spacing: 96,
              runSpacing: 12,
              children: [
                if (duration != null) _stat(t.tvDetail.duration, _text(formatDurationTextual(duration))),
                if (remaining != null && remaining > 0)
                  _stat(t.tvDetail.remaining, _text(formatDurationTextual(((remaining / 60000).ceil()) * 60000))),
                if (rating != null && rating.isNotEmpty) _stat(t.tvDetail.rating, KTvOutlineBadge(rating)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
