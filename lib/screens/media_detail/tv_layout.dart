part of '../media_detail_screen.dart';

extension _MediaDetailKinoraTvLayout on _MediaDetailScreenState {
  /// One season of the TV tabs, with its watched progress (a check, or a ring
  /// and "3 de 8 episodios" while it is partly watched).
  KTvSeasonOption _tvSeasonOption(int i, MediaItem season) {
    final s = _fresh(season);
    final progress = KSeasonProgress.of(s);
    final total = s.leafCount;
    return KTvSeasonOption(
      label: s.title ?? t.common.seasonNumber(number: (s.index ?? i + 1).toString()),
      count: total == null
          ? null
          : progress != null && progress.isPartial
          ? t.tvDetail.episodeProgress(done: progress.viewed.toString(), total: progress.total.toString())
          : t.tvDetail.episodeCount(n: total),
      episodes: total,
      viewed: s.viewedLeafCount,
    );
  }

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
          // The page paints its own background (it fades in with the route, see KTvRevealBackground).
          backgroundColor: Colors.transparent,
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
    // The route is still landing: the backdrop only. The stream, badge and button work below, and
    // everything that rebuilds it on a data arrival, waits for the route to settle instead of landing in
    // the transition's frames; the page's state (and its baked backdrop) carries over by its key.
    if (!_tvDetailRouteSettled) {
      return KinoraTvDetail(
        key: _tvDetailPageKey,
        item: metadata,
        client: _getArtworkMediaClient(context),
        playLabel: '',
        onPlay: () {},
        revealContent: false,
      );
    }
    final loading = _isLoadingMetadata;
    final source = _phoneMediaSource(context, metadata);
    final traits = KMediaTraits.of(source);
    final rating = metadata.contentRating;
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
          ? t.tvDetail.resumeEpisode(season: season, episode: number)
          : t.tvDetail.watchEpisode(season: season, episode: number);
    } else {
      playLabel = resume ? t.tvDetail.resume : t.common.play;
    }

    final metaParts = [
      _phoneKindLabel(metadata),
      if (metadata.isEpisode && metadata.grandparentTitle != null) metadata.grandparentTitle!,
      ...?metadata.genres?.take(2),
      if (metadata.year != null) metadata.year.toString(),
      ?_phoneMetaText(metadata),
    ];

    final trailer = widget.isOffline ? null : _getPrimaryTrailer();
    final watchlistStates = [
      for (final candidate in _watchlistCandidates) candidate.source.isOnWatchlist(metadata.kind, candidate.ids),
    ];
    // Mi lista and visto: the round buttons after Temporadas y episodios.
    final actions = <KTvDetailAction>[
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
        }(),
      KTvDetailAction(
        icon: Symbols.check_circle_rounded,
        fill: metadata.isWatched ? 1 : 0,
        label: metadata.isWatched ? t.tooltips.markAsUnwatched : t.tooltips.markAsWatched,
        onSelect: () => unawaited(_handleWatchedTogglePressed(metadata)),
      ),
    ];
    // The ⋯ button (the existing actions sheet) closes the row.
    final moreAction = widget.isOffline
        ? null
        : KTvDetailAction(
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
          );

    // Seasons and the selected season's episodes.
    final seriesWithSeasons = metadata.isShow && !_showEpisodesDirectly;
    final seasons = seriesWithSeasons && !_isLoadingSeasons
        ? [for (final (i, season) in _seasons.indexed) _tvSeasonOption(i, season)]
        : const <KTvSeasonOption>[];
    final directEpisodes = (metadata.isShow && _showEpisodesDirectly) || metadata.isSeason;
    final episodesLoading = seriesWithSeasons
        ? _isLoadingSeasons || _isLoadingSeasonEpisodes
        : directEpisodes && (_isLoadingSeasons || _isLoadingEpisodes);
    // A failed load is not "no episodes": the button stays and the screen offers a retry.
    final seasonsFailed = seriesWithSeasons && _seasonsLoadFailed;
    final episodesFailed =
        seasonsFailed ||
        (seriesWithSeasons
            ? _seasonEpisodesFirstPageError && _episodes.isEmpty
            : directEpisodes && _allEpisodesPageError && _episodes.isEmpty);
    final extras = widget.isOffline ? const <MediaItem>[] : (_extras ?? const <MediaItem>[]);
    final roles = metadata.roles ?? const <MediaRole>[];

    // What Play would start straight away: a movie / episode itself, a show's
    // next episode, a season's first. Anything else (collections, a show with
    // no known episode yet) never autoplays.
    final autoPlayable =
        !loading &&
        (metadata.isMovie ||
            metadata.isEpisode ||
            (metadata.isShow && _showPlayEpisode() != null) ||
            (metadata.isSeason && _episodes.isNotEmpty));

    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      builder: (context, hideSpoilers, _) => SettingValueBuilder<bool>(
        pref: SettingsService.tvDetailAutoplayContent,
        builder: (context, autoplayContent, _) => SettingValueBuilder<bool>(
          pref: SettingsService.tvDetailTrailerAutoplay,
          builder: (context, trailerSetting, _) {
            // Autoplaying the content takes precedence over the trailer.
            final contentAutoplay = autoplayContent && autoPlayable;
            final tvTrailerAutoplay = trailerSetting && !contentAutoplay;
            Widget buildDetail({required bool trailerShowing}) {
              final trailingActions = [
                if (trailerShowing)
                  KTvDetailAction(
                    icon: _phoneTrailer.muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded,
                    label: _phoneTrailer.muted ? t.kinoraDetail.unmuteTrailer : t.kinoraDetail.muteTrailer,
                    onSelect: _phoneTrailer.toggleMute,
                  ),
                ?moreAction,
              ];
              return KinoraTvDetail(
                key: _tvDetailPageKey,
                item: metadata,
                client: client,
                clientFor: (_) => mediaClient,
                loading: loading,
                logo: _tvDetailLogo(context, metadata),
                logoSlot: _tvDetailLogoSlot,
                metaParts: metaParts,
                contentRating: rating == null ? null : formatContentRating(rating),
                badges: kTvQualityBadges(traits: traits),
                traits: traits,
                directors: metadata.directors ?? const [],
                playLabel: playLabel,
                progress: progress,
                onPlay: () => unawaited(_playPrimary(context, metadata)),
                playbackChoice: _playbackChoiceFor(context, _playbackTargetItem(metadata)),
                actions: actions,
                trailingActions: trailingActions,
                // The page's own synopsis, never the next episode's (a spoiler).
                synopsis: metadata.summary,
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
                directEpisodes: directEpisodes,
                episodesLoading: episodesLoading,
                episodesFailed: episodesFailed,
                onRetryEpisodes: () {
                  if (!_canUseDetail) return;
                  if (seasonsFailed) {
                    unawaited(_loadSeasons());
                  } else if (seriesWithSeasons) {
                    unawaited(_fetchSeasonEpisodes(_selectedSeasonIndex));
                  } else {
                    unawaited(_fetchAllEpisodes());
                  }
                },
                onLoadMoreEpisodes: () {
                  // Focus near the end of the row: one more page, as the phone does at the end of its list.
                  if (_episodeListHasMore && !_episodeListLoadingMore) unawaited(_loadMoreEpisodeList());
                },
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
                cast: [
                  for (final actor in roles)
                    KTvCastEntry(name: actor.tag, role: actor.role, imagePath: actor.thumbPath),
                ],
                onCast: (index) => _navigateToActorMedia(roles[index]),
                heroTrailerBuilder: tvTrailerAutoplay
                    ? (ctx, scroll, heroHeight) => KDetailHeroTrailer(
                        key: ValueKey<String>('tv-trailer:${metadata.globalKey}'),
                        controller: _phoneTrailer,
                        ready:
                            !loading &&
                            _tvDetailRouteSettled &&
                            !widget.isOffline &&
                            _hasLoadedExtras &&
                            !KMotion.lite(ctx) &&
                            TrailerPreview.pick(metadata, _extras) != null,
                        resolve: _resolveTvTrailer,
                        playerFactory: MediaDetailScreen.debugTrailerPlayerFactory ?? VideoPlayerTrailerPlayer.create,
                        scrollController: scroll,
                        heroHeight: heroHeight,
                      )
                    : null,
                onAutoPlay: contentAutoplay ? (intro) => _playPrimary(context, metadata, intro: intro) : null,
                onLeave: _popMediaDetail,
                autoPlayReady: contentAutoplay && _tvDetailRouteSettled && _canUseDetail,
              );
            }

            if (!tvTrailerAutoplay) return buildDetail(trailerShowing: false);
            return ListenableBuilder(
              listenable: _phoneTrailer,
              builder: (context, _) => buildDetail(trailerShowing: _phoneTrailer.videoVisible),
            );
          },
        ),
      ),
    );
  }

  /// Starts fetching and decoding [item]'s clear logo with the exact bounded
  /// provider used by [_tvDetailLogo] (760 x 190, [ImageType.heroLogo]) as soon
  /// as its path is known, so the logo is already decoded when the TV detail
  /// content reveals and before autoplay captures its foreground still.
  void _warmTvHeroLogo(MediaItem item) {
    if (!mounted || widget.isOffline || !kinoraTvLayout(context)) return;
    final path = item.clearLogoPath;
    if (path == null || path.isEmpty) return;
    const width = 760.0;
    const height = 190.0;
    final ratio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.heroLogo);
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: _getArtworkMediaClient(context),
      thumbPath: path,
      maxWidth: width,
      maxHeight: height,
      pixelRatio: ratio,
      imageType: ImageType.heroLogo,
    );
    if (url.isEmpty || url == _tvWarmedLogoUrl) return;
    _tvWarmedLogoUrl = url;
    final (memWidth, memHeight) = MediaImageHelper.getMemCacheDimensions(
      displayWidth: (width * ratio).round(),
      displayHeight: (height * ratio).round(),
      imageType: ImageType.heroLogo,
    );
    final provider = MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: memWidth, memHeight: memHeight);
    _tvDetailLogoSlot.current = provider;
    unawaited(precacheImage(provider, context, onError: (_, _) {}));
  }

  Future<KTrailerSource?> _resolveTvTrailer() async {
    if (!_canUseDetail) return null;
    final trailer = TrailerPreview.pick(_metadata, _extras);
    final client = getServerBoundMediaClient(context);
    if (trailer == null || client == null) return null;
    return TrailerPreview.resolve(client: client, trailer: trailer);
  }

  /// The clear logo, or the title in big bold type when there is none.
  Widget _tvDetailLogo(BuildContext context, MediaItem metadata) {
    return _buildDetailLogoOrTitle(
      context,
      metadata,
      width: 760,
      height: 190,
      availableWidth: 900,
      overDarkArtwork: true,
      logoSlot: _tvDetailLogoSlot,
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
}
