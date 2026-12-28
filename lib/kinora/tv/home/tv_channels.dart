import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../channels/channel_availability.dart';
import '../../channels/channel_logos.dart';
import '../../channels/channel_screen.dart';
import '../../channels/channel_source.dart';
import '../../channels/channel_widgets.dart';
import '../../data/k_channels_controller.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart';
import '../tv_focus.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_rows.dart';

/// A channel card in the Kinora TV Home "Canales" row: 240 x 360 poster tile
/// with flat brand colour, top 2/3 artwork fading cleanly into the brand band,
/// bottom 1/3 logo, and TV D-pad focus ring + scale.
class KTvChannelTile extends StatelessWidget {
  const KTvChannelTile({super.key, required this.summary, required this.index, required this.onSelect, this.client});

  final KChannelSummary summary;
  final int index;
  final MediaServerClient? client;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final channel = summary.channel;
    final brand = Color(channel.background);
    const width = KTv.rowPosterW;
    const height = KTv.rowPosterH;
    final artHeight = (height * 2 / 3).roundToDouble();
    final bandHeight = height - artHeight;
    final art = summary.art.isEmpty ? null : summary.art.first;
    final backdrop = art?.backdropPath;
    final path = backdrop ?? art?.posterPath;
    const radius = BorderRadius.all(Radius.circular(KTv.posterRadius));

    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: '${channel.name}, ${t.kinoraChannels.titleCount(n: summary.count)}',
      onSelect: onSelect,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: brand),
              if (path != null && client != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: artHeight,
                  child: OptimizedMediaImage(
                    client: client,
                    imagePath: path,
                    width: width,
                    height: artHeight,
                    imageType: backdrop != null ? ImageType.art : ImageType.poster,
                    alignment: backdrop != null ? Alignment.center : const Alignment(0, -0.6),
                    placeholder: (_, _) => const SizedBox.shrink(),
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              Positioned(
                top: artHeight * 0.55,
                left: 0,
                right: 0,
                height: artHeight * 0.45 + 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [brand.withValues(alpha: 0), brand],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: bandHeight,
                child: Center(
                  child: KChannelLogo(channel: channel, maxWidth: width * 0.66, maxHeight: bandHeight * 0.46),
                ),
              ),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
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

/// The "Canales" row for [KinoraTvHome]. Must sit inside a [KTvRowHost] so it
/// can register its item count and scroll controller for D-pad navigation. Takes
/// no vertical space until at least one channel is available and logos are
/// decoded.
class KTvChannelsRow extends StatefulWidget {
  const KTvChannelsRow({super.key, this.repository, this.availability, this.clientFor, this.onOpen});

  final KChannelsRepository? repository;
  final KAvailabilitySourceFactory? availability;
  final KChannelClientFor? clientFor;
  final void Function(BuildContext context, KChannelSummary summary)? onOpen;

  @override
  State<KTvChannelsRow> createState() => _KTvChannelsRowState();
}

class _KTvChannelsRowState extends State<KTvChannelsRow> with KChannelsHomeBinding<KTvChannelsRow> {
  @override
  KChannelsRepository get channelsRepository => widget.repository ?? KChannelsRepository.instance;

  @override
  KAvailabilitySourceFactory? get availabilityOverride => widget.availability;

  @override
  MediaServerClient? channelClientFor(String? serverId) =>
      widget.clientFor != null ? widget.clientFor!(serverId) : super.channelClientFor(serverId);

  @override
  void initState() {
    super.initState();
    unawaited(KChannelLogos.preload());
  }

  void _open(BuildContext context, KChannelSummary summary) {
    unawaited(openChannel(context, summary: summary, repository: channelsRepository, clientFor: channelClientFor));
  }

  @override
  Widget build(BuildContext context) {
    bindChannelsHome(context);

    final scope = KTvRowScope.maybeOf(context);
    return ValueListenableBuilder<List<KChannelSummary>?>(
      valueListenable: channelsHome.channels,
      builder: (context, channels, _) {
        if (channels == null || channels.isEmpty) {
          if (scope != null) {
            scope.focus
              ..count = 0
              ..slot = KTv.rowPosterW + KTv.cardGap;
          }
          return const SizedBox.shrink();
        }
        return ValueListenableBuilder<bool>(
          valueListenable: KChannelLogos.ready,
          builder: (context, ready, _) {
            if (!ready) {
              unawaited(KChannelLogos.preload());
              if (scope != null) scope.focus.count = 0;
              return const SizedBox.shrink();
            }
            if (scope != null) {
              scope.focus
                ..count = channels.length
                ..slot = KTv.rowPosterW + KTv.cardGap;
            }
            return Padding(
              padding: EdgeInsets.only(top: (KTv.sectionGap - KTv.focusBleed).clamp(0, double.infinity)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: KTv.focusBleed),
                    child: KTvSectionTitle(title: t.kinoraChannels.title, subtitle: t.kinoraChannels.subtitle),
                  ),
                  SizedBox(
                    height: KTv.rowPosterH + 2 * KTv.focusBleed,
                    child: ListView.builder(
                      controller: scope?.focus.scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      addAutomaticKeepAlives: false,
                      addSemanticIndexes: false,
                      itemExtent: KTv.rowPosterW + KTv.cardGap,
                      padding: const EdgeInsets.fromLTRB(
                        KTv.padH,
                        KTv.focusBleed,
                        KTv.padH - KTv.cardGap,
                        KTv.focusBleed,
                      ),
                      itemCount: channels.length,
                      itemBuilder: (context, index) {
                        final summary = channels[index];
                        final art = summary.art.isEmpty ? null : summary.art.first;
                        return Padding(
                          padding: const EdgeInsets.only(right: KTv.cardGap),
                          child: KTvChannelTile(
                            key: ValueKey(summary.channel.id),
                            summary: summary,
                            index: index,
                            client: art == null ? null : channelClientFor(art.serverId),
                            onSelect: () => (widget.onOpen ?? _open)(context, summary),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// The Kinora TV page of a streaming channel (Apple TV+, Netflix, etc.): flat
/// tilted poster banner under its logo and a vertical stack of horizontal
/// D-pad card rows (Recientes, Continuar viendo, Películas, Series).
class KTvChannelPage extends StatefulWidget {
  const KTvChannelPage({
    super.key,
    required this.controller,
    required this.onOpen,
    required this.onBack,
    this.onOpenMore,
  });

  /// What the page shows: the channel, its shelves and their "see all".
  final KChannelPageController controller;
  final void Function(MediaItem item) onOpen;
  final VoidCallback onBack;
  final void Function(KChannelShelfKind kind, MediaHub hub)? onOpenMore;

  @override
  State<KTvChannelPage> createState() => _KTvChannelPageState();
}

class _KTvChannelPageState extends State<KTvChannelPage> {
  static const double _bannerHeight = 360;

  final ScrollController _scroll = ScrollController();
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  bool _initialFocused = false;

  KChannelPageController get _controller => widget.controller;
  KChannelSummary get _summary => _controller.summary;

  KTvRowFocus _row(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'channel-$id'));

  @override
  void initState() {
    super.initState();
    _nav.nudge = _nudge;
    _nav.onTopBoundary = () => _row('back').focusAt(0);
    _controller.addListener(_onShelves);
    _controller.ensureAllLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_initialFocused) _row('back').focusAt(0);
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onShelves);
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

  void _onBackFocus(bool focused) {
    if (!focused || !_scroll.hasClients || _scroll.offset <= 0) return;
    unawaited(KMotion.scrollTo(_scroll, 0, duration: KMotion.d(context, KTv.scrollDuration), curve: KTv.settle));
  }

  void _onShelves() {
    if (!mounted) return;
    setState(() {});
    if (_controller.shown.isNotEmpty && !_initialFocused) {
      _initialFocused = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final k in _controller.shown) {
          if (_row(k.name).requestFocus()) return;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final backRow = _row('back')..count = 1;
    final shownKinds = _controller.shown;
    _nav.targets = [backRow, for (final kind in shownKinds) _row(kind.name)];
    final allLoaded = _controller.allLoaded;
    final channel = _summary.channel;

    return ColoredBox(
      color: KColors.bg,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: _bannerHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: Color(channel.background)),
                  RepaintBoundary(
                    child: ClipRect(
                      child: KChannelPosterWall(
                        art: _summary.art,
                        clientFor: _controller.clientFor,
                        minColumnWidth: 168,
                        emptyFill: null,
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xB8000000), Color(0x73000000), Color(0xB3000000), KColors.bg],
                        stops: [0, 0.35, 0.62, 0.96],
                      ),
                    ),
                  ),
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
                          onFocusChange: _onBackFocus,
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KChannelLogo(channel: channel, maxWidth: 280, maxHeight: 96),
                          const SizedBox(height: 16),
                          Text(
                            t.kinoraChannels.titleCount(n: _summary.count),
                            style: KText.callout.copyWith(
                              fontSize: 24,
                              color: KColors.textSecondary,
                              shadows: const [Shadow(color: Color(0x99000000), blurRadius: 12)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (shownKinds.isEmpty && !allLoaded)
            const SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [KTvRowSkeleton(hasCaption: true, topGap: 24)],
              ),
            )
          else if (shownKinds.isEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 360,
                child: Center(
                  child: Text(
                    t.discover.noContentAvailable,
                    style: KText.title.copyWith(fontSize: 28, color: KColors.textSecondary),
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((context, idx) {
                final kind = shownKinds[idx];
                final shelf = _controller.shelfOf(kind)!;
                final wide = kind == KChannelShelfKind.continueWatching;
                final hasMore = shelf.more && widget.onOpenMore != null;
                final cardW = wide ? KTv.rowWideW : KTv.rowPosterW;
                final cardH = wide ? KTv.rowWideH : KTv.rowPosterH;
                final count = shelf.items.length + (hasMore ? 1 : 0);
                return KTvCardRow(
                  key: ValueKey(kind),
                  focus: _row(kind.name),
                  nav: _nav,
                  topGap: idx == 0 ? 12 : KTv.sectionGap,
                  title: KChannelPageController.titleOf(kind),
                  itemCount: count,
                  cardHeight: cardH,
                  itemExtent: cardW,
                  captionHeight: KTv.captionHeight,
                  itemBuilder: (context, i) {
                    if (hasMore && i == shelf.items.length) {
                      return _TvMoreTile(
                        index: i,
                        width: cardW,
                        height: cardH,
                        wide: wide,
                        onSelect: () => widget.onOpenMore!(kind, _controller.hubOf(kind)!),
                      );
                    }
                    final item = shelf.items[i];
                    return KTvMediaCard(
                      item: item,
                      client: _controller.clientFor(item.serverId),
                      index: i,
                      width: cardW,
                      height: cardH,
                      wide: wide,
                      label: !wide,
                      titled: wide,
                      continueCaption: wide,
                      newLabel: wide,
                      onSelect: () => widget.onOpen(item),
                    );
                  },
                );
              }, childCount: shownKinds.length),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

class _TvMoreTile extends StatelessWidget {
  const _TvMoreTile({
    required this.index,
    required this.width,
    required this.height,
    required this.wide,
    required this.onSelect,
  });

  final int index;
  final double width;
  final double height;
  final bool wide;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(wide ? KTv.wideRadius : KTv.posterRadius);
    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: t.kinoraHome.exploreAll,
      onSelect: onSelect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x1CFFFFFF),
          borderRadius: radius,
          border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const AppIcon(Symbols.arrow_forward_rounded, size: 40, weight: 600, color: KColors.text),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  t.kinoraHome.exploreAll,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KText.callout.copyWith(
                    fontSize: KTv.textSmall,
                    fontWeight: FontWeight.w600,
                    color: KColors.text,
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
