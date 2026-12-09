part of '../media_detail_screen.dart';

extension _MediaDetailKinoraTvLayout on _MediaDetailScreenState {
  /// The Kinora TV page (Pelicula.dc.html / Detalle.dc.html): the screen
  /// supplies the data, the playback and the navigation, [KinoraTvDetail]
  /// draws and focuses it. See `lib/kinora/tv/detail/tv_detail.dart`.
  Widget _buildKinoraTvDetail(BuildContext context, MediaItem metadata) {
    final blockSystemBack = InputModeTracker.shouldBlockSystemBack(context);
    return OverlaySheetHost(
      canPop: !blockSystemBack,
      onSystemBack: _handleMediaDetailSystemBack,
      child: Focus(
        onKeyEvent: _handleMediaDetailBackKey,
        child: Scaffold(
          backgroundColor: KColors.bg,
          // Below the host: the ⋯ actions panel needs it.
          body: Builder(
            builder: (context) => KTvCanvas(
              child: ValueListenableBuilder<int>(
                valueListenable: _playbackStatusRevision,
                builder: (context, _, _) => _tvDetailContent(context, metadata),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tvDetailContent(BuildContext context, MediaItem metadata) {
    final loading = _isLoadingMetadata;
    final source = _phoneMediaSource(context, metadata);
    final traits = KMediaTraits.of(source);
    final rating = metadata.contentRating;
    final synopsis = _phoneSynopsis(metadata);
    final client = _getArtworkMediaClient(context);
    final mediaClient = _getMediaClientForMetadata(context);

    // Label and resume progress: for a show, the episode Play would start.
    final MediaItem? playEpisode = metadata.isShow ? _showPlayEpisode() : null;
    final progressItem = playEpisode == null ? metadata : _fresh(playEpisode);
    final offset = progressItem.viewOffsetMs ?? 0;
    final duration = progressItem.durationMs ?? 0;
    final resume = hasMeaningfulProgress(offset, duration) && !metadata.isSeason;
    final progress = resume && duration > 0 ? (offset / duration).clamp(0.0, 1.0) : null;
    final String playLabel;
    if (metadata.isShow) {
      final season = (playEpisode?.parentIndex ?? defaultPlaybackSeason(_seasons)?.index ?? 1).toString();
      final number = (playEpisode?.index ?? 1).toString();
      playLabel = resume
          ? t.kinoraDetail.resumeEpisode(season: season, episode: number)
          : t.kinoraDetail.playEpisode(season: season, episode: number);
    } else {
      playLabel = resume ? t.common.resume : t.common.play;
    }
    final remainingMs = duration - offset;
    final remaining = progress == null || remainingMs <= 0
        ? null
        : t.discover.minutesLeft(minutes: (remainingMs / 60000).ceil().toString());

    final metaLine = [
      if (metadata.isEpisode && metadata.grandparentTitle != null) metadata.grandparentTitle!,
      if (metadata.year != null) metadata.year.toString(),
      ...?metadata.genres?.take(3),
      ?_phoneMetaText(metadata),
    ].join(' · ');

    final trailer = widget.isOffline ? null : _getPrimaryTrailer();
    final watchlistStates = [
      for (final candidate in _watchlistCandidates) candidate.source.isOnWatchlist(metadata.kind, candidate.ids),
    ];
    final actions = <KTvDetailAction>[
      if (trailer != null)
        KTvDetailAction(
          icon: Symbols.movie_rounded,
          label: t.kinoraMenu.trailer,
          onSelect: () =>
              unawaited(navigateToVideoPlayer(context, metadata: trailer, isLaunchCurrent: () => _canUseDetail)),
        ),
      if (_watchlistCandidates.isNotEmpty)
        () {
          final onWatchlist = watchlistStates.contains(true)
              ? true
              : watchlistStates.contains(false)
              ? false
              : null;
          return KTvDetailAction(
            icon: (onWatchlist ?? false) ? Symbols.check_rounded : Symbols.add_rounded,
            label: (onWatchlist ?? false) ? t.explore.removeFromWatchlist : t.explore.addToWatchlist,
            onSelect: () {
              if (onWatchlist != null) unawaited(_handleWatchlistTogglePressed(metadata));
            },
          );
        }()
      else
        KTvDetailAction(
          icon: Symbols.check_circle_rounded,
          fill: metadata.isWatched ? 1 : 0,
          label: metadata.isWatched ? t.tooltips.markAsUnwatched : t.tooltips.markAsWatched,
          onSelect: () => unawaited(_handleWatchedTogglePressed(metadata)),
        ),
      if (!widget.isOffline)
        KTvDetailAction(
          icon: Symbols.more_horiz_rounded,
          label: t.common.options,
          onSelect: () {
            if (!_canUseDetail) return;
            _contextMenuKey.currentState?.showContextMenu(context);
          },
          wrap: (button) => MediaContextMenu(
            key: _contextMenuKey,
            item: metadata,
            onRefresh: (source) => unawaited(_refreshItemInPlace(source)),
            onPlayTrailer: trailer == null
                ? null
                : () => unawaited(
                    navigateToVideoPlayer(context, metadata: trailer, isLaunchCurrent: () => _canUseDetail),
                  ),
            child: button,
          ),
        ),
    ];

    // Seasons and the selected season's episodes.
    final seriesWithSeasons = metadata.isShow && !_showEpisodesDirectly;
    final seasons = seriesWithSeasons && !_isLoadingSeasons
        ? [
            for (final (i, s) in _seasons.indexed)
              KTvSeasonOption(
                label: s.title ?? t.common.seasonNumber(number: (s.index ?? i + 1).toString()),
                count: s.leafCount == null ? null : t.kinoraDetail.episodeCount(n: s.leafCount!),
              ),
          ]
        : const <KTvSeasonOption>[];
    final directEpisodes = (metadata.isShow && _showEpisodesDirectly) || metadata.isSeason;
    final episodesLoading = seriesWithSeasons
        ? _isLoadingSeasons || _isLoadingSeasonEpisodes
        : directEpisodes && (_isLoadingSeasons || _isLoadingEpisodes);
    final extras = widget.isOffline ? const <MediaItem>[] : (_extras ?? const <MediaItem>[]);
    final roles = metadata.roles ?? const <MediaRole>[];

    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      builder: (context, hideSpoilers, _) => KinoraTvDetail(
        item: metadata,
        client: client,
        clientFor: (_) => mediaClient,
        loading: loading,
        kindLabel: _phoneKindLabel(metadata),
        logo: _tvDetailLogo(context, metadata),
        metaLine: metaLine,
        badges: kTvQualityBadges(
          traits: traits,
          contentRating: rating == null ? null : formatContentRating(rating),
          ratings: _titleRatings(metadata),
        ),
        playLabel: playLabel,
        progress: progress,
        remaining: remaining,
        onPlay: () => unawaited(_playPrimary(context, metadata)),
        onBack: _popMediaDetail,
        actions: actions,
        synopsis: synopsis?.text,
        synopsisLead: synopsis?.lead,
        onMoreInfo: () => _openTvInfoPanel(context, metadata),
        extras: extras,
        extraKind: (extra) =>
            primaryTrailer(metadata, [extra]) != null ? t.kinoraMenu.trailer : t.common.mediaKind.clip,
        onPlayExtra: (extra) =>
            unawaited(navigateToVideoPlayer(context, metadata: extra, isLaunchCurrent: () => _canUseDetail)),
        seasons: seasons,
        selectedSeason: _selectedSeasonIndex,
        onSelectSeason: (index) {
          if (_canUseDetail) _selectSeason(index);
        },
        episodes: _isLoadingEpisodes && !seriesWithSeasons ? null : _episodes,
        episodesTitle: directEpisodes ? t.libraries.groupings.episodes : null,
        episodesLoading: episodesLoading,
        nextEpisodeId: metadata.isShow ? _showPlayEpisode()?.id : null,
        hideSpoilers: hideSpoilers,
        onPlayEpisode: (episode) => unawaited(
          navigateToVideoPlayerWithRefresh(
            context,
            metadata: episode,
            isOffline: widget.isOffline,
            onRefresh: () => unawaited(_refreshItemInPlace(episode)),
            isLaunchCurrent: () => _canUseDetail,
          ),
        ),
        cast: [for (final actor in roles) KTvCastEntry(name: actor.tag, role: actor.role, imagePath: actor.thumbPath)],
        onCast: (index) => _navigateToActorMedia(roles[index]),
        related: _relatedHubs,
        onOpen: (item) => unawaited(
          navigateToMediaItem(context, item, onRefresh: (source) => unawaited(_refreshItemInPlace(source))),
        ),
      ),
    );
  }

  /// The clear logo, or the title in 112 / 800 when there is none.
  Widget _tvDetailLogo(BuildContext context, MediaItem metadata) {
    return _buildDetailLogoOrTitle(
      context,
      metadata,
      width: 760,
      height: 200,
      availableWidth: 900,
      overDarkArtwork: true,
      titleBuilder: (_, title) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          maxLines: 1,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 112,
            fontWeight: FontWeight.w800,
            height: 1,
            letterSpacing: -4,
            color: KColors.text,
            shadows: [Shadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 4))],
          ),
        ),
      ),
    );
  }

  /// MÁS: the full synopsis and the file information in the right panel.
  void _openTvInfoPanel(BuildContext context, MediaItem metadata) {
    final source = _phoneMediaSource(context, metadata);
    final traits = KMediaTraits.of(source);
    final synopsis = _phoneSynopsis(metadata);
    final groups = [
      _phoneTechGroup(metadata, withCopyright: false),
      _phoneLanguageGroup(traits),
      _phoneServerGroup(metadata, source, traits),
    ];
    unawaited(
      showKTvSidePanel<void>(
        context,
        builder: (panelContext) => KTvPanelScaffold(
          title: t.discover.overview,
          subtitle: [metadata.displayTitle, if (metadata.year != null) metadata.year.toString()].join(' · '),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (synopsis != null)
                Text(
                  '${synopsis.lead ?? ''}${synopsis.text}',
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 26, height: 1.5, color: Color(0xEBFFFFFF)),
                ),
              for (final group in groups)
                if (!group.isEmpty) ...[
                  const SizedBox(height: 32),
                  Text(
                    group.title,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      color: Color(0x8CFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final entry in group.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 200,
                            child: Text(
                              entry.label,
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 22, color: Color(0x8CFFFFFF)),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              entry.value,
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 22, color: Color(0xFFFFFFFF)),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
            ],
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
}
