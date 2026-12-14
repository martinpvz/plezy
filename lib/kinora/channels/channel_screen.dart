import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/locked_hub_controller.dart';
import '../../i18n/strings.g.dart';
import '../../media/library_query.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../screens/hub_detail_screen.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../widgets/hub_section.dart';
import '../../widgets/optimized_media_image.dart';
import '../kinora.dart';
import '../phone_layout.dart';
import '../staged.dart';
import '../tv/home/tv_channels.dart';
import '../tv/tv_layout.dart';
import '../tv/tv_tokens.dart';
import 'channel_source.dart';
import 'channel_widgets.dart';

/// Opens a channel's page with the app's page transition.
Future<void> openChannel(
  BuildContext context, {
  required KChannelSummary summary,
  required KChannelsRepository repository,
  required KChannelClientFor clientFor,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => KChannelScreen(summary: summary, repository: repository, clientFor: clientFor),
    ),
  );
}

/// A channel's page: a tilted wall of its posters fading into black under
/// its logo, then its titles in shelves (recently added, in progress, movies,
/// shows). Each shelf loads when it scrolls into reach.
class KChannelScreen extends StatefulWidget {
  const KChannelScreen({super.key, required this.summary, required this.repository, required this.clientFor});

  final KChannelSummary summary;
  final KChannelsRepository repository;
  final KChannelClientFor clientFor;

  @override
  State<KChannelScreen> createState() => _KChannelScreenState();
}

class _KChannelScreenState extends State<KChannelScreen> {
  static const List<KChannelShelfKind> _order = [
    KChannelShelfKind.recentlyAdded,
    KChannelShelfKind.continueWatching,
    KChannelShelfKind.movies,
    KChannelShelfKind.shows,
  ];

  final HubFocusMemory _focusMemory = HubFocusMemory();
  final Map<KChannelShelfKind, GlobalKey<HubSectionState>> _hubKeys = {
    for (final kind in _order) kind: GlobalKey<HubSectionState>(debugLabel: 'channel_${kind.name}'),
  };

  /// D-pad up/down between the shelves that are on the page.
  bool _moveFocus(KChannelShelfKind from, bool isUp) {
    final step = isUp ? -1 : 1;
    for (var i = _order.indexOf(from) + step; i >= 0 && i < _order.length; i += step) {
      final state = _hubKeys[_order[i]]!.currentState;
      if (state != null) {
        state.requestFocusFromMemory();
        return true;
      }
    }
    return false;
  }

  Widget _buildTv(BuildContext context) {
    return Scaffold(
      backgroundColor: KColors.bg,
      body: FlatGlassScope(
        child: KTvCanvas(
          child: KTvChannelPage(
            summary: widget.summary,
            repository: widget.repository,
            clientFor: widget.clientFor,
            onOpen: (item) => unawaited(navigateToMediaItem(context, item)),
            onOpenMore: (kind, hub) => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => HubDetailScreen(
                    hub: hub,
                    loadPage: widget.repository.pager(widget.summary, kind, widget.clientFor).page,
                  ),
                ),
              ),
            ),
            onBack: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildTv(context);
    final padding = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final headerHeight = (size.height * 0.42).clamp(280.0, 440.0).roundToDouble();
    final summary = widget.summary;
    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        children: [
          FlatGlassScope(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: KChannelHeader(
                    summary: summary,
                    clientFor: widget.clientFor,
                    height: headerHeight,
                    topInset: padding.top,
                  ),
                ),
                SliverList.list(
                  children: [
                    for (final kind in _order)
                      _ChannelShelf(
                        key: ValueKey(kind),
                        hubKey: _hubKeys[kind]!,
                        summary: summary,
                        kind: kind,
                        repository: widget.repository,
                        clientFor: widget.clientFor,
                        focusMemory: _focusMemory,
                        onVerticalNavigation: (isUp) => _moveFocus(kind, isUp),
                      ),
                  ],
                ),
                SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 32)),
              ],
            ),
          ),
          Positioned(
            top: padding.top + 6,
            left: 16,
            child: Semantics(
              button: true,
              label: MaterialLocalizations.of(context).backButtonTooltip,
              child: Pressable(
                onTap: () => Navigator.of(context).maybePop(),
                child: const GlassCircle(child: Icon(Symbols.chevron_left_rounded, size: 28, color: KColors.text)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Header of a channel's page: the poster wall, its fade into the page and
/// the channel's logo. One layer, painted once.
class KChannelHeader extends StatelessWidget {
  const KChannelHeader({
    super.key,
    required this.summary,
    required this.clientFor,
    required this.height,
    required this.topInset,
  });

  final KChannelSummary summary;
  final KChannelClientFor clientFor;
  final double height;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final channel = summary.channel;
    final k = kinoraTablet(context) ? KTablet.cardScale : 1.0;
    return Semantics(
      header: true,
      label: '${channel.name}, ${t.kinoraChannels.titleCount(n: summary.count)}',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: KChannelPosterWall(art: summary.art, clientFor: clientFor),
              ),
              // Dimmed at the top for the logo, gone into the page at the bottom.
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
                top: topInset + 64,
                left: KSpace.screenH,
                right: KSpace.screenH,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KChannelLogo(channel: channel, maxWidth: 160 * k, maxHeight: 60 * k),
                    const SizedBox(height: 12),
                    Text(
                      t.kinoraChannels.titleCount(n: summary.count),
                      style: KText.callout.copyWith(shadows: const [Shadow(color: Color(0x99000000), blurRadius: 12)]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A still, tilted grid of the channel's posters (the Welcome wall's look,
/// from the user's own server). With fewer posters than cells they repeat.
class KChannelPosterWall extends StatelessWidget {
  const KChannelPosterWall({
    super.key,
    required this.art,
    required this.clientFor,
    this.minColumnWidth = 112,
    this.emptyFill = KColors.surface,
  });

  final List<KChannelArt> art;
  final KChannelClientFor clientFor;
  final double minColumnWidth;
  final Color? emptyFill;

  static const double _gap = 8;
  static const double _tilt = -0.19;

  @override
  Widget build(BuildContext context) {
    final posters = [
      for (final entry in art)
        if (entry.posterPath != null) entry,
    ];
    if (posters.isEmpty) return emptyFill == null ? const SizedBox.shrink() : ColoredBox(color: emptyFill!);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // The rotated grid has to cover the header's corners.
        final wallWidth = size.width * 1.5;
        final wallHeight = size.height * 1.5 + size.width * 0.3;
        final columns = math.max(4, (wallWidth / minColumnWidth).round());
        final tileWidth = ((wallWidth - _gap * (columns - 1)) / columns).floorToDouble();
        final tileHeight = (tileWidth * 1.5).floorToDouble();
        final rows = (wallHeight / (tileHeight + _gap)).ceil() + 1;
        return OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Transform.rotate(
            angle: _tilt,
            child: SizedBox(
              width: wallWidth,
              height: wallHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++)
                    SizedBox(
                      width: tileWidth,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        maxHeight: double.infinity,
                        child: Transform.translate(
                          // Neighbouring columns sit half a poster apart.
                          offset: Offset(0, column.isOdd ? -(tileHeight + _gap) / 2 : 0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: _gap,
                            children: [
                              for (var row = 0; row < rows; row++)
                                _wallPoster(
                                  posters[(row * columns + column * 3) % posters.length],
                                  tileWidth,
                                  tileHeight,
                                  // A column a frame, left to right (a wide
                                  // wall, a sixth of it).
                                  stage: 1 + column * math.min(columns, 6) ~/ columns,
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
        );
      },
    );
  }

  /// One poster of the wall. It shows its placeholder for [stage] frames
  /// before it asks for its image: the wall is some 25 posters, and building
  /// them all in the page's first frame (an image widget, a provider and a
  /// cache lookup each) was most of a 13 ms frame on a phone. An image that
  /// has to load shows that same placeholder first anyway.
  Widget _wallPoster(KChannelArt entry, double width, double height, {required int stage}) {
    const placeholder = ColoredBox(color: KColors.surface);
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(KRadii.poster)),
      child: SizedBox(
        width: width,
        height: height,
        child: KStaged(
          stage: stage,
          placeholder: placeholder,
          builder: (context) => OptimizedMediaImage(
            client: clientFor(entry.serverId),
            imagePath: entry.posterPath,
            width: width,
            height: height,
            imageType: ImageType.poster,
            placeholder: (_, _) => placeholder,
            errorWidget: (_, _, _) => placeholder,
          ),
        ),
      ),
    );
  }
}

/// One shelf of the channel's page. Asks for its titles when it is first
/// built (the list builds it when it comes into reach), holds a row-sized
/// placeholder meanwhile, and takes no space when it has no titles.
class _ChannelShelf extends StatefulWidget {
  const _ChannelShelf({
    super.key,
    required this.hubKey,
    required this.summary,
    required this.kind,
    required this.repository,
    required this.clientFor,
    required this.focusMemory,
    required this.onVerticalNavigation,
  });

  final GlobalKey<HubSectionState> hubKey;
  final KChannelSummary summary;
  final KChannelShelfKind kind;
  final KChannelsRepository repository;
  final KChannelClientFor clientFor;
  final HubFocusMemory focusMemory;
  final bool Function(bool isUp) onVerticalNavigation;

  @override
  State<_ChannelShelf> createState() => _ChannelShelfState();
}

class _ChannelShelfState extends State<_ChannelShelf> with AutomaticKeepAliveClientMixin {
  MediaHub? _hub;
  bool _loaded = false;
  KChannelPager? _pager;

  /// "See all" reads the row a page at a time as the grid is scrolled.
  Future<LibraryPage<MediaItem>> _page(int start, int size) =>
      (_pager ??= widget.repository.pager(widget.summary, widget.kind, widget.clientFor)).page(start, size);

  @override
  bool get wantKeepAlive => _loaded;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _title => switch (widget.kind) {
    KChannelShelfKind.recentlyAdded => t.kinoraChannels.recentlyAdded,
    KChannelShelfKind.continueWatching => t.kinoraChannels.continueWatching,
    KChannelShelfKind.movies => t.kinoraChannels.movies,
    KChannelShelfKind.shows => t.kinoraChannels.shows,
  };

  Future<void> _load() async {
    var shelf = KChannelShelf.empty;
    try {
      shelf = await widget.repository.shelf(widget.summary, widget.kind, widget.clientFor);
    } catch (_) {
      // A shelf that cannot load is left out; the others still show.
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _hub = shelf.items.isEmpty
          ? null
          : MediaHub(
              id: 'kinora.channel.${widget.summary.channel.id}.${widget.kind.name}',
              title: _title,
              type: switch (widget.kind) {
                KChannelShelfKind.movies => 'movie',
                KChannelShelfKind.shows => 'show',
                _ => 'mixed',
              },
              items: shelf.items,
              size: shelf.items.length,
              more: shelf.more,
            );
    });
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_loaded) {
      // Nothing is reserved for the row that only shows when it has titles.
      if (widget.kind == KChannelShelfKind.continueWatching) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.only(top: KSpace.sectionGap - 10),
        child: _ShelfPlaceholder(),
      );
    }
    final hub = _hub;
    if (hub == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.sectionGap - 10),
      child: RepaintBoundary(
        child: HubSection(
          key: widget.hubKey,
          hub: hub,
          focusMemory: widget.focusMemory,
          icon: Symbols.movie_rounded,
          loadMorePage: hub.more ? _page : null,
          onVerticalNavigation: widget.onVerticalNavigation,
        ),
      ),
    );
  }
}

class _ShelfPlaceholder extends StatelessWidget {
  const _ShelfPlaceholder();

  static const Color _fill = Color(0x14FFFFFF);
  static const Widget _poster = DecoratedBox(
    decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.all(Radius.circular(KRadii.poster))),
    child: SizedBox(width: 104, height: 156),
  );

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.only(left: KSpace.screenH),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.all(Radius.circular(6))),
              child: SizedBox(width: 168, height: 20),
            ),
            SizedBox(height: 12),
            SizedBox(
              height: 156,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  maxWidth: double.infinity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: KSpace.rowGap,
                    children: [_poster, _poster, _poster, _poster],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
