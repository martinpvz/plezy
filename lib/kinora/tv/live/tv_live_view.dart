import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_server_client.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_actions_mixin.dart';
import '../../../screens/livetv/live_tv_refresh_mixin.dart';
import '../../../screens/livetv/livetv_recording_actions.dart';
import '../../glass.dart' show FlatGlassScope;
import '../../livetv/live_schedule.dart';
import '../../livetv/live_clock.dart';
import '../tv_tokens.dart';
import '../../tokens.dart';
import 'tv_live.dart';

/// Kinora TV Live TV page: [KinoraTvLive] on the design canvas, fed by the
/// loaded channels. Channel loading, favourites and the DVR broadcasts stay in
/// `LiveTvScreen`; this widget owns the schedule window it shows.
class KLiveTvTvView extends StatefulWidget {
  const KLiveTvTvView({
    super.key,
    required this.allChannels,
    required this.channels,
    required this.isLoading,
    required this.error,
    required this.onRetry,
    required this.showFavoritesOnly,
    required this.onFavoritesOnlyChanged,
    required this.onSearchGuide,
    required this.onRefresh,
    required this.hasDvr,
    required this.onFocusTopBar,
  });

  /// Every loaded channel (tuning list, program matching).
  final List<LiveTvChannel> allChannels;

  /// Channels after the favourites filter.
  final List<LiveTvChannel> channels;
  final bool isLoading;
  final String? error;
  final VoidCallback onRetry;
  final bool showFavoritesOnly;
  final ValueChanged<bool> onFavoritesOnlyChanged;
  final VoidCallback onSearchGuide;
  final Future<void> Function() onRefresh;
  final bool hasDvr;
  final VoidCallback onFocusTopBar;

  @override
  State<KLiveTvTvView> createState() => KLiveTvTvViewState();
}

enum _Category { all, favorites, movies, series }

class KLiveTvTvViewState extends State<KLiveTvTvView>
    with WidgetsBindingObserver, LiveTvRefreshMixin<KLiveTvTvView>, LiveTvActionsMixin<KLiveTvTvView> {
  final KLiveSchedule _schedule = KLiveSchedule();
  final ValueNotifier<int> _now = ValueNotifier(_epochNow());
  final GlobalKey<KinoraTvLiveState> _liveKey = GlobalKey();

  _Category _category = _Category.all;

  /// Which program airs on each channel in the last build: past a boundary
  /// the Películas / Series chips and the filter are rebuilt.
  int _airing = 0;

  static int _epochNow() => kLiveNow().millisecondsSinceEpoch ~/ 1000;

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
  void didUpdateWidget(KLiveTvTvView oldWidget) {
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
    if (!_schedule.loading && _schedule.needsReanchor(kLiveNow()) && widget.allChannels.isNotEmpty) {
      unawaited(_schedule.load(_multiServer, widget.allChannels, reanchor: true));
    }
  }

  MediaServerClient? _clientFor(String? serverId) {
    final id = serverIdOrNull(serverId);
    return id == null ? null : _multiServer.getClientForServer(id);
  }

  /// The D-pad into the page.
  bool focusInitial() => _liveKey.currentState?.focusInitial() ?? false;

  /// Guide search result: the guide opens on that channel (and program).
  void jumpToChannel(LiveTvChannel channel, {LiveTvProgram? program}) {
    if (_category != _Category.all && !widget.showFavoritesOnly) setState(() => _category = _Category.all);
    WidgetsBinding.instance.addPostFrameCallback((_) => _liveKey.currentState?.jumpTo(channel, program: program));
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
    };
  }

  void _select(_Category category) {
    if (category == _Category.favorites) {
      if (!widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(true);
      return;
    }
    if (widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(false);
    setState(() => _category = category);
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

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final now = _now.value;
    _airing = _airingAt(now);
    final base = widget.channels;
    final hasMovies = base.any((c) => _isMovie(_schedule.currentFor(c, now)));
    final hasSeries = base.any((c) => _isSeries(_schedule.currentFor(c, now)));
    final selected = widget.showFavoritesOnly ? _Category.favorites : _category;
    final categories = widget.allChannels.isEmpty
        ? const <KTvLiveCategory>[]
        : [
            KTvLiveCategory(
              label: t.libraries.groupings.all,
              selected: selected == _Category.all,
              onSelect: () => _select(_Category.all),
            ),
            KTvLiveCategory(
              label: t.liveTv.favorites,
              icon: Symbols.star_rounded,
              selected: selected == _Category.favorites,
              onSelect: () => _select(_Category.favorites),
            ),
            if (hasMovies || selected == _Category.movies)
              KTvLiveCategory(
                label: t.libraries.groupings.movies,
                selected: selected == _Category.movies,
                onSelect: () => _select(_Category.movies),
              ),
            if (hasSeries || selected == _Category.series)
              KTvLiveCategory(
                label: t.libraries.groupings.shows,
                selected: selected == _Category.series,
                onSelect: () => _select(_Category.series),
              ),
          ];
    final favoritesEmpty = widget.showFavoritesOnly && widget.channels.isEmpty && widget.allChannels.isNotEmpty;
    return Material(
      color: KColors.bg,
      child: FlatGlassScope(
        child: KTvCanvas(
          child: KinoraTvLive(
            key: _liveKey,
            schedule: _schedule,
            channels: _visibleChannels(),
            now: _now,
            categories: categories,
            loading: widget.isLoading,
            errorMessage: widget.error,
            onRetry: widget.onRetry,
            emptyMessage: favoritesEmpty ? t.liveTv.noFavoriteChannels : t.liveTv.noChannels,
            clientFor: (channel) => _clientFor(channel.serverId),
            isRecording: _schedule.isRecordingScheduled,
            onWatch: (channel) => unawaited(tuneChannel(channel)),
            onProgram: _openProgram,
            onRecord: widget.hasDvr ? (channel, program) => unawaited(_record(channel, program)) : null,
            onFocusTopBar: widget.onFocusTopBar,
            onSearchGuide: widget.onSearchGuide,
          ),
        ),
      ),
    );
  }
}
