import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../screens/livetv/live_tv_actions_mixin.dart';
import '../../../screens/livetv/live_tv_refresh_mixin.dart';
import '../../data/k_live_guide_controller.dart';
import '../../glass.dart' show FlatGlassScope;
import '../../livetv/live_guide_host.dart';
import '../tv_tokens.dart';
import '../../tokens.dart';
import 'tv_live.dart';

/// Kinora TV Live TV page: [KinoraTvLive] on the design canvas, fed by the
/// loaded channels. Channel loading, favourites and the DVR broadcasts stay in
/// `LiveTvScreen`; the schedule, the clock and the filters are
/// `KLiveGuideController`'s (the same one the phone page renders).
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

class KLiveTvTvViewState extends State<KLiveTvTvView>
    with
        WidgetsBindingObserver,
        LiveTvRefreshMixin<KLiveTvTvView>,
        LiveTvActionsMixin<KLiveTvTvView>,
        KLiveGuideHost<KLiveTvTvView> {
  final GlobalKey<KinoraTvLiveState> _liveKey = GlobalKey();

  @override
  List<LiveTvChannel> get liveTvChannels => widget.allChannels;

  /// The D-pad into the page.
  bool focusInitial() => _liveKey.currentState?.focusInitial() ?? false;

  /// Guide search result: the guide opens on that channel (and program).
  void jumpToChannel(LiveTvChannel channel, {LiveTvProgram? program}) {
    if (guide.category != KLiveCategory.all && !widget.showFavoritesOnly) guide.showAll();
    WidgetsBinding.instance.addPostFrameCallback((_) => _liveKey.currentState?.jumpTo(channel, program: program));
  }

  // ---------------------------------------------------------------------------
  // Filtering
  // ---------------------------------------------------------------------------

  void _select(KLiveCategory category) {
    if (category == KLiveCategory.favorites) {
      if (!widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(true);
      return;
    }
    if (widget.showFavoritesOnly) widget.onFavoritesOnlyChanged(false);
    guide.select(category);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final base = widget.channels;
    final hasMovies = guide.anyAiringMovie(base);
    final hasSeries = guide.anyAiringSeries(base);
    final selected = guide.effectiveCategory(favoritesOnly: widget.showFavoritesOnly);
    final categories = widget.allChannels.isEmpty
        ? const <KTvLiveCategory>[]
        : [
            KTvLiveCategory(
              label: t.libraries.groupings.all,
              selected: selected == KLiveCategory.all,
              onSelect: () => _select(KLiveCategory.all),
            ),
            KTvLiveCategory(
              label: t.liveTv.favorites,
              icon: Symbols.star_rounded,
              selected: selected == KLiveCategory.favorites,
              onSelect: () => _select(KLiveCategory.favorites),
            ),
            if (hasMovies || selected == KLiveCategory.movies)
              KTvLiveCategory(
                label: t.libraries.groupings.movies,
                selected: selected == KLiveCategory.movies,
                onSelect: () => _select(KLiveCategory.movies),
              ),
            if (hasSeries || selected == KLiveCategory.series)
              KTvLiveCategory(
                label: t.libraries.groupings.shows,
                selected: selected == KLiveCategory.series,
                onSelect: () => _select(KLiveCategory.series),
              ),
          ];
    final favoritesEmpty = widget.showFavoritesOnly && widget.channels.isEmpty && widget.allChannels.isNotEmpty;
    return Material(
      color: KColors.bg,
      child: FlatGlassScope(
        child: KTvCanvas(
          child: KinoraTvLive(
            key: _liveKey,
            schedule: guide.schedule,
            channels: guide.visibleChannels(widget.channels, favoritesOnly: widget.showFavoritesOnly),
            now: guide.now,
            categories: categories,
            loading: widget.isLoading,
            errorMessage: widget.error ?? (guide.guideFailed ? t.errors.unableToLoad(context: t.liveTv.title) : null),
            guideFailed: widget.error == null && guide.guideFailed,
            onRetry: widget.error == null && guide.guideFailed ? () => unawaited(guide.retry()) : widget.onRetry,
            emptyMessage: favoritesEmpty ? t.liveTv.noFavoriteChannels : t.liveTv.noChannels,
            clientFor: (channel) => clientFor(channel.serverId),
            isRecording: guide.schedule.isRecordingScheduled,
            onWatch: (channel) => unawaited(tuneChannel(channel)),
            onProgram: openProgram,
            onRecord: widget.hasDvr ? (channel, program) => unawaited(recordOn(channel, program)) : null,
            onFocusTopBar: widget.onFocusTopBar,
            onSearchGuide: widget.onSearchGuide,
          ),
        ),
      ),
    );
  }
}
