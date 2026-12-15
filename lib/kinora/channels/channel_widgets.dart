import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_server_client.dart';
import '../../connection/connection_registry.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile_connection_registry.dart';
import '../../providers/catalog_sources_provider.dart' show resolvePlexDiscoverSession;
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/plex_discover_client.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/row_proximity.dart';
import '../data/k_channels_controller.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'channel_availability.dart';
import 'channel_catalog.dart';
import 'channel_logos.dart';
import 'channel_screen.dart';
import 'channel_source.dart';

/// A channel's logo in one colour, fitted inside [maxWidth]×[maxHeight].
///
/// Drawn from [KChannelLogos], where every logo is held decoded: it is on
/// screen in the frame its widget is first painted, whatever the image cache
/// has evicted meanwhile. Only before [KChannelLogos.preload] has finished
/// (or for a logo it could not load) is the asset resolved asynchronously:
/// bitmaps decoded at the size they are drawn at, vectors as tinted paths.
class KChannelLogo extends StatelessWidget {
  const KChannelLogo({super.key, required this.channel, required this.maxWidth, required this.maxHeight, this.color});

  final KChannel channel;
  final double maxWidth;
  final double maxHeight;

  /// Defaults to the brand's own logo colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? Color(channel.foreground);
    final bitmap = KChannelLogos.bitmapOf(channel);
    final vector = bitmap == null ? KChannelLogos.vectorOf(channel) : null;
    final Widget logo;
    if (bitmap != null || vector != null) {
      logo = CustomPaint(
        size: Size(maxWidth, maxHeight),
        painter: KChannelLogoPainter(bitmap: bitmap, vector: vector, color: tint),
      );
    } else if (channel.logoIsBitmap) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      logo = Image.asset(
        channel.logoAsset,
        width: maxWidth,
        height: maxHeight,
        fit: BoxFit.contain,
        cacheWidth: (maxWidth * dpr).ceil(),
        color: tint,
        colorBlendMode: BlendMode.srcIn,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      );
    } else {
      logo = SvgPicture.asset(
        channel.logoAsset,
        width: maxWidth,
        height: maxHeight,
        fit: BoxFit.contain,
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }
    return SizedBox(width: maxWidth, height: maxHeight, child: logo);
  }
}

/// A channel of the Home "Canales" row, like the tiles of Apple TV's "Explore
/// channels and apps": artwork of one of the user's titles over a band in the
/// brand's colour that carries its logo.
class KChannelTile extends StatelessWidget {
  const KChannelTile({super.key, required this.summary, required this.width, this.client, this.onTap});

  final KChannelSummary summary;

  /// The tile is 2:3, as wide as a poster card.
  final double width;

  /// Serves the artwork (null: the band colour fills the tile).
  final MediaServerClient? client;
  final VoidCallback? onTap;

  static const BorderRadius radius = BorderRadius.all(Radius.circular(KRadii.poster));

  static double heightFor(double width) => (width * 1.5).roundToDouble();

  @override
  Widget build(BuildContext context) {
    final channel = summary.channel;
    final brand = Color(channel.background);
    final height = heightFor(width);
    final artHeight = (height * 2 / 3).roundToDouble();
    final bandHeight = height - artHeight;
    final art = summary.art.isEmpty ? null : summary.art.first;
    final backdrop = art?.backdropPath;
    final path = backdrop ?? art?.posterPath;

    return FocusableWrapper(
      semanticLabel: '${channel.name}, ${t.kinoraChannels.titleCount(n: summary.count)}',
      borderRadius: KRadii.poster,
      onSelect: onTap,
      child: Pressable(
        onTap: onTap,
        child: RepaintBoundary(
          child: SizedBox(
            width: width,
            height: height,
            child: ClipRRect(
              borderRadius: radius,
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
                        // A poster keeps its upper part: faces and the title art.
                        alignment: backdrop != null ? Alignment.center : const Alignment(0, -0.6),
                        placeholder: (_, _) => const SizedBox.shrink(),
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  // The artwork melts into the band instead of meeting it at a line.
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
        ),
      ),
    );
  }
}

/// The Home "Canales" row: a title and a lazy horizontal list of channel
/// tiles. Takes no space until [repository] knows of at least one channel.
///
/// It listens to the repository itself, so a channel list that arrives (or
/// changes) rebuilds this row and nothing else on Home. It also waits for
/// the logos to be held ([KChannelLogos]): a tile is never shown without its
/// logo. A list that changes keeps the tiles of the channels that stay.
class KChannelsRow extends StatelessWidget {
  const KChannelsRow({
    super.key,
    required this.repository,
    required this.clientFor,
    this.onOpen,
    this.padding = EdgeInsets.zero,
  });

  final KChannelsRepository repository;
  final KChannelClientFor clientFor;

  /// Defaults to pushing the channel's page.
  final void Function(BuildContext context, KChannelSummary summary)? onOpen;

  /// Around the row when it is shown.
  final EdgeInsets padding;

  /// Width of a poster card in a Kinora phone row (see `HubSection`).
  ///
  /// [tablet] lifts the ceiling by [KTablet.cardScale] so the tile matches the
  /// scaled poster cards of the rows around it.
  static double tileWidthFor(double available, {bool tablet = false}) {
    const visible = 3;
    const peek = 22.0;
    final poster = (available - KSpace.screenH - visible * KSpace.rowGap - peek) / visible;
    return poster.clamp(96.0, tablet ? 150.0 * KTablet.cardScale : 150.0).floorToDouble();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<KChannelSummary>?>(
      valueListenable: repository.channels,
      builder: (context, channels, _) {
        if (channels == null || channels.isEmpty) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: KChannelLogos.ready,
          builder: (context, ready, _) {
            if (!ready) {
              unawaited(KChannelLogos.preload());
              return const SizedBox.shrink();
            }
            return _row(context, channels);
          },
        );
      },
    );
  }

  Widget _row(BuildContext context, List<KChannelSummary> channels) {
    return Padding(
      padding: padding,
      child: RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.screenH, 4, KSpace.screenH, 10),
              child: Semantics(
                header: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.kinoraChannels.title, style: KText.section, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      t.kinoraChannels.subtitle,
                      style: KText.callout.copyWith(color: KColors.textTertiary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final tileWidth = tileWidthFor(constraints.maxWidth, tablet: kinoraTablet(context));
                return SizedBox(
                  height: KChannelTile.heightFor(tileWidth),
                  child: _KWhenNear(
                    builder: (context) => ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      addAutomaticKeepAlives: false,
                      padding: const EdgeInsets.symmetric(horizontal: KSpace.screenH),
                      itemCount: channels.length,
                      // A channel that moves in the list keeps its tile.
                      findItemIndexCallback: (key) {
                        final index = channels.indexWhere((summary) => ValueKey(summary.channel.id) == key);
                        return index < 0 ? null : index;
                      },
                      separatorBuilder: (_, _) => const SizedBox(width: KSpace.rowGap),
                      itemBuilder: (context, index) {
                        final summary = channels[index];
                        final art = summary.art.isEmpty ? null : summary.art.first;
                        return KChannelTile(
                          key: ValueKey(summary.channel.id),
                          summary: summary,
                          width: tileWidth,
                          client: art == null ? null : clientFor(art.serverId),
                          onTap: () => (onOpen ?? _open)(context, summary),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, KChannelSummary summary) {
    unawaited(openChannel(context, summary: summary, repository: repository, clientFor: clientFor));
  }
}

/// The "Canales" row as a sliver of Home: finds the user's libraries and
/// servers, asks the repository for their channels after Home's first frames,
/// and shows [KChannelsRow] when there is something to show.
///
/// Self-contained: it depends only on the set of libraries, so no other Home
/// state rebuilds it, and it rebuilds nothing but itself.
class KChannelsHomeSliver extends StatefulWidget {
  const KChannelsHomeSliver({super.key, this.repository, this.availability});

  /// Defaults to [KChannelsRepository.instance].
  final KChannelsRepository? repository;

  /// Where titles can be watched today. Defaults to Plex Discover with the
  /// active profile's plex.tv session (none: channels are origin-only).
  final KAvailabilitySourceFactory? availability;

  /// Home paints and settles before the first channel request goes out.
  static const Duration startDelay = Duration(milliseconds: 600);

  @override
  State<KChannelsHomeSliver> createState() => _KChannelsHomeSliverState();
}

class _KChannelsHomeSliverState extends State<KChannelsHomeSliver> with KChannelsHomeBinding<KChannelsHomeSliver> {
  @override
  KChannelsRepository get channelsRepository => widget.repository ?? KChannelsRepository.instance;

  @override
  KAvailabilitySourceFactory? get availabilityOverride => widget.availability;

  @override
  void initState() {
    super.initState();
    // Decoded while Home settles, long before the first channel is known.
    unawaited(KChannelLogos.preload());
  }

  @override
  Widget build(BuildContext context) {
    bindChannelsHome(context);
    // Halfway down Home: like the library rows, the tiles (and their
    // artwork requests) wait until the row is near the viewport.
    return SliverProximityRow(
      child: KChannelsRow(
        repository: channelsRepository,
        clientFor: channelClientFor,
        padding: const EdgeInsets.only(top: KSpace.sectionGap - 10),
      ),
    );
  }
}

/// What the phone's and the TV's "Canales" row share on the widget side: it
/// reads the providers (the libraries, the ones the profile hid, the active
/// profile, the servers) and hands them to one [KChannelsHomeController],
/// which decides what to ask. Call [bindChannelsHome] from `build`.
///
/// Rebuilds only when the set of browsable libraries, the hidden keys or the
/// profile change: unrelated notifications of the providers do not reach it.
mixin KChannelsHomeBinding<T extends StatefulWidget> on State<T> {
  /// The repository the row shows; defaults to [KChannelsRepository.instance].
  KChannelsRepository get channelsRepository;

  /// Where titles can be watched today, when the view brings its own. Null:
  /// Plex Discover with the active profile's plex.tv session (none: channels
  /// are origin-only).
  KAvailabilitySourceFactory? get availabilityOverride => null;

  KChannelsHomeController? _channelsHome;
  KChannelsRepository? _channelsHomeRepository;
  MultiServerProvider? _servers;
  ActiveProfileProvider? _activeProfile;
  ConnectionRegistry? _connections;
  ProfileConnectionRegistry? _profileConnections;

  KChannelsHomeController get channelsHome {
    final repository = channelsRepository;
    if (_channelsHome == null || !identical(_channelsHomeRepository, repository)) {
      _channelsHome?.dispose();
      _channelsHomeRepository = repository;
      _channelsHome = KChannelsHomeController(repository: repository, startDelay: KChannelsHomeSliver.startDelay);
    }
    return _channelsHome!;
  }

  MediaServerClient? channelClientFor(String? serverId) =>
      serverId == null ? null : _servers?.getClientForServer(ServerId(serverId));

  /// Resolved when the lookups start, never at build: the session is only
  /// needed if some title's availability is unknown or expired.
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

  void bindChannelsHome(BuildContext context) {
    _servers = Provider.of<MultiServerProvider?>(context, listen: false);
    _activeProfile = Provider.of<ActiveProfileProvider?>(context, listen: false);
    _connections = Provider.of<ConnectionRegistry?>(context, listen: false);
    _profileConnections = Provider.of<ProfileConnectionRegistry?>(context, listen: false);
    // One string per set of browsable libraries: unrelated notifications of
    // either provider do not rebuild this widget.
    final signature = context.select<LibrariesProvider?, String?>((provider) {
      if (provider == null || provider.isLoading) return null;
      return provider.libraries.map((l) => '${l.globalKey}@${l.updatedAt ?? 0}').join('|');
    });
    final hidden = context.select<HiddenLibrariesProvider?, String>(
      (provider) => provider == null ? '' : (provider.hiddenLibraryKeys.toList()..sort()).join('|'),
    );
    // The profile too: a switch that leaves the libraries as they are still
    // empties the row before the next profile's channels are asked.
    final profileId = context.select<ActiveProfileProvider?, String?>((provider) => provider?.activeId);
    if (signature == null) return;
    channelsHome.sync(
      libraries: context.read<LibrariesProvider>().libraries,
      hiddenLibraryKeys: hidden.isEmpty ? const <String>{} : hidden.split('|').toSet(),
      profileId: profileId,
      clientFor: channelClientFor,
      // No profile session to ask with: channels stay origin-only.
      availability: availabilityOverride ?? (_activeProfile == null ? null : _availability),
      fromBuild: true,
    );
  }

  @override
  void dispose() {
    _channelsHome?.dispose();
    super.dispose();
  }
}

/// Builds [builder] once the enclosing [SliverProximityRow] (if any) reports
/// the row near the viewport, and keeps it from then on. Until then the row
/// keeps its height and holds nothing.
class _KWhenNear extends StatefulWidget {
  const _KWhenNear({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_KWhenNear> createState() => _KWhenNearState();
}

class _KWhenNearState extends State<_KWhenNear> {
  bool _built = false;

  @override
  Widget build(BuildContext context) {
    final proximity = RowProximityScope.maybeOf(context);
    if (proximity == null || proximity.near) _built = true;
    return _built ? widget.builder(context) : const SizedBox.shrink();
  }
}
