import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/livetv/live_tv_actions_mixin.dart';
import '../../screens/livetv/live_tv_refresh_mixin.dart';
import '../../screens/livetv/livetv_recording_actions.dart';
import '../../utils/formatters.dart';
import '../../utils/live_tv_grouping.dart';
import '../kinora.dart';
import '../search/kinora_phone.dart';
import 'guide_scroll.dart';
import 'live_pages.dart';
import 'live_schedule.dart';
import 'live_widgets.dart';
import 'phone_guide.dart';

/// Kinora phone Live TV page (TV canvas): live hero, category chips, "live
/// now" cards, the EPG guide and the DVR shelf in one bouncing scroll.
///
/// Channel loading, favorites and DVR broadcasts stay in `LiveTvScreen`;
/// this widget renders them and owns only the schedule window it shows.
class KLiveTvPhoneView extends StatefulWidget {
  const KLiveTvPhoneView({
    super.key,
    required this.allChannels,
    required this.channels,
    required this.isLoading,
    required this.error,
    required this.onRetry,
    required this.showFavoritesOnly,
    required this.onFavoritesOnlyChanged,
    required this.isFavoriteChannel,
    required this.onToggleFavorite,
    required this.canReorderFavorites,
    required this.onReorderFavorites,
    required this.onSearchGuide,
    required this.onRefresh,
    required this.hasWhatsOn,
    required this.hasDvr,
    required this.canProcessRules,
    required this.onProcessRules,
  });

  /// Every loaded channel (guide search, tuning list).
  final List<LiveTvChannel> allChannels;

  /// Channels after the favorites filter.
  final List<LiveTvChannel> channels;
  final bool isLoading;
  final String? error;
  final VoidCallback onRetry;
  final bool showFavoritesOnly;
  final ValueChanged<bool> onFavoritesOnlyChanged;
  final bool Function(LiveTvChannel channel) isFavoriteChannel;
  final void Function(LiveTvChannel channel) onToggleFavorite;
  final bool canReorderFavorites;
  final VoidCallback onReorderFavorites;
  final VoidCallback onSearchGuide;
  final Future<void> Function() onRefresh;
  final bool hasWhatsOn;
  final bool hasDvr;
  final bool canProcessRules;
  final Future<void> Function() onProcessRules;

  @override
  State<KLiveTvPhoneView> createState() => KLiveTvPhoneViewState();
}

enum _Category { all, favorites, movies, series, source }

class KLiveTvPhoneViewState extends State<KLiveTvPhoneView>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        LiveTvRefreshMixin<KLiveTvPhoneView>,
        LiveTvActionsMixin<KLiveTvPhoneView> {
  static const int _guidePreviewRows = 8;
  static const int _maxNowCards = 24;

  final KLiveSchedule _schedule = KLiveSchedule();
  final ValueNotifier<int> _now = ValueNotifier(_epochNow());
  late final KGuideScrollController _guideScroll = KGuideScrollController(vsync: this);

  _Category _category = _Category.all;
  String? _sourceKey;

  /// Which program airs on each channel in the last build: when the clock
  /// moves it past a boundary the hero, the live cards and the category
  /// filters are rebuilt (they read the clock only while building).
  int _airing = 0;

  static int _epochNow() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  List<LiveTvChannel> get liveTvChannels => widget.allChannels;

  @override
  Duration get refreshInterval => const Duration(seconds: 30);

  @override
  void onRefreshTick() => _tick();

  @override
  void onRefreshResumed(LiveTvRefreshResumeReason reason) {
    _tick();
    if (reason != LiveTvRefreshResumeReason.tabSelected) unawaited(_schedule.refreshGrabs(_multiServer));
  }

  MultiServerProvider get _multiServer => context.read<MultiServerProvider>();

  @override
  void initState() {
    super.initState();
    _schedule.addListener(_onSchedule);
    if (widget.allChannels.isNotEmpty) unawaited(_schedule.load(_multiServer, widget.allChannels));
  }

  @override
  void didUpdateWidget(KLiveTvPhoneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.allChannels, widget.allChannels)) {
      if (!_schedule.loadedOnce && !_schedule.loading && widget.allChannels.isNotEmpty) {
        unawaited(_schedule.load(_multiServer, widget.allChannels));
      } else {
        _schedule.reindex(widget.allChannels);
      }
    }
  }

  @override
  void dispose() {
    _schedule.removeListener(_onSchedule);
    _schedule.dispose();
    _now.dispose();
    _guideScroll.dispose();
    super.dispose();
  }

  void _onSchedule() {
    if (mounted) setState(() {});
  }

  int _airingAt(int nowEpoch) =>
      Object.hashAll([for (final c in widget.allChannels) identityHashCode(_schedule.currentFor(c, nowEpoch))]);

  void _tick() {
    _now.value = _epochNow();
    if (mounted && _airingAt(_now.value) != _airing) setState(() {});
    if (!_schedule.loading && _schedule.needsReanchor(DateTime.now()) && widget.allChannels.isNotEmpty) {
      unawaited(_schedule.load(_multiServer, widget.allChannels, reanchor: true));
    }
  }

  Future<void> _refresh() async {
    await widget.onRefresh();
    if (!mounted) return;
    await _schedule.load(_multiServer, widget.allChannels, reanchor: true);
    _now.value = _epochNow();
  }

  MediaServerClient? _clientFor(String? serverId) {
    final id = serverIdOrNull(serverId);
    return id == null ? null : _multiServer.getClientForServer(id);
  }

  // ---------------------------------------------------------------------------
  // Filtering
  // ---------------------------------------------------------------------------

  bool _isMovie(LiveTvProgram? p) => p != null && p.type == 'movie';
  bool _isSeries(LiveTvProgram? p) =>
      p != null && (p.grandparentTitle != null || p.type == 'episode' || p.type == 'show');

  List<LiveTvChannel> _visibleChannels() {
    final base = widget.channels;
    final now = _now.value;
    return switch (widget.showFavoritesOnly ? _Category.favorites : _category) {
      _Category.all || _Category.favorites => base,
      _Category.movies => [
        for (final c in base)
          if (_isMovie(_schedule.currentFor(c, now))) c,
      ],
      _Category.series => [
        for (final c in base)
          if (_isSeries(_schedule.currentFor(c, now))) c,
      ],
      _Category.source => [
        for (final c in base)
          if (liveTvChannelSourceKey(c) == _sourceKey) c,
      ],
    };
  }

  void _select(_Category category, {String? sourceKey}) {
    if (category == _Category.favorites) {
      if (!widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(true);
      return;
    }
    if (widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(false);
    setState(() {
      _category = category;
      _sourceKey = sourceKey;
    });
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _openProgram(LiveTvChannel? channel, LiveTvProgram program) {
    showProgramDetails(
      program: program,
      channel: channel ?? findChannelForProgram(program),
      posterThumb: program.thumb,
      posterServerId: channel?.serverId ?? program.serverId,
      onRecordingStateChanged: (scheduled) {
        _schedule.setRecordingOverride(program, scheduled);
        unawaited(_schedule.refreshGrabs(_multiServer));
      },
    );
  }

  Future<void> _record(LiveTvChannel channel, LiveTvProgram program) async {
    if (_schedule.isRecordingScheduled(program)) {
      _openProgram(channel, program);
      return;
    }
    final client = _clientFor(channel.serverId);
    if (client == null) return;
    final outcome = await recordProgram(context, client, program);
    if (!mounted) return;
    if (outcome == RecordOutcome.scheduled || outcome == RecordOutcome.alreadyScheduled) {
      _schedule.setRecordingOverride(program, true);
      unawaited(_schedule.refreshGrabs(_multiServer));
    }
  }

  KGuideRowContext _rowContext(KGuideScrollController scroll) => KGuideRowContext(
    scroll: scroll,
    now: _now,
    startEpoch: _schedule.startEpoch,
    endEpoch: _schedule.endEpoch,
    isRecording: _schedule.isRecordingScheduled,
    onProgramTap: _openProgram,
    onChannelTap: (channel) => unawaited(tuneChannel(channel)),
    onChannelLongPress: widget.onToggleFavorite,
    isFavorite: widget.isFavoriteChannel,
    clientFor: (channel) => _clientFor(channel.serverId),
  );

  void _openFullGuide({LiveTvChannel? channel, LiveTvProgram? program}) {
    unawaited(
      openFullGuide(
        context,
        schedule: _schedule,
        channels: _visibleChannels(),
        initialChannel: channel,
        initialProgram: program,
        actions: KGuideActions(
          contextFor: _rowContext,
          onProgramTap: _openProgram,
          onSearch: widget.onSearchGuide,
          onOpenClassic: () => unawaited(
            openClassicGuide(
              context,
              channels: widget.channels,
              isFavoriteChannel: widget.isFavoriteChannel,
              onToggleFavorite: widget.onToggleFavorite,
            ),
          ),
        ),
      ),
    );
  }

  /// Guide search result: open the full guide on that channel (and program).
  void jumpToChannel(LiveTvChannel channel, {LiveTvProgram? program}) {
    if (_category != _Category.all && !widget.showFavoritesOnly) setState(() => _category = _Category.all);
    _openFullGuide(channel: channel, program: program);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    Widget body;
    if (widget.isLoading && widget.allChannels.isEmpty) {
      body = const Center(child: CupertinoActivityIndicator(color: KColors.text, radius: 13));
    } else if (widget.error != null && widget.allChannels.isEmpty) {
      body = _message(
        widget.error!,
        actionLabel: t.common.retry,
        onAction: widget.onRetry,
        icon: Symbols.error_rounded,
      );
    } else {
      body = ScrollEdgeFade(
        top: media.padding.top + 30,
        bottom: 60,
        child: CustomScrollView(
          slivers: [
            KinoraRefreshSliver(onRefresh: _refresh),
            ..._buildSlivers(context),
            SliverToBoxAdapter(child: SizedBox(height: kinoraTabBarClearance(context) + 12)),
          ],
        ),
      );
    }
    // Glass chips and buttons scroll with the list: keep them flat.
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(child: body),
    );
  }

  Widget _message(String text, {String? actionLabel, VoidCallback? onAction, IconData? icon}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 52, color: KColors.textTertiary), const SizedBox(height: 14)],
            Text(text, style: KText.callout.copyWith(fontSize: 16), textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              Pressable(
                onTap: onAction,
                child: GlassCapsule(height: 40, child: Text(actionLabel, style: KText.button.copyWith(fontSize: 15))),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSlivers(BuildContext context) {
    final media = MediaQuery.of(context);
    final nowEpoch = _now.value;
    _airing = _airingAt(nowEpoch);
    final visible = _visibleChannels();
    final live = <(LiveTvChannel, LiveTvProgram)>[];
    for (final channel in visible) {
      final program = _schedule.currentFor(channel, nowEpoch);
      if (program != null) live.add((channel, program));
    }

    // Featured: the first live program with artwork, else the first live one.
    (LiveTvChannel, LiveTvProgram)? featured;
    for (final entry in live) {
      if (kProgramImage(entry.$2, entry.$1) != null) {
        featured = entry;
        break;
      }
    }
    featured ??= live.isEmpty ? null : live.first;

    final slivers = <Widget>[];
    if (featured != null) {
      final (channel, program) = featured;
      slivers.add(
        SliverToBoxAdapter(
          child: RepaintBoundary(
            child: KLiveHero(
              key: ObjectKey(program),
              channel: channel,
              program: program,
              client: _clientFor(channel.serverId),
              now: _now,
              height: kinoraLiveHeroHeightFor(context),
              onWatch: () => unawaited(tuneChannel(channel)),
              onDetails: () => _openProgram(channel, program),
              onRecord: widget.hasDvr && _clientFor(channel.serverId)?.liveTvDvr != null
                  ? () => unawaited(_record(channel, program))
                  : null,
              recording: _schedule.isRecordingScheduled(program),
            ),
          ),
        ),
      );
    } else {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(KSpace.screenH, media.padding.top + 14, KSpace.screenH, 0),
            child: Semantics(header: true, child: Text(t.liveTv.title, style: KText.largeTitle)),
          ),
        ),
      );
    }

    if (widget.allChannels.isNotEmpty) {
      slivers.add(SliverToBoxAdapter(child: _buildChips()));
    }

    final favoritesEmpty = widget.showFavoritesOnly && widget.channels.isEmpty && widget.allChannels.isNotEmpty;
    if (favoritesEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.screenH, 40, KSpace.screenH, 20),
            child: Column(
              children: [
                const Icon(Symbols.star_rounded, size: 44, color: KColors.textTertiary),
                const SizedBox(height: 12),
                Text(t.liveTv.noFavoriteChannels, style: KText.title, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(t.liveTv.noFavoriteChannelsHint, style: KText.callout, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Pressable(
                  onTap: () => widget.onFavoritesOnlyChanged(false),
                  child: GlassCapsule(
                    height: 40,
                    child: Text(t.liveTv.showAllChannels, style: KText.button.copyWith(fontSize: 15)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (widget.allChannels.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.screenH, 40, KSpace.screenH, 20),
            child: Text(t.liveTv.noChannels, style: KText.callout, textAlign: TextAlign.center),
          ),
        ),
      );
    } else {
      if (live.isNotEmpty) slivers.add(SliverToBoxAdapter(child: _buildLiveNow(live)));
      slivers.addAll(_buildGuide(context, visible));
    }

    if (widget.hasDvr) slivers.add(SliverToBoxAdapter(child: _buildRecordings()));
    return slivers;
  }

  Widget _buildChips() {
    final now = _now.value;
    final base = widget.channels;
    final hasMovies = base.any((c) => _isMovie(_schedule.currentFor(c, now)));
    final hasSeries = base.any((c) => _isSeries(_schedule.currentFor(c, now)));
    final sources = groupLiveTvChannelsBySource(widget.allChannels);
    final selected = widget.showFavoritesOnly ? _Category.favorites : _category;

    final chips = <Widget>[
      KCategoryChip(
        label: t.libraries.groupings.all,
        selected: selected == _Category.all,
        onTap: () => _select(_Category.all),
      ),
      KCategoryChip(
        label: t.liveTv.favorites,
        icon: Symbols.star_rounded,
        selected: selected == _Category.favorites,
        onTap: () => _select(_Category.favorites),
      ),
      if (selected == _Category.favorites && widget.canReorderFavorites)
        Semantics(
          button: true,
          label: t.liveTv.reorderFavorites,
          child: Pressable(
            onTap: widget.onReorderFavorites,
            child: const GlassCapsule(
              padding: EdgeInsets.symmetric(horizontal: 9),
              child: Icon(Symbols.swap_vert_rounded, size: 19, color: KColors.text),
            ),
          ),
        ),
      if (hasMovies || selected == _Category.movies)
        KCategoryChip(
          label: t.libraries.groupings.movies,
          selected: selected == _Category.movies,
          onTap: () => _select(_Category.movies),
        ),
      if (hasSeries || selected == _Category.series)
        KCategoryChip(
          label: t.libraries.groupings.shows,
          selected: selected == _Category.series,
          onTap: () => _select(_Category.series),
        ),
      if (sources.length > 1)
        for (final group in sources)
          KCategoryChip(
            label: group.label,
            selected: selected == _Category.source && _sourceKey == group.key,
            onTap: () => _select(_Category.source, sourceKey: group.key),
          ),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: SizedBox(
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, index) => chips[index],
        ),
      ),
    );
  }

  Widget _buildLiveNow(List<(LiveTvChannel, LiveTvProgram)> live) {
    final cards = live.length > _maxNowCards ? live.sublist(0, _maxNowCards) : live;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KSectionHeader(
            title: t.liveTv.liveNow,
            onTap: widget.hasWhatsOn ? () => unawaited(openWhatsOn(context, channels: widget.allChannels)) : null,
          ),
          RepaintBoundary(
            child: SizedBox(
              height: KLiveNowCard.heightOf(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
                itemCount: cards.length,
                separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
                itemBuilder: (context, index) {
                  final (channel, program) = cards[index];
                  return KLiveNowCard(
                    key: ObjectKey(program),
                    channel: channel,
                    program: program,
                    client: _clientFor(channel.serverId),
                    now: _now,
                    onTap: () => unawaited(tuneChannel(channel)),
                    onMore: () => _openProgram(channel, program),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGuide(BuildContext context, List<LiveTvChannel> visible) {
    final media = MediaQuery.of(context);
    final ctx = _rowContext(_guideScroll);
    _guideScroll.setDimensions(
      viewport: media.size.width,
      content: KGuideMetrics.contentWidth(ctx.endEpoch - ctx.startEpoch),
      devicePixelRatio: media.devicePixelRatio,
    );
    final rows = visible.length > _guidePreviewRows ? visible.sublist(0, _guidePreviewRows) : visible;
    final is24h = media.alwaysUse24HourFormat;

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 30),
          child: KSectionHeader(
            title: t.liveTv.guide,
            onTap: () => _openFullGuide(),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<int>(
                  valueListenable: _now,
                  builder: (context, now, _) => Text(
                    '${t.liveTv.today} · ${formatClockTime(DateTime.fromMillisecondsSinceEpoch(now * 1000), is24Hour: is24h)}',
                    style: KText.caption.copyWith(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: t.liveTv.searchGuide,
                  child: Pressable(
                    onTap: widget.onSearchGuide,
                    child: const GlassCircle(
                      size: 34,
                      child: Icon(Symbols.search_rounded, size: 18, color: KColors.text),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (!_schedule.loadedOnce && _schedule.loading)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: CupertinoActivityIndicator(color: KColors.text),
          ),
        )
      else ...[
        SliverToBoxAdapter(child: KGuideHeaderRow(ctx: ctx)),
        SliverFixedExtentList.builder(
          itemExtent: KGuideMetrics.rowHeight,
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final channel = rows[index];
            return KGuideChannelRow(
              key: ValueKey('${channel.serverId}/${channel.key}'),
              ctx: ctx,
              channel: channel,
              programs: _schedule.programsFor(channel),
            );
          },
        ),
        if (visible.length > rows.length)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.screenH, 10, KSpace.screenH, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  child: Pressable(
                    onTap: () => _openFullGuide(),
                    child: GlassCapsule(
                      height: 36,
                      child: Text(
                        '${t.common.viewAll} · ${visible.length}',
                        style: KText.button.copyWith(fontSize: 14),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ];
  }

  Widget _buildRecordings() {
    final grabs = _schedule.grabs;
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KSectionHeader(
            title: t.liveTv.recordings,
            subtitle: grabs.isEmpty ? t.liveTv.noScheduledRecordings : t.liveTv.recordingsCount(count: grabs.length),
            onTap: () => unawaited(
              openRecordingsManager(
                context,
                canProcessRules: widget.canProcessRules,
                onProcessRules: widget.onProcessRules,
              ).then((_) {
                if (mounted) unawaited(_schedule.refreshGrabs(_multiServer));
              }),
            ),
          ),
          if (grabs.isNotEmpty)
            RepaintBoundary(
              child: SizedBox(
                height:
                    KRecordingCard.imageHeightOf(context) + 8 + MediaQuery.textScalerOf(context).scale(14) * 2.7 + 4,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
                  itemCount: grabs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
                  itemBuilder: (context, index) {
                    final grab = grabs[index];
                    return KRecordingCard(
                      key: ValueKey('${grab.serverId}/${grab.op.operationKey}'),
                      grab: grab,
                      onTap: () {
                        final program = grab.op.program;
                        if (program == null) return;
                        _openProgram(findChannelForProgram(program), program);
                      },
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
