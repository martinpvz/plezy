part of '../media_detail_screen.dart';

/// Whether the detail page uses the Kinora phone layout. See [kinoraPhoneLayout].
bool _usesKinoraPhoneLayout(BuildContext context) => kinoraPhoneLayout(context);

extension _MediaDetailPhoneLayout on _MediaDetailScreenState {
  /// The page. While [loading] (the full metadata is still on its way, or it
  /// arrived mid-flight) it is the same tree with a spinner for the hero
  /// content and no rows: the hero artwork keeps its state when the content
  /// arrives, so the backdrop it showed from its first frame is not requested
  /// (or faded in) a second time.
  Widget _buildPhoneDetail(BuildContext context, MediaItem metadata, {bool loading = false}) {
    final size = MediaQuery.sizeOf(context);
    final heroHeight = kinoraDetailHeroHeight(size, tablet: kinoraTablet(context));
    _phoneHeroHeight = heroHeight;
    final blockSystemBack = InputModeTracker.shouldBlockSystemBack(context);

    return PrimaryScrollController(
      controller: _scrollController,
      child: OverlaySheetHost(
        canPop: !blockSystemBack,
        onSystemBack: _handleMediaDetailSystemBack,
        child: Focus(
          onKeyEvent: _handleMediaDetailBackKey,
          child: Scaffold(
            backgroundColor: KColors.bg,
            body: Builder(
              // Below the OverlaySheetHost: sheets ("MÁS", rating…) need it.
              builder: (context) => Stack(
                children: [
                  // Glass in the scrolling page (action row, MÁS) stays flat:
                  // no backdrop reads while scrolling or during the route
                  // flight. The fixed top bar keeps real glass.
                  FlatGlassScope(
                    child: CustomScrollView(
                      primary: true,
                      slivers: [
                        SliverToBoxAdapter(
                          child: _buildPhoneHero(context, metadata, size.width, heroHeight, loading: loading),
                        ),
                        // Built once the route has landed (rows, cast and info
                        // are off screen during the flight anyway), and then
                        // over a few frames: the hero content first, the first
                        // row next, the rest after it.
                        if (!loading && _phoneRouteSettled)
                          KStagedSliverList(
                            children: _desktopInsetSections(context, _buildPhoneSections(context, metadata)),
                          ),
                        SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 48)),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    // Held, not flat, while the route flies in: the same widgets
                    // either way (the filter is only disabled), and when the
                    // route completes the tint eases from the flight's to the
                    // glass tint ([GlassSurface.settleDuration]) instead of
                    // switching in one frame.
                    child: GlassHold(
                      held: !_phoneRouteCompleted,
                      child: KDetailTopBar(
                        revealed: _phoneHeaderRevealed,
                        title: metadata.displayTitle,
                        onBack: _popMediaDetail,
                        backTooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        backFocusNode: _backButtonFocusNode,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Takes no room until the hero's trailer is on
                            // screen; then it sits left of Share.
                            KDetailTrailerMuteButton(
                              controller: _phoneTrailer,
                              muteTooltip: t.kinoraDetail.muteTrailer,
                              unmuteTooltip: t.kinoraDetail.unmuteTrailer,
                              gap: !loading && !widget.isOffline && canLinkItem(metadata) ? 10 : 0,
                            ),
                            if (!loading && !widget.isOffline && canLinkItem(metadata))
                              KGlassIconButton(
                                icon: Symbols.ios_share_rounded,
                                size: 42,
                                iconSize: 20,
                                tooltip: t.kinoraDetail.share,
                                onTap: () => unawaited(showItemLinkDialog(context, metadata)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Desktop: the sections start where the mockup's do, clear of the sidebar
  /// (the hero stays full-bleed behind it). Rows scroll inside the inset.
  List<Widget> _desktopInsetSections(BuildContext context, List<Widget> sections) {
    if (!kinoraDesktop(context)) return sections;
    final inset = kinoraSidebarInset(context) + 4;
    return [
      for (final section in sections)
        // A hub row pads itself by the sidebar's width (and scrolls under the
        // sidebar, as on Home): padding it here too would add the inset twice.
        if (section is RepaintBoundary && section.child is HubSection)
          section
        else
          Padding(
            padding: EdgeInsetsDirectional.only(start: inset),
            child: section,
          ),
    ];
  }

  // ---------------------------------------------------------------- hero ---

  /// The hero logo's slot for a [screenWidth]-wide page (see
  /// [_buildPhoneHeroContent]: the content column is the width less 40).
  /// A tablet's slot is 1.25x ([KTablet.cardScale]) so the logo is not lost on
  /// the big screen.
  static Size _phoneHeroLogoSlot(double screenWidth, {bool tablet = false}) => tablet
      ? Size(math.min(300 * KTablet.cardScale, screenWidth - 40), 92 * KTablet.cardScale)
      : Size(math.min(300, screenWidth - 40), 92);

  /// Starts fetching and decoding [item]'s clear logo with the same provider
  /// the hero's [ClearLogoImage] resolves, as soon as its path is known (the
  /// card's item at the page's first frame, or the full record that arrives
  /// mid-flight). The hero content is built when the route lands; without
  /// this the logo was only asked for then and popped into an empty slot
  /// ~0.5 s later on a first visit.
  void _warmPhoneHeroLogo(MediaItem item) {
    if (!mounted || widget.isOffline || !_usesKinoraPhoneLayout(context)) return;
    final path = item.clearLogoPath;
    if (path == null || path.isEmpty) return;
    final slot = _phoneHeroLogoSlot(MediaQuery.sizeOf(context).width, tablet: kinoraTablet(context));
    final ratio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.heroLogo);
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: _getArtworkMediaClient(context),
      thumbPath: path,
      maxWidth: slot.width,
      maxHeight: slot.height,
      pixelRatio: ratio,
      imageType: ImageType.heroLogo,
    );
    if (url.isEmpty || url == _phoneWarmedLogoUrl) return;
    _phoneWarmedLogoUrl = url;
    final (memWidth, memHeight) = MediaImageHelper.getMemCacheDimensions(
      displayWidth: (slot.width * ratio).round(),
      displayHeight: (slot.height * ratio).round(),
      imageType: ImageType.heroLogo,
    );
    // The phone hero is always dark, so its logo has no tone target (see
    // _buildDetailLogoOrTitle's overDarkArtwork): the plain bounded provider.
    final provider = MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: memWidth, memHeight: memHeight);
    // A failure is the hero's to show (it falls back to the title).
    unawaited(precacheImage(provider, context, onError: (_, _) {}));
  }

  Widget _buildPhoneHero(
    BuildContext context,
    MediaItem metadata,
    double width,
    double height, {
    bool loading = false,
  }) {
    return KDetailHero(
      height: height,
      scrollController: _scrollController,
      artwork: Stack(
        fit: StackFit.expand,
        children: [
          _buildPhoneHeroArtwork(context, metadata, width, height),
          // Last, so it covers the backdrop it cross-fades from. Builds
          // nothing until its video has drawn a frame.
          _buildPhoneHeroTrailer(context, metadata, height, loading: loading),
        ],
      ),
      // While the page flies in the slot stays empty (the content is built
      // when it lands); a spinner only shows if the record is still loading
      // after that, so the common case has nothing flash by.
      content: loading
          ? SizedBox(height: 150, child: _phoneRouteSettled ? const Center(child: KLoader()) : null)
          : _KHeroContentReveal(
              animate: _phoneWaitedToRevealHero,
              child: _buildPhoneHeroContent(context, metadata, width - 40),
            ),
    );
  }

  /// The hero's artwork: one picture, the same from the page's first frame to
  /// its last.
  ///
  /// It is chosen from the item the card handed over and then pinned: the
  /// full record that arrives a moment later may list its backdrops in another
  /// order (or more of them), and following it would swap the picture under
  /// the user. It does not rotate either. Its provider is the one the card
  /// warmed when it was touched ([KDetailHeroImage.warm]), so it is normally
  /// decoded already and painted at once; only an image that still has to be
  /// loaded fades in, once, over the card's blurred artwork. No second
  /// backdrop is ever shown in its place.
  Widget _buildPhoneHeroArtwork(BuildContext context, MediaItem metadata, double width, double height) {
    final candidates = KDetailHeroImage.candidatesFor(metadata, Size(width, height));
    final key = metadata.globalKey;
    if (_phoneHeroKey != key) {
      _phoneHeroKey = key;
      _phoneHeroPath = null;
      _phoneHeroSkipStandIn = KDetailHeroImage.isDecoded(key);
    }
    final pinned = _phoneHeroPath ??= candidates.firstOrNull;
    // Never black: until the backdrop is decoded the hero shows the card's
    // artwork, blurred and darkened (see [KDetailHeroPlaceholder]); the
    // backdrop fades in over it, once. When the real backdrop is already
    // decoded in the cache from warming, skip baking the hidden stand-in on
    // frame 1.
    const alignment = Alignment(0, -0.6);
    final standIn = KDetailHeroPlaceholder(
      source: _phoneHeroSkipStandIn && pinned != null ? null : KDetailRoute.of(context)?.heroArt,
      alignment: alignment,
    );
    if (pinned == null) return standIn;
    final backdrop = blurArtwork(
      CyclingMediaBackdrop(
        mediaKey: key,
        imagePaths: [pinned],
        fallbackImagePaths: candidates,
        client: _getArtworkMediaClient(context),
        localArtworkPathResolver: widget.isOffline ? (path) => _offlineArtworkCandidatePath(context, path) : null,
        allowNetwork: !widget.isOffline,
        width: width,
        height: height,
        alignment: alignment,
        fallbackColor: const Color(0x00000000),
        fadeInInitial: true,
        fadeDuration: const Duration(milliseconds: 260),
        onFirstArtwork: () => KDetailHeroImage.release(key),
      ),
    );
    return Stack(fit: StackFit.expand, children: [standIn, backdrop]);
  }

  /// The hero's trailer (see [KDetailHeroTrailer]). It stays inert until the
  /// page is at rest with its content and its extras: the route has finished
  /// ([_phoneRouteCompleted], not just landed), the record is in, and the
  /// "Trailers & Extras" fetch has answered with something to preview. Only
  /// then does its idle delay start; nothing about it exists during the
  /// flight or the content reveal.
  Widget _buildPhoneHeroTrailer(BuildContext context, MediaItem metadata, double height, {required bool loading}) {
    final ready =
        !loading &&
        _phoneRouteCompleted &&
        !widget.isOffline &&
        _hasLoadedExtras &&
        !KMotion.lite(context) &&
        SettingsService.instanceOrNull?.read(SettingsService.trailerAutoplay) != TrailerAutoplay.never &&
        TrailerPreview.pick(metadata, _extras) != null;
    return KDetailHeroTrailer(
      key: ValueKey<String>('trailer:${metadata.globalKey}'),
      controller: _phoneTrailer,
      ready: ready,
      resolve: _resolvePhoneTrailer,
      playerFactory: MediaDetailScreen.debugTrailerPlayerFactory ?? VideoPlayerTrailerPlayer.create,
      scrollController: _scrollController,
      heroHeight: height,
    );
  }

  /// Asked once the page has sat idle: where the trailer plays from, or null
  /// (none, not on this connection, the server has nothing playable).
  Future<KTrailerSource?> _resolvePhoneTrailer() async {
    if (!_canUseDetail) return null;
    final trailer = TrailerPreview.pick(_metadata, _extras);
    final client = getServerBoundMediaClient(context);
    if (trailer == null || client == null) return null;
    if (!await TrailerPreview.allowedNow()) return null;
    if (!_canUseDetail) return null;
    return TrailerPreview.resolve(client: client, trailer: trailer);
  }

  // Always the kind: "new" is left to the artwork's own overlays (e.g.
  // Kometa's), which a second "Nuevo" here would only repeat.
  String _phoneKindLabel(MediaItem metadata) {
    return switch (metadata.kind) {
      MediaKind.show => t.common.mediaKind.show,
      MediaKind.season => t.common.mediaKind.season,
      MediaKind.episode => t.common.mediaKind.episode,
      _ => t.common.mediaKind.movie,
    };
  }

  Widget _buildPhoneHeroContent(BuildContext context, MediaItem metadata, double width) {
    final genreLine = [
      if (metadata.isEpisode && metadata.grandparentTitle != null) metadata.grandparentTitle!,
      ...?metadata.genres?.take(2),
      if (metadata.year != null) metadata.year.toString(),
    ].join(' · ');

    final synopsis = _phoneSynopsis(metadata);
    // A clear logo is one image and fades through an opacity of its own; the
    // title fallback inside it then draws opaque. Without a logo the title
    // fades its own colours like the rest of the column (see [KRevealAlpha]).
    final hasLogo = metadata.clearLogoPath != null;
    Widget logoOrTitle(Widget child) => hasLogo ? KRevealFade(child: child) : child;
    // Tablets: the column is capped (and centred on a portrait tablet, left
    // aligned on a landscape one, on the same 20 px edge as the rows below,
    // see the end of this method).
    final tablet = kinoraTablet(context);
    // Desktop: centred in the space beside the sidebar, like the mockup.
    final desktop = kinoraDesktop(context);
    final leftAligned = kinoraTabletLandscape(context) && !desktop;
    final columnWidth = tablet ? math.min(width, KTablet.contentMaxWidth) : width;
    final slot = _phoneHeroLogoSlot(width + 40, tablet: tablet);
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: leftAligned ? AlignmentDirectional.centerStart : Alignment.center,
          child: KHeroCapsule(_phoneKindLabel(metadata)),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: leftAligned ? AlignmentDirectional.centerStart : Alignment.center,
          child: logoOrTitle(
            _buildDetailLogoOrTitle(
              context,
              metadata,
              // Same slot [_warmPhoneHeroLogo] fetches for (width = page - 40).
              width: slot.width,
              height: slot.height,
              availableWidth: columnWidth,
              alignment: leftAligned ? Alignment.centerLeft : Alignment.center,
              overDarkArtwork: true,
              // In a Builder: the builder's own context may be the page's,
              // above the reveal.
              titleBuilder: (_, title) => Builder(
                builder: (context) {
                  final reveal = KRevealAlpha.of(context);
                  return FittingTitleText(
                    title,
                    textAlign: leftAligned ? TextAlign.start : TextAlign.center,
                    alignment: leftAligned ? Alignment.centerLeft : Alignment.center,
                    style: KText.largeTitle.copyWith(
                      fontSize: desktop ? 72 : (tablet ? 40 * KTablet.cardScale : 40),
                      fontWeight: FontWeight.w800,
                      color: KText.largeTitle.color?.faded(reveal),
                      shadows: [
                        Shadow(
                          color: const Color(0x66000000).faded(reveal),
                          blurRadius: 24,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (genreLine.isNotEmpty) ...[
          const SizedBox(height: 8),
          Builder(
            builder: (context) => Text(
              genreLine,
              textAlign: leftAligned ? TextAlign.start : TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                color: const Color(0xE6FFFFFF).faded(KRevealAlpha.of(context)),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 48,
          child: tablet
              ? Align(
                  alignment: leftAligned ? AlignmentDirectional.centerStart : Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: desktop ? 560 : KTablet.actionRowMaxWidth),
                    child: _buildPhoneActionRow(context, metadata),
                  ),
                )
              : _buildPhoneActionRow(context, metadata),
        ),
        if (synopsis != null) ...[
          const SizedBox(height: 14),
          KClampedSynopsis(
            text: synopsis.text,
            lead: synopsis.lead,
            moreLabel: t.kinoraDetail.more,
            onMore: () => _openPhoneInfoSheet(context, metadata),
          ),
        ],
        const SizedBox(height: 10),
        ValueListenableBuilder<int>(
          valueListenable: _playbackStatusRevision,
          builder: (context, _, _) {
            final traits = KMediaTraits.of(_phoneMediaSource(context, metadata));
            return KMetaLine(text: _phoneMetaText(metadata), badges: _phoneBadges(metadata, traits));
          },
        ),
      ],
    );
    if (!tablet) return column;
    return Align(
      heightFactor: 1,
      alignment: leftAligned ? AlignmentDirectional.bottomStart : Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: desktop ? kinoraSidebarInset(context) : 0),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: columnWidth),
          child: column,
        ),
      ),
    );
  }

  /// The synopsis the hero shows: for a show, the episode Play would start
  /// (bold "T1, E3 · Title:" lead) unless spoilers are hidden; otherwise the
  /// item's own summary.
  ({String text, String? lead})? _phoneSynopsis(MediaItem metadata) {
    if (metadata.isShow) {
      final episode = _showPlayEpisode();
      final summary = episode?.summary;
      final hide = SettingsService.instance.read(SettingsService.hideSpoilers) && (episode?.shouldHideSpoiler ?? false);
      if (episode != null && summary != null && summary.isNotEmpty && !hide) {
        return (
          text: summary,
          lead: t.kinoraDetail.episodeLead(
            season: (episode.parentIndex ?? 0).toString(),
            episode: (episode.index ?? 0).toString(),
            title: episode.title ?? '',
          ),
        );
      }
    }
    final summary = metadata.summary;
    if (summary == null || summary.isEmpty) return null;
    return (text: summary, lead: null);
  }

  String? _phoneMetaText(MediaItem metadata) {
    if (metadata.isShow) {
      final count = _seasons.isNotEmpty ? _seasons.length : metadata.childCount;
      return count == null || count == 0 ? null : t.kinoraDetail.seasonCount(n: count);
    }
    if (metadata.isSeason) {
      final count = metadata.leafCount;
      return count == null ? null : t.kinoraDetail.episodeCount(n: count);
    }
    final duration = metadata.durationMs;
    return duration == null ? null : formatDurationTextual(duration);
  }

  List<Widget> _phoneBadges(MediaItem metadata, KMediaTraits traits) {
    final rating = metadata.contentRating;
    return kQualityBadges(
      traits: traits,
      contentRating: rating == null ? null : formatContentRating(rating),
      ratings: _titleRatings(metadata),
    );
  }

  /// The item whose file describes this page (Play's target), with the full
  /// record a probe fetched when the listing carried no streams.
  MediaItem? _phoneMediaSource(BuildContext context, MediaItem metadata) {
    final target = _playbackTargetItem(metadata);
    if (target == null) return null;
    final probed = _probedPlaybackItems[target.globalKey] ?? _playbackSources[target.globalKey]?.item;
    if (probed != null) return probed;
    final hasStreams = target.mediaVersions?.any((v) => v.parts.any((part) => part.streams.isNotEmpty)) ?? false;
    if (!hasStreams && !widget.isOffline) _scheduleTargetProbe(context, target);
    return target;
  }

  // ------------------------------------------------------------- actions ---

  Widget _buildPhoneActionRow(BuildContext context, MediaItem metadata) {
    // Label, resume progress.
    final MediaItem? episode = metadata.isShow ? _showPlayEpisode() : null;
    final MediaItem progressItem = episode == null ? metadata : _fresh(episode);
    final offset = progressItem.viewOffsetMs ?? 0;
    final duration = progressItem.durationMs ?? 0;
    final resume = hasMeaningfulProgress(offset, duration) && !(metadata.isSeason);
    final progress = resume && duration > 0 ? offset / duration : null;
    final String label;
    if (metadata.isShow) {
      final season = (episode?.parentIndex ?? defaultPlaybackSeason(_seasons)?.index ?? 1).toString();
      final number = (episode?.index ?? 1).toString();
      label = resume
          ? t.kinoraDetail.resumeEpisode(season: season, episode: number)
          : t.kinoraDetail.playEpisode(season: season, episode: number);
    } else {
      label = resume ? t.common.resume : t.common.play;
    }
    final choice = _playbackChoiceFor(context, _playbackTargetItem(metadata));

    // Secondary buttons, in the order they give way when the row is tight.
    // Everything dropped stays one tap away in the ⋯ menu.
    final Widget watchButton;
    final Widget? downloadButton;
    final Widget? moreButton;

    // Watchlist (when a catalog source knows the item), else watched toggle.
    final watchlistStates = [
      for (final candidate in _watchlistCandidates) candidate.source.isOnWatchlist(metadata.kind, candidate.ids),
    ];
    if (_watchlistCandidates.isNotEmpty) {
      final bool? onWatchlist = watchlistStates.contains(true)
          ? true
          : watchlistStates.contains(false)
          ? false
          : null;
      watchButton = KeyedSubtree(
        key: _watchlistButtonKey,
        child: KGlassIconButton(
          icon: (onWatchlist ?? false) ? Symbols.check_rounded : Symbols.add_rounded,
          tooltip: (onWatchlist ?? false) ? t.explore.removeFromWatchlist : t.explore.addToWatchlist,
          onTap: onWatchlist == null ? null : () => unawaited(_handleWatchlistTogglePressed(metadata)),
        ),
      );
    } else {
      watchButton = KGlassIconButton(
        icon: Symbols.check_circle_rounded,
        fill: metadata.isWatched ? 1 : 0,
        tooltip: metadata.isWatched ? t.tooltips.markAsUnwatched : t.tooltips.markAsWatched,
        onTap: () => unawaited(_handleWatchedTogglePressed(metadata)),
      );
    }

    if (!widget.isOffline && !PlatformDetector.isAppleTV()) {
      downloadButton = Consumer<DownloadProvider>(
        builder: (context, downloadProvider, _) {
          final spec = _downloadButtonSpec(context, downloadProvider, metadata, iconSize: 22);
          return KGlassIconButton(
            icon: Symbols.download_rounded,
            tooltip: spec.tooltip,
            onTap: spec.interactive ? () => unawaited(_handleDownloadButtonPressed(context, metadata)) : null,
            child: IconTheme(
              data: IconThemeData(color: Colors.white.faded(KRevealAlpha.of(context)), size: 22),
              child: spec.icon,
            ),
          );
        },
      );
    } else {
      downloadButton = null;
    }

    if (!widget.isOffline) {
      final trailer = _getPrimaryTrailer();
      moreButton = MediaContextMenu(
        key: _contextMenuKey,
        item: metadata,
        onRefresh: (source) => unawaited(_refreshItemInPlace(source)),
        onPlayTrailer: trailer == null
            ? null
            : () => unawaited(navigateToVideoPlayer(context, metadata: trailer, isLaunchCurrent: () => _canUseDetail)),
        child: Builder(
          builder: (buttonContext) => KGlassIconButton(
            icon: Symbols.more_horiz_rounded,
            tooltip: t.common.options,
            onTap: () {
              if (!_canUseDetail) return;
              final box = buttonContext.findRenderObject() as RenderBox?;
              final position = box?.localToGlobal(box.size.center(Offset.zero));
              _contextMenuKey.currentState?.showContextMenu(buttonContext, position: position);
            },
          ),
        ),
      );
    } else {
      moreButton = null;
    }

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[?choice]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          // Each side button costs its 48 px circle plus the 12 px gap. Play keeps
          // its full label: when it would not fit, shed the resume bar, then the
          // download button, then the quality and watch buttons (all of which the
          // ⋯ menu also offers, quality as "Play version"; without it nothing is
          // shed). Download goes before quality so a ~412 dp phone keeps it.
          const slot = 60.0;
          var showProgress = progress != null && progress > 0;
          var showQuality = choice != null && choice.available;
          var showDownload = downloadButton != null;
          var showWatch = true;
          double sideWidth() =>
              ((showQuality ? 1 : 0) + (showDownload ? 1 : 0) + (showWatch ? 1 : 0) + (moreButton != null ? 1 : 0)) *
              slot;
          double need() => KPlayPill.preferredWidth(context, label, progress: showProgress);
          bool fits() => need() + sideWidth() <= constraints.maxWidth;
          if (moreButton != null && constraints.hasBoundedWidth) {
            if (!fits() && showProgress) showProgress = false;
            if (!fits() && showDownload) showDownload = false;
            if (!fits() && showQuality) showQuality = false;
            if (!fits() && showWatch) showWatch = false;
          }
          return Row(
            children: [
              Expanded(
                child: KPlayPill(
                  label: label,
                  progress: showProgress ? progress : null,
                  focusNode: _playButtonFocusNode,
                  onTap: () => unawaited(_playPrimary(context, metadata)),
                  onNavigateDown: _focusBelowActionRow,
                ),
              ),
              if (showQuality) ...[const SizedBox(width: 12), _buildQualityButton(context, choice!)],
              if (showWatch) ...[const SizedBox(width: 12), watchButton],
              if (showDownload) ...[const SizedBox(width: 12), downloadButton!],
              if (moreButton != null) ...[const SizedBox(width: 12), moreButton],
            ],
          );
        },
      ),
    );
  }

  /// The round glass button after Play: the resolution Play will deliver as
  /// text; opens the "Reproducir en…" sheet.
  Widget _buildQualityButton(BuildContext context, KPlaybackChoice choice) {
    final label = choice.label;
    // Builder: the button's own context, to anchor the desktop popover to it.
    return Builder(
      builder: (buttonContext) => KGlassIconButton(
        key: const ValueKey('kdetail-quality-button'),
        icon: Symbols.tune_rounded,
        tooltip: t.kinoraDetail.qualityButton(label: label ?? t.videoControls.qualityOriginal),
        onTap: () {
          if (!_canUseDetail) return;
          final box = buttonContext.findRenderObject();
          if (kinoraDesktop(context) && box is RenderBox && box.attached) {
            final anchor = box.localToGlobal(Offset.zero) & box.size;
            unawaited(showKPlaybackChoicePopover(context, choice, anchor: anchor));
            return;
          }
          unawaited(showKPlaybackChoiceSheet(context, choice));
        },
        child: KPlaybackChoiceGlyph(label: label, color: Colors.white.faded(KRevealAlpha.of(context))),
      ),
    );
  }

  // ------------------------------------------------------------ sections ---

  List<Widget> _buildPhoneSections(BuildContext context, MediaItem metadata) {
    final sections = <Widget>[];
    void gap([double h = KSpace.sectionGap]) => sections.add(SizedBox(height: h));

    // Seasons / episodes.
    if (metadata.isShow && !_showEpisodesDirectly) {
      gap(26);
      if (_isLoadingSeasons) {
        // As tall as the season header and episode row it turns into.
        sections.add(_phoneLoadingRow(height: 40 + kEpisodeRowHeight(context)));
      } else if (_seasonsLoadFailed) {
        sections.add(_phonePadded(_sectionError(t.messages.seasonsLoadFailed, () => unawaited(_loadSeasons()))));
      } else if (_seasons.isEmpty) {
        sections.add(_phonePadded(_sectionEmpty(context, t.messages.noSeasonsFound)));
      } else {
        sections.add(
          KeyedSubtree(
            key: _seasonsSectionKey,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 12),
              child: Align(alignment: AlignmentDirectional.centerStart, child: _buildPhoneSeasonHeader(context)),
            ),
          ),
        );
        sections.add(_buildPhoneSeasonEpisodes(context));
      }
    } else if ((metadata.isShow && _showEpisodesDirectly) || metadata.isSeason) {
      gap(26);
      sections.add(KeyedSubtree(key: _seasonsSectionKey, child: KSectionTitle(t.libraries.groupings.episodes)));
      if (_isLoadingSeasons || _isLoadingEpisodes) {
        sections.add(_phoneLoadingRow(height: kEpisodeRowHeight(context)));
      } else if (_allEpisodesPageError && _episodes.isEmpty) {
        sections.add(_phonePadded(_sectionError(t.messages.episodesLoadFailed, () => unawaited(_fetchAllEpisodes()))));
      } else if (_episodes.isNotEmpty) {
        sections.add(_buildPhoneEpisodeRow(context, rowKey: 'episodes'));
      } else {
        sections.add(_phonePadded(_sectionEmpty(context, t.messages.noEpisodesFoundGeneral)));
      }
    }

    // Trailers & extras.
    final extras = _extras;
    if (!widget.isOffline && extras != null && extras.isNotEmpty) {
      gap();
      sections.add(KeyedSubtree(key: _extrasSectionKey, child: KSectionTitle(t.discover.extras)));
      final client = _getMediaClientForMetadata(context);
      final extraWidth = KExtraCard.widthOf(context);
      sections.add(
        SizedBox(
          height: KExtraCard.heightFor(extraWidth),
          child: RepaintBoundary(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
              itemCount: extras.length,
              separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
              itemBuilder: (context, index) {
                final extra = extras[index];
                return KExtraCard(
                  item: extra,
                  client: client,
                  width: extraWidth,
                  onTap: () =>
                      unawaited(navigateToVideoPlayer(context, metadata: extra, isLaunchCurrent: () => _canUseDetail)),
                );
              },
            ),
          ),
        ),
      );
    }

    // Related hubs ("Más como esto", collections, more from…).
    for (var i = 0; i < _relatedHubs.length; i++) {
      gap(i == 0 ? 20 : 4);
      sections.add(
        RepaintBoundary(
          child: HubSection(
            key: _relatedHubKeys[i],
            hub: _relatedHubs[i],
            focusMemory: _hubFocusMemory,
            icon: _getRelatedHubIcon(_relatedHubs[i]),
            onVerticalNavigation: (isUp) => _handleRelatedHubNavigation(i, isUp),
          ),
        ),
      );
    }

    // Cast & crew.
    final roles = metadata.roles;
    if (roles != null && roles.isNotEmpty) {
      gap();
      sections.add(KeyedSubtree(key: _castSectionKey, child: KSectionTitle(t.kinoraDetail.castAndCrew)));
      sections.add(
        CastMemberStrip(
          key: _castStripKey,
          circular: true,
          members: [for (final actor in roles) (name: actor.tag, secondary: actor.role, imagePath: actor.thumbPath)],
          imageClient: getServerBoundMediaClient(context),
          onNavigateUp: _focusSectionDirectlyAboveCast,
          onNavigateDown: _focusSectionBelowCast,
          onMemberTap: (index) => _navigateToActorMedia(roles[index]),
        ),
      );
    }

    // Information (Apple keeps the whole sheet at the bottom of the page too).
    sections.add(
      ValueListenableBuilder<int>(
        valueListenable: _playbackStatusRevision,
        builder: (context, _, _) => _buildPhoneInfoSection(context, metadata),
      ),
    );
    return sections;
  }

  Widget _phonePadded(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
    child: child,
  );

  Widget _phoneLoadingRow({double height = 120}) => SizedBox(
    height: height,
    child: const Center(child: KLoader()),
  );

  /// The selected season's episodes, in a slot that is always one episode row
  /// tall: picking another season must not move anything below (or above) it.
  ///
  /// While the new season loads, the previous season's cards stay where they
  /// are, dimmed and inert; the new row then replaces them in place, scrolled
  /// back to its first episode (it is a new list), and the dim fades away.
  /// The spinner, the error and the empty message sit in the same slot.
  Widget _buildPhoneSeasonEpisodes(BuildContext context) {
    final seasonId = _seasons[_selectedSeasonIndex.clamp(0, _seasons.length - 1)].id;
    final Widget child;
    var busy = false;
    if (_isLoadingSeasonEpisodes) {
      final held = _phoneHeldEpisodes;
      final heldKey = _phoneHeldSeasonId;
      if (held.isEmpty || heldKey == null) {
        child = const Center(child: KLoader());
      } else {
        busy = true;
        child = _buildPhoneEpisodeRow(context, rowKey: heldKey, held: held);
      }
    } else if (_seasonEpisodesFirstPageError && _episodes.isEmpty) {
      _phoneHeldEpisodes = const [];
      child = Center(
        child: _phonePadded(
          _sectionError(t.messages.episodesLoadFailed, () => unawaited(_fetchSeasonEpisodes(_selectedSeasonIndex))),
        ),
      );
    } else if (_episodes.isNotEmpty) {
      _phoneHeldEpisodes = _episodes;
      _phoneHeldSeasonId = seasonId;
      child = _buildPhoneEpisodeRow(context, rowKey: seasonId);
    } else {
      _phoneHeldEpisodes = const [];
      child = Center(child: _phonePadded(_sectionEmpty(context, t.messages.noEpisodesFoundGeneral)));
    }
    return KRowSwapSlot(height: kEpisodeRowHeight(context), busy: busy, child: child);
  }

  Widget _buildPhoneSeasonHeader(BuildContext context) {
    final index = _selectedSeasonIndex.clamp(0, _seasons.length - 1);
    final season = _seasons[index];
    final contextMenuKey = _seasonContextMenuKeys.putIfAbsent(index, () => GlobalKey<MediaContextMenuState>());
    final label = season.title ?? t.common.seasonNumber(number: (season.index ?? index + 1).toString());
    final count = season.leafCount;
    return MediaContextMenu(
      key: contextMenuKey,
      item: season,
      onRefresh: (source) {
        _watchStateChanged = true;
        unawaited(_refreshItemInPlace(source));
      },
      onListRefresh: () {
        if (widget.isOffline) {
          _loadSeasonsFromDownloads();
        } else {
          unawaited(_loadSeasons());
        }
      },
      child: Builder(
        builder: (headerContext) => KSeasonHeader(
          label: label,
          count: count == null ? null : t.kinoraDetail.episodeCount(n: count),
          progress: KSeasonProgress.of(_fresh(season)),
          focusNode: _seasonTabFocusNodes.length > index ? _seasonTabFocusNodes[index] : null,
          onLongPress: () => _showSeasonTabContextMenu(index),
          onTap: _seasons.length < 2
              ? null
              : () async {
                  final box = headerContext.findRenderObject() as RenderBox?;
                  if (box == null) return;
                  final picked = await showKSeasonMenu(
                    headerContext,
                    anchor: box.localToGlobal(Offset.zero) & box.size,
                    labels: [
                      for (final (i, s) in _seasons.indexed)
                        s.title ?? t.common.seasonNumber(number: (s.index ?? i + 1).toString()),
                    ],
                    selected: index,
                    progress: [for (final s in _seasons) KSeasonProgress.of(_fresh(s))],
                  );
                  if (picked != null && picked != _selectedSeasonIndex && _canUseDetail) _selectSeason(picked);
                },
        ),
      ),
    );
  }

  /// The horizontal episode row. [rowKey] names the list it shows (a season):
  /// another key is another list, which starts at its first episode. [held]
  /// shows a previous season's episodes as a still, with no paging or focus,
  /// while the selected one loads.
  Widget _buildPhoneEpisodeRow(BuildContext context, {required Object rowKey, List<MediaItem>? held}) {
    final client = _getMediaClientForMetadata(context);
    final live = held == null;
    final episodes = held ?? _episodes;
    final hasPinnedLastEpisode = live && _hasPinnedLastEpisodeInList;
    final hasTail = live && (_episodeListHasMore || _episodeListLoadingMore || _episodeListPageError);
    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      builder: (context, hideSpoilers, _) => SizedBox(
        height: kEpisodeRowHeight(context),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            if (live &&
                n.metrics.axis == Axis.horizontal &&
                n.metrics.extentAfter < kEpisodeTileWidthOf(context) * 2 &&
                _episodeListHasMore &&
                !_episodeListLoadingMore &&
                !_episodeListPageError) {
              unawaited(_loadMoreEpisodeList());
            }
            return false;
          },
          child: RepaintBoundary(
            child: ListView.separated(
              key: ValueKey<Object>(rowKey),
              addAutomaticKeepAlives: false,
              addSemanticIndexes: false,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
              itemCount: episodes.length + (hasTail ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
              itemBuilder: (context, index) {
                if (index == episodes.length) {
                  return SizedBox(
                    key: _episodeTailKey,
                    width: 96,
                    height: kEpisodeTileWidthOf(context) * 9 / 16,
                    child: Center(
                      child: _episodeListPageError
                          ? KGlassIconButton(
                              icon: Symbols.refresh_rounded,
                              tooltip: t.common.retry,
                              onTap: () => unawaited(_loadMoreEpisodeList()),
                            )
                          : const KLoader(),
                    ),
                  );
                }
                final episode = episodes[index];
                String? localPosterPath;
                if (widget.isOffline && episode.serverId != null) {
                  final artworkRef = context.read<DownloadProvider>().getArtworkPaths(episode.globalKey);
                  localPosterPath = artworkRef?.getLocalPath(
                    DownloadStorageService.instance,
                    ServerId(episode.serverId!),
                  );
                }
                return KEpisodeTile(
                  episode: episode,
                  client: client,
                  isOffline: widget.isOffline,
                  localPosterPath: localPosterPath,
                  hideSpoilers: hideSpoilers,
                  focusNode: live
                      ? _episodeListFocusNode(
                          episode: episode,
                          index: index,
                          hasPinnedLastEpisode: hasPinnedLastEpisode,
                        )
                      : null,
                  onNavigateUp: () => _playButtonFocusNode.requestFocus(),
                  onTap: () => unawaited(
                    navigateToVideoPlayerWithRefresh(
                      context,
                      metadata: episode,
                      isOffline: widget.isOffline,
                      onRefresh: () => unawaited(_refreshItemInPlace(episode)),
                      isLaunchCurrent: () => _canUseDetail,
                    ),
                  ),
                  onRefresh: widget.isOffline ? null : _refreshItemInPlace,
                  onListRefresh: widget.isOffline ? null : _refreshCurrentEpisodes,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------- information ---

  KInfoGroup _phoneTechGroup(MediaItem metadata, {required bool withCopyright}) {
    final released = metadata.originallyAvailableAt;
    final rating = metadata.contentRating;
    final countries = metadata.countries;
    final directors = metadata.directors;
    final writers = metadata.writers;
    final duration = metadata.durationMs;
    final seasonCount = metadata.isShow ? (_seasons.isNotEmpty ? _seasons.length : metadata.childCount) : null;
    final studio = metadata.studio;
    return KInfoGroup(
      title: t.kinoraDetail.technicalSheet,
      entries: [
        if (studio != null && studio.isNotEmpty) (label: t.discover.studio, value: studio),
        if (released != null && released.isNotEmpty)
          (label: t.kinoraDetail.released, value: formatFullDate(released))
        else if (metadata.year != null)
          (label: t.kinoraDetail.released, value: metadata.year.toString()),
        if (!metadata.isShow && !metadata.isSeason && duration != null)
          (label: t.kinoraDetail.runtime, value: formatDurationTextual(duration)),
        if (seasonCount != null && seasonCount > 0) (label: t.kinoraDetail.seasons, value: seasonCount.toString()),
        if (rating != null && rating.isNotEmpty)
          (label: t.kinoraDetail.contentRating, value: formatContentRating(rating)),
        if (countries != null && countries.isNotEmpty)
          (label: t.kinoraDetail.regionOfOrigin, value: countries.join(', ')),
        if (directors != null && directors.isNotEmpty)
          (label: directors.length > 1 ? t.discover.directors : t.discover.director, value: directors.join(', ')),
        if (writers != null && writers.isNotEmpty) (label: t.kinoraDetail.writers, value: writers.join(', ')),
      ],
      footer: withCopyright && studio != null && studio.isNotEmpty && metadata.year != null
          ? '© ${metadata.year} $studio'
          : null,
    );
  }

  KInfoGroup _phoneServerGroup(MediaItem metadata, MediaItem? source, KMediaTraits traits) {
    final watched = metadata.viewedLeafCount;
    final total = metadata.leafCount;
    final serverName = (source ?? metadata).serverName;
    return KInfoGroup(
      title: t.kinoraDetail.onYourServer,
      entries: [
        if ((metadata.isShow || metadata.isSeason) && watched != null && total != null && total > 0)
          (
            label: t.kinoraDetail.progress,
            value: t.kinoraDetail.watchedOf(watched: watched.toString(), total: total.toString()),
          ),
        if (traits.videoLabels.isNotEmpty) (label: t.kinoraDetail.version, value: traits.videoLabels.join(' · ')),
        if (traits.sizeLabel != null) (label: t.kinoraDetail.size, value: traits.sizeLabel!),
        if (serverName != null && serverName.isNotEmpty) (label: t.kinoraDetail.server, value: serverName),
      ],
    );
  }

  KInfoGroup _phoneLanguageGroup(KMediaTraits traits) => KInfoGroup(
    title: t.kinoraDetail.languages,
    entries: [
      if (traits.audioTracks.isNotEmpty) (label: t.kinoraDetail.audio, value: traits.audioTracks.join(', ')),
      if (traits.subtitleTracks.isNotEmpty) (label: t.kinoraDetail.subtitles, value: traits.subtitleTracks.join(', ')),
    ],
  );

  void _openPhoneInfoSheet(BuildContext context, MediaItem metadata) {
    final controller = OverlaySheetController.maybeOf(context);
    if (controller == null) return;
    final source = _phoneMediaSource(context, metadata);
    final traits = KMediaTraits.of(source);
    final synopsis = _phoneSynopsis(metadata);
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    unawaited(
      controller.show<void>(
        backgroundColor: kDetailSheetColor,
        showDragHandle: true,
        // A tablet gets the normal capped sheet width (like every other
        // Kinora sheet), not a sheet as wide as the screen.
        constraints: BoxConstraints(
          maxHeight: size.height - top - 12,
          maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : size.width,
        ),
        builder: (sheetContext) => KDetailInfoSheet(
          title: metadata.displayTitle,
          subtitle: metadata.genres?.isNotEmpty == true ? metadata.genres!.first : null,
          synopsis: synopsis == null ? null : '${synopsis.lead ?? ''}${synopsis.text}',
          metaLine: KMetaLine(text: _phoneMetaText(metadata), badges: _phoneBadges(metadata, traits)),
          groups: [
            _phoneTechGroup(metadata, withCopyright: false),
            _phoneLanguageGroup(traits),
            _phoneServerGroup(metadata, source, traits),
          ],
          closeLabel: t.common.close,
          onClose: () => OverlaySheetController.maybeOf(sheetContext)?.close(),
        ),
      ),
    );
  }

  /// The Technical details and Languages / Accessibility blocks of the
  /// Information section. Phones: one column, as always. Tablets: landscape
  /// puts them side by side, portrait stacks them in the centred content column.
  Widget _infoColumns(BuildContext context, {required List<Widget> firstColumn, required List<Widget> secondColumn}) {
    Widget stack(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    if (!kinoraTablet(context)) return stack([...firstColumn, ...secondColumn]);
    if (kinoraTabletLandscape(context) && firstColumn.isNotEmpty && secondColumn.isNotEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: KTablet.contentMaxWidth * 1.5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: stack(firstColumn)),
              const SizedBox(width: 32),
              Expanded(child: stack(secondColumn)),
            ],
          ),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: KTablet.contentMaxWidth),
        child: stack([...firstColumn, ...secondColumn]),
      ),
    );
  }

  Widget _buildPhoneInfoSection(BuildContext context, MediaItem metadata) {
    final source = _phoneMediaSource(context, metadata);
    final traits = KMediaTraits.of(source);
    final genres = metadata.genres ?? const <String>[];

    final cards = <KInfoCardData>[
      KInfoCardData(
        title: metadata.displayTitle,
        caption: genres.isEmpty ? null : genres.take(3).join(', '),
        body: metadata.tagline ?? metadata.summary,
      ),
    ];
    if (metadata.isShow && _seasons.isNotEmpty) {
      final season = _seasons[_selectedSeasonIndex.clamp(0, _seasons.length - 1)];
      final count = season.leafCount;
      final watched = season.viewedLeafCount;
      cards.add(
        KInfoCardData(
          title: season.title ?? t.common.seasonNumber(number: (season.index ?? 1).toString()),
          caption: [
            if (count != null) t.kinoraDetail.episodeCount(n: count),
            if (season.year != null) season.year.toString(),
          ].join(' · '),
          body: [
            if (season.summary?.isNotEmpty == true) season.summary!,
            if (count != null && watched != null && count > 0)
              t.kinoraDetail.watchedOf(watched: watched.toString(), total: count.toString()),
          ].join(' '),
        ),
      );
    } else if (traits.videoLabels.isNotEmpty) {
      final serverName = (source ?? metadata).serverName;
      cards.add(
        KInfoCardData(
          title: [
            ...traits.videoLabels.where((l) => !l.startsWith('DV')),
            if (traits.dolbyVision) 'Dolby Vision',
          ].join(' · '),
          caption: t.kinoraDetail.onYourServer,
          body: [?traits.sizeLabel, ?serverName].join(' · '),
        ),
      );
    }

    final tech = _phoneTechGroup(metadata, withCopyright: true);
    final languages = _phoneLanguageGroup(traits);
    final subtitles = traits.subtitleTracks.join(', ');
    final techWidgets = <Widget>[if (!tech.isEmpty) KInfoGroupView(tech)];
    final languageWidgets = <Widget>[
      if (!languages.isEmpty) ...[
        KInfoHeading(t.kinoraDetail.languages),
        if (traits.audioTracks.isNotEmpty)
          KDefinition(label: t.kinoraDetail.audio, value: traits.audioTracks.join(', ')),
        if (subtitles.isNotEmpty)
          KDefinition(
            label: t.kinoraDetail.subtitles,
            value: subtitles,
            valueWidget: KClampedValue(
              text: subtitles,
              moreLabel: t.kinoraDetail.more,
              onMore: () => _openPhoneInfoSheet(context, metadata),
            ),
          ),
      ],
      if (traits.hasAccessibility) ...[
        KInfoHeading(t.kinoraDetail.accessibility),
        if (traits.sdh) KAccessibilityNote(badge: 'SDH', description: t.kinoraDetail.sdhDescription, first: true),
        if (traits.cc) KAccessibilityNote(badge: 'CC', description: t.kinoraDetail.ccDescription, first: !traits.sdh),
        if (traits.ad)
          KAccessibilityNote(badge: 'AD', description: t.kinoraDetail.adDescription, first: !traits.sdh && !traits.cc),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 34),
        KeyedSubtree(key: _infoRowsSectionKey, child: KSectionTitle(t.kinoraDetail.information)),
        KInfoCardsRow(cards: cards),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
          child: _infoColumns(context, firstColumn: techWidgets, secondColumn: languageWidgets),
        ),
      ],
    );
  }
}

class _KHeroContentReveal extends StatefulWidget {
  const _KHeroContentReveal({required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<_KHeroContentReveal> createState() => _KHeroContentRevealState();
}

class _KHeroContentRevealState extends State<_KHeroContentReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: widget.animate ? 0.0 : 1.0,
  );
  late final Animation<double> _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  late final Animation<Offset> _slide = Tween<Offset>(begin: const Offset(0, 10), end: Offset.zero).animate(_opacity);

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.animate || KMotion.reduced(context)) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    (_opacity as CurvedAnimation).dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // No opacity around the column: a group opacity is an offscreen
    // (multisampled) target the size of the column, allocated on the frame the
    // page lands and again whenever the slide's fractional offset rounds the
    // target to another pixel size. The leaves fade their own paint instead.
    return AnimatedBuilder(
      animation: _slide,
      builder: (context, child) => Transform.translate(offset: _slide.value, child: child),
      child: KRevealAlpha(opacity: _opacity, child: widget.child),
    );
  }
}
