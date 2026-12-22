import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../screens/livetv/live_tv_actions_mixin.dart';
import '../../screens/livetv/live_tv_refresh_mixin.dart';
import '../../utils/formatters.dart';
import '../../utils/live_tv_grouping.dart';
import '../data/k_live_guide_controller.dart';
import '../kinora.dart';
import '../phone_layout.dart';
import '../search/kinora_phone.dart';
import 'guide_scroll.dart';
import 'live_guide_host.dart';
import 'live_pages.dart';
import 'live_schedule.dart';
import 'live_widgets.dart';
import 'phone_guide.dart';
import '../loader.dart';

/// Kinora phone Live TV page (TV canvas): live hero, category chips, "live
/// now" cards, the EPG guide and the DVR shelf in one bouncing scroll.
///
/// Channel loading, favorites and DVR broadcasts stay in `LiveTvScreen`;
/// the schedule, the clock and the filters are `KLiveGuideController`'s (the
/// same one the TV page renders): this widget only renders them.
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

class KLiveTvPhoneViewState extends State<KLiveTvPhoneView>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        LiveTvRefreshMixin<KLiveTvPhoneView>,
        LiveTvActionsMixin<KLiveTvPhoneView>,
        KLiveGuideHost<KLiveTvPhoneView> {
  static const int _guidePreviewRows = 8;
  static const int _maxNowCards = 24;

  late final KGuideScrollController _guideScroll = KGuideScrollController(vsync: this);

  /// The schedule, the clock and the filters this page renders.
  KLiveSchedule get _schedule => guide.schedule;
  ValueListenable<int> get _now => guide.now;

  @override
  List<LiveTvChannel> get liveTvChannels => widget.allChannels;

  @override
  void dispose() {
    _guideScroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await widget.onRefresh();
    if (!mounted) return;
    await guide.retry();
  }

  List<LiveTvChannel> _visibleChannels() =>
      guide.visibleChannels(widget.channels, favoritesOnly: widget.showFavoritesOnly);

  void _select(KLiveCategory category, {String? sourceKey}) {
    if (category == KLiveCategory.favorites) {
      if (!widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(true);
      return;
    }
    if (widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(false);
    guide.select(category, sourceKey: sourceKey);
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _openProgram(LiveTvChannel? channel, LiveTvProgram program) => openProgram(channel, program);

  Future<void> _record(LiveTvChannel channel, LiveTvProgram program) => recordOn(channel, program);

  MediaServerClient? _clientFor(String? serverId) => clientFor(serverId);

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
    if (guide.category != KLiveCategory.all && !widget.showFavoritesOnly) guide.showAll();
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
      body = const Center(child: KLoader());
    } else if (widget.error != null && widget.allChannels.isEmpty) {
      body = _message(
        widget.error!,
        actionLabel: t.common.retry,
        onAction: widget.onRetry,
        icon: Symbols.error_rounded,
      );
    } else {
      body = ScrollEdgeFade(
        // Desktop: the title sits 28 px lower (no status bar), so the fade
        // ends above it.
        top: kinoraDesktop(context) ? 28 : media.padding.top + 30,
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
    final visible = _visibleChannels();
    final live = [for (final a in guide.airingNow(visible)) (a.channel, a.program)];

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
          child: kinoraDesktop(context)
              // The same 28 px and 52 px title row as the other desktop pages.
              ? Padding(
                  padding: EdgeInsets.fromLTRB(KSpace.screenH, media.padding.top + 28 + 4, KSpace.screenH, 0),
                  child: SizedBox(
                    height: 52,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Semantics(
                        header: true,
                        child: Text(
                          t.liveTv.title,
                          style: KText.largeTitle,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                )
              : Padding(
                  padding: EdgeInsets.fromLTRB(KSpace.screenH, media.padding.top + 14, KSpace.screenH, 0),
                  child: Semantics(header: true, child: Text(t.liveTv.title, style: KText.largeTitle)),
                ),
        ),
      );
    }

    if (widget.allChannels.isNotEmpty) {
      slivers.add(SliverToBoxAdapter(child: _buildChips()));
      // Only the guide failed: the channels stay; one line says so, with Retry.
      if (guide.guideFailed) slivers.add(SliverToBoxAdapter(child: _buildGuideFailed()));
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

  Widget _buildGuideFailed() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.screenH, 12, KSpace.screenH, 0),
      child: Row(
        children: [
          Expanded(child: Text(t.liveTv.guideReloadFailed, style: KText.callout, maxLines: 2)),
          const SizedBox(width: 12),
          Pressable(
            onTap: () => unawaited(guide.retry()),
            child: GlassCapsule(height: 34, child: Text(t.common.retry, style: KText.button.copyWith(fontSize: 14))),
          ),
        ],
      ),
    );
  }

  Widget _buildChips() {
    final base = widget.channels;
    final hasMovies = guide.anyAiringMovie(base);
    final hasSeries = guide.anyAiringSeries(base);
    final sources = groupLiveTvChannelsBySource(widget.allChannels);
    final selected = guide.effectiveCategory(favoritesOnly: widget.showFavoritesOnly);

    final chips = <Widget>[
      KCategoryChip(
        label: t.libraries.groupings.all,
        selected: selected == KLiveCategory.all,
        onTap: () => _select(KLiveCategory.all),
      ),
      KCategoryChip(
        label: t.liveTv.favorites,
        icon: Symbols.star_rounded,
        selected: selected == KLiveCategory.favorites,
        onTap: () => _select(KLiveCategory.favorites),
      ),
      if (selected == KLiveCategory.favorites && widget.canReorderFavorites)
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
      if (hasMovies || selected == KLiveCategory.movies)
        KCategoryChip(
          label: t.libraries.groupings.movies,
          selected: selected == KLiveCategory.movies,
          onTap: () => _select(KLiveCategory.movies),
        ),
      if (hasSeries || selected == KLiveCategory.series)
        KCategoryChip(
          label: t.libraries.groupings.shows,
          selected: selected == KLiveCategory.series,
          onTap: () => _select(KLiveCategory.series),
        ),
      if (sources.length > 1)
        for (final group in sources)
          KCategoryChip(
            label: group.label,
            selected: selected == KLiveCategory.source && guide.sourceKey == group.key,
            onTap: () => _select(KLiveCategory.source, sourceKey: group.key),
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
          child: Padding(padding: EdgeInsets.symmetric(vertical: 40), child: KLoader(size: 24)),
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
                if (mounted) unawaited(guide.refreshGrabs());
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
