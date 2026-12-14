import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../connection/connection_registry.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_library.dart';
import '../../../media/media_server_client.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../profiles/profile_connection_registry.dart';
import '../../../providers/catalog_sources_provider.dart' show resolvePlexDiscoverSession;
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../services/plex_discover_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../channels/channel_availability.dart';
import '../../channels/channel_logos.dart';
import '../../channels/channel_screen.dart';
import '../../channels/channel_source.dart';
import '../../channels/channel_widgets.dart';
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

class _KTvChannelsRowState extends State<KTvChannelsRow> {
  KChannelsRepository get _repository => widget.repository ?? KChannelsRepository.instance;
  MultiServerProvider? _servers;
  ActiveProfileProvider? _activeProfile;
  ConnectionRegistry? _connections;
  ProfileConnectionRegistry? _profileConnections;
  String? _signature;
  Timer? _start;

  MediaServerClient? _clientFor(String? serverId) {
    if (widget.clientFor != null) return widget.clientFor!(serverId);
    return serverId == null ? null : _servers?.getClientForServer(ServerId(serverId));
  }

  Future<KAvailabilitySource?> _availability() async {
    final activeProfile = _activeProfile;
    final connections = _connections;
    final profileConnections = _profileConnections;
    if (activeProfile == null || connections == null || profileConnections == null) return null;
    final session = await resolvePlexDiscoverSession(
      activeProfile: activeProfile,
      connections: connections,
      profileConnections: profileConnections,
    );
    return session == null ? null : PlexAvailabilitySource(PlexDiscoverClient(session));
  }

  @override
  void initState() {
    super.initState();
    unawaited(KChannelLogos.preload());
  }

  @override
  void dispose() {
    _start?.cancel();
    super.dispose();
  }

  void _ensure(List<MediaLibrary> libraries, String signature) {
    if (signature == _signature) return;
    final first = _signature == null;
    _signature = signature;
    _start?.cancel();
    void load() {
      if (!mounted) return;
      unawaited(
        _repository.load(
          libraries: libraries,
          clientFor: _clientFor,
          availability: widget.availability ?? (_activeProfile == null ? null : _availability),
        ),
      );
    }

    if (first) {
      _start = Timer(KChannelsHomeSliver.startDelay, load);
    } else {
      scheduleMicrotask(load);
    }
  }

  void _open(BuildContext context, KChannelSummary summary) {
    unawaited(openChannel(context, summary: summary, repository: _repository, clientFor: _clientFor));
  }

  @override
  Widget build(BuildContext context) {
    _servers = Provider.of<MultiServerProvider?>(context, listen: false);
    _activeProfile = Provider.of<ActiveProfileProvider?>(context, listen: false);
    _connections = Provider.of<ConnectionRegistry?>(context, listen: false);
    _profileConnections = Provider.of<ProfileConnectionRegistry?>(context, listen: false);

    final signature = context.select<LibrariesProvider?, String?>((provider) {
      if (provider == null || provider.isLoading) return null;
      return provider.libraries.map((l) => '${l.globalKey}@${l.updatedAt ?? 0}').join('|');
    });
    final hidden = context.select<HiddenLibrariesProvider?, String>(
      (provider) => provider == null ? '' : (provider.hiddenLibraryKeys.toList()..sort()).join('|'),
    );
    if (signature != null) {
      final hiddenKeys = hidden.isEmpty ? const <String>{} : hidden.split('|').toSet();
      final libraries = [
        for (final library in context.read<LibrariesProvider>().libraries)
          if (!hiddenKeys.contains(library.globalKey)) library,
      ];
      // The repository's state is the active profile's alone (kids profiles see other titles and
      // other progress): it is emptied before the new profile's libraries are asked.
      final profileId = _activeProfile?.activeId;
      _repository.adoptProfile(profileId, fromBuild: true);
      _ensure(libraries, '${profileId ?? ''}#$signature#$hidden');
    }

    final scope = KTvRowScope.maybeOf(context);
    return ValueListenableBuilder<List<KChannelSummary>?>(
      valueListenable: _repository.channels,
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
                            client: art == null ? null : _clientFor(art.serverId),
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
    required this.summary,
    required this.repository,
    required this.clientFor,
    required this.onOpen,
    required this.onBack,
    this.onOpenMore,
  });

  final KChannelSummary summary;
  final KChannelsRepository repository;
  final KChannelClientFor clientFor;
  final void Function(MediaItem item) onOpen;
  final VoidCallback onBack;
  final void Function(KChannelShelfKind kind, MediaHub hub)? onOpenMore;

  @override
  State<KTvChannelPage> createState() => _KTvChannelPageState();
}

class _KTvChannelPageState extends State<KTvChannelPage> {
  static const List<KChannelShelfKind> _order = [
    KChannelShelfKind.recentlyAdded,
    KChannelShelfKind.continueWatching,
    KChannelShelfKind.movies,
    KChannelShelfKind.shows,
  ];
  static const double _bannerHeight = 360;

  final ScrollController _scroll = ScrollController();
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  final Map<KChannelShelfKind, KChannelShelf> _shelves = {};
  final Set<KChannelShelfKind> _loadedKinds = {};
  bool _initialFocused = false;

  KTvRowFocus _row(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'channel-$id'));

  @override
  void initState() {
    super.initState();
    _nav.nudge = _nudge;
    _nav.onTopBoundary = () => _row('back').focusAt(0);
    unawaited(_loadAll());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_initialFocused) _row('back').focusAt(0);
    });
  }

  @override
  void dispose() {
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
    unawaited(
      _scroll.animateTo(0, duration: KMotion.d(context, const Duration(milliseconds: 250)), curve: Curves.easeOutCubic),
    );
  }

  Future<void> _loadAll() async {
    await Future.wait([for (final kind in _order) _loadKind(kind)]);
  }

  Future<void> _loadKind(KChannelShelfKind kind) async {
    var shelf = KChannelShelf.empty;
    try {
      shelf = await widget.repository.shelf(widget.summary, kind, widget.clientFor);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _loadedKinds.add(kind);
      if (shelf.items.isNotEmpty) _shelves[kind] = shelf;
    });
    if (shelf.items.isNotEmpty && !_initialFocused) {
      _initialFocused = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final k in _order) {
          if (_shelves[k] != null && _row(k.name).requestFocus()) return;
        }
      });
    }
  }

  String _titleFor(KChannelShelfKind kind) => switch (kind) {
    KChannelShelfKind.recentlyAdded => t.kinoraChannels.recentlyAdded,
    KChannelShelfKind.continueWatching => t.kinoraChannels.continueWatching,
    KChannelShelfKind.movies => t.kinoraChannels.movies,
    KChannelShelfKind.shows => t.kinoraChannels.shows,
  };

  MediaHub _hubFor(KChannelShelfKind kind, KChannelShelf shelf) => MediaHub(
    id: 'kinora.channel.${widget.summary.channel.id}.${kind.name}',
    title: _titleFor(kind),
    type: switch (kind) {
      KChannelShelfKind.movies => 'movie',
      KChannelShelfKind.shows => 'show',
      _ => 'mixed',
    },
    items: shelf.items,
    size: shelf.items.length,
    more: shelf.more,
  );

  @override
  Widget build(BuildContext context) {
    final backRow = _row('back')..count = 1;
    final shownKinds = [
      for (final kind in _order)
        if (_shelves.containsKey(kind)) kind,
    ];
    _nav.targets = [backRow, for (final kind in shownKinds) _row(kind.name)];
    final allLoaded = _loadedKinds.length == _order.length;
    final channel = widget.summary.channel;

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
                        art: widget.summary.art,
                        clientFor: widget.clientFor,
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
                            t.kinoraChannels.titleCount(n: widget.summary.count),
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
                final shelf = _shelves[kind]!;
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
                  title: _titleFor(kind),
                  itemCount: count,
                  cardHeight: cardH,
                  itemExtent: cardW,
                  captionHeight: wide ? 0 : KTv.captionHeight,
                  itemBuilder: (context, i) {
                    if (hasMore && i == shelf.items.length) {
                      return _TvMoreTile(
                        index: i,
                        width: cardW,
                        height: cardH,
                        wide: wide,
                        onSelect: () => widget.onOpenMore!(kind, _hubFor(kind, shelf)),
                      );
                    }
                    final item = shelf.items[i];
                    return KTvMediaCard(
                      item: item,
                      client: widget.clientFor(item.serverId),
                      index: i,
                      width: cardW,
                      height: cardH,
                      wide: wide,
                      label: !wide,
                      continueOverlay: wide,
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
                  style: KText.callout.copyWith(fontSize: 22, fontWeight: FontWeight.w600, color: KColors.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
