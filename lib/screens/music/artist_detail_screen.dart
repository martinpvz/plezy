import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_action_bar.dart';
import '../../kinora/detail/list_header.dart';
import '../../kinora/glass.dart' show FlatGlassScope;
import '../../kinora/phone_layout.dart';
import '../../kinora/tokens.dart' show KColors;
import '../../kinora/tv/music/tv_artist_page.dart';
import '../../kinora/tv/tv_layout.dart';
import '../../kinora/tv/tv_tokens.dart' show KTvCanvas;
import '../../media/artist_discography.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../mixins/grid_focus_node_mixin.dart';
import '../../services/music/music_playback_service.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/error_message_utils.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/music_navigation.dart';
import '../../utils/platform_detector.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/collapsible_text.dart';
import '../../widgets/desktop_app_bar.dart';
import '../../widgets/music/mini_player.dart';
import '../../widgets/music/music_detail_header.dart';
import '../../widgets/music/music_actions.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/scroll_reveal_title.dart';
import '../base_media_list_detail_screen.dart';
import '../focusable_detail_screen_mixin.dart';

/// Detail screen for a music artist: circular artist image, genres and
/// collapsible bio, Play/Shuffle/Instant Mix action row, and the artist's
/// albums as a square-card grid (album tap → album detail).
class ArtistDetailScreen extends StatefulWidget {
  final MediaItem artist;

  const ArtistDetailScreen({super.key, required this.artist});

  @override
  State<ArtistDetailScreen> createState() => _ArtistDetailScreenState();
}

class _ArtistDetailScreenState extends BaseMediaListDetailScreen<ArtistDetailScreen>
    with
        GridFocusNodeMixin<ArtistDetailScreen>,
        FocusableDetailScreenMixin<ArtistDetailScreen>,
        StandardItemLoader<ArtistDetailScreen> {
  final FocusNode _bioFocusNode = FocusNode(debugLabel: 'artist_bio');

  /// The header's title, which the top bar takes over from once it scrolls away.
  final GlobalKey _titleKey = GlobalKey(debugLabel: 'artist_title');

  /// Discography sections in display order. A single flat `albums` group
  /// (Plex with no singles/live/compilations, or any Jellyfin/Emby artist)
  /// renders the flat grid. The sections mirror the concatenation order of
  /// [items], so [updateItem]'s in-place swap stays visible.
  List<ArtistDiscographyGroup> _discographyGroups = const [];

  @override
  Object get mediaItem => widget.artist;

  @override
  String get title => widget.artist.displayTitle;

  @override
  String get emptyMessage => t.messages.noItemsAvailable;

  @override
  bool get hasItems => items.isNotEmpty;

  @override
  Future<List<MediaItem>> fetchItems() async {
    final groups = await mediaClient.fetchArtistDiscography(widget.artist);
    _discographyGroups = groups;
    // Flat concatenation keeps BaseMediaListDetailScreen/StandardItemLoader/
    // updateItem working against one list; the grouped slivers slice it.
    return [for (final group in groups) ...group.items];
  }

  @override
  Future<void> loadItems() async {
    await super.loadItems();
    // The TV page owns its focus (Reproducir first).
    if (mounted && !kinoraTvLayout(context)) autoFocusFirstItemAfterLoad();
  }

  @override
  void dispose() {
    _bioFocusNode.dispose();
    disposeFocusResources();
    super.dispose();
  }

  /// Plays the artist's full track list. The tracks aren't part of the album
  /// listing this screen loads, so this costs one extra server round-trip.
  Future<void> _playAll({bool shuffle = false}) async {
    await playFetchedTracks(
      context,
      fetch: () => mediaClient.fetchPlayableDescendants(widget.artist.id),
      playContext: MusicPlayContext(title: widget.artist.displayTitle, kind: MusicPlayContextKind.artist),
      onError: (e, stackTrace) =>
          showErrorSnackBar(context, localizedLoadErrorMessage(e, stackTrace, context: widget.artist.displayTitle)),
      onEmpty: () => showAppSnackBar(context, emptyMessage),
      shuffle: shuffle,
    );
  }

  @override
  List<FocusableAction> getAppBarActions() {
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(widget.artist.serverId));
    return buildMusicActions(
      onPlay: () => unawaited(_playAll()),
      onShuffle: () => unawaited(_playAll(shuffle: true)),
      onInstantMix: (client?.capabilities.instantMix ?? false)
          ? () => unawaited(playInstantMix(context, widget.artist))
          : null,
    );
  }

  Widget _buildHeader() {
    final tk = tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(widget.artist.serverId));
    final genres = widget.artist.genres ?? const [];
    final summary = widget.artist.summary;

    Widget portrait(double size) => ClipOval(
      child: OptimizedMediaImage(
        client: client,
        imagePath: widget.artist.thumbPath,
        imageType: ImageType.square,
        width: size,
        height: size,
        fallbackIcon: Symbols.artist_rounded,
      ),
    );

    Widget info({required bool centered}) => Column(
      mainAxisSize: .min,
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          widget.artist.displayTitle,
          style: textTheme.titleLarge,
          textAlign: centered ? TextAlign.center : TextAlign.start,
        ),
        if (genres.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            toBulletedString(genres),
            style: textTheme.bodyMedium?.copyWith(color: tk.textMuted),
            textAlign: centered ? TextAlign.center : TextAlign.start,
          ),
        ],
        if (summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: CollapsibleText(
              text: summary,
              maxLines: 3,
              style: textTheme.bodyMedium?.copyWith(color: tk.textMuted),
              focusNode: _bioFocusNode,
              skipTraversal: false,
            ),
          ),
        ],
      ],
    );

    final actionRow = FocusableActionBar(
      key: actionBarKey,
      spacing: 4,
      actions: getAppBarActions(),
      onNavigateDown: navigateToGrid,
      onBack: () => Navigator.pop(context),
    );

    return MusicDetailHeader(
      artworkBuilder: portrait,
      infoBuilder: info,
      actionBar: actionRow,
      compactArtworkSize: 140,
      compactArtworkSpacing: 12,
      compactBottomSpacing: 8,
    );
  }

  /// Header of the Kinora phone, tablet and desktop pages: round portrait, name,
  /// genres and the Play capsule with shuffle; Instant Mix is behind "…".
  Widget _buildKinoraHeader() {
    final artist = widget.artist;
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(artist.serverId));
    final instantMix = client?.capabilities.instantMix ?? false;
    return KListHeader(
      key: listHeaderKey,
      title: artist.displayTitle,
      titleKey: _titleKey,
      subtitle: klistMeta(artist.genres ?? const []),
      summary: artist.summary,
      summaryFocusNode: _bioFocusNode,
      artworkAspect: 1,
      artwork: (size) => ClipOval(
        child: OptimizedMediaImage(
          client: client,
          imagePath: artist.thumbPath,
          imageType: ImageType.square,
          width: size.width,
          height: size.height,
          fallbackIcon: Symbols.artist_rounded,
        ),
      ),
      onPlay: hasItems ? () => unawaited(_playAll()) : null,
      onShuffle: hasItems ? () => unawaited(_playAll(shuffle: true)) : null,
      menuEntries: [
        if (instantMix)
          KListMenuEntry(
            icon: Symbols.wand_stars_rounded,
            label: t.music.instantMix,
            onTap: () => unawaited(playInstantMix(context, artist)),
          ),
      ],
      onNavigateDown: navigateToGrid,
    );
  }

  /// Discography slivers. One group (or a backend without grouping) renders
  /// exactly today's flat grid; multiple groups render a titled section per
  /// group. Every section's grid shares the screen-global focus index space
  /// so D-pad navigation and [navigateToGrid] restore work across sections.
  List<Widget> _buildDiscographySlivers(BuildContext context) {
    if (_discographyGroups.length <= 1) {
      return [buildFocusableGrid(items: items, onRefresh: updateItem, shape: CardShape.square)];
    }

    final sectionTitleStyle = Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontWeight: .bold, fontSize: PlatformDetector.isTV() ? 28 : null);

    final slivers = <Widget>[];
    var offset = 0;
    for (final group in _discographyGroups) {
      final groupItems = items.sublist(offset, offset + group.items.length);
      final sectionOffset = offset;
      offset += group.items.length;
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_discographyGroupTitle(group.kind), style: sectionTitleStyle),
          ),
        ),
      );
      slivers.add(
        buildFocusableGrid(
          items: groupItems,
          onRefresh: updateItem,
          shape: CardShape.square,
          indexOffset: sectionOffset,
        ),
      );
    }
    return slivers;
  }

  String _discographyGroupTitle(DiscographyGroupKind kind) => switch (kind) {
    DiscographyGroupKind.albums => t.libraries.groupings.albums,
    DiscographyGroupKind.singlesAndEps => t.music.discography.singlesAndEps,
    DiscographyGroupKind.live => t.music.discography.live,
    DiscographyGroupKind.compilations => t.music.discography.compilations,
  };

  /// The Kinora TV page ([KTvArtistPage]): same data and actions, drawn on the TV canvas.
  Widget _buildKinoraTv() {
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(widget.artist.serverId));
    return OverlaySheetHost(
      canPop: true,
      child: Scaffold(
        backgroundColor: KColors.bg,
        body: FlatGlassScope(
          child: KTvCanvas(
            child: KTvArtistPage(
              artist: widget.artist,
              client: client,
              groups: _discographyGroups,
              loading: isLoading,
              error: errorMessage,
              onRetry: loadItems,
              onPlay: () => unawaited(_playAll()),
              onShuffle: () => unawaited(_playAll(shuffle: true)),
              onInstantMix: (client?.capabilities.instantMix ?? false)
                  ? () => unawaited(playInstantMix(context, widget.artist))
                  : null,
              onOpenAlbum: (album) => unawaited(navigateToAlbum(context, album)),
              onRefresh: updateItem,
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) return _buildKinoraTv();
    return buildDetailScaffold(
      slivers: [
        CustomAppBar(
          // The header below already names the artist: the bar shows it once that scrolls away.
          title: ScrollRevealTitle(
            controller: scrollController,
            anchor: _titleKey,
            child: Text(widget.artist.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          pinned: kinoraPhoneLayout(context),
          // As wide as the back button, so the title sits in the middle of the screen.
          actions: kinoraPhoneLayout(context) ? const [SizedBox(width: 56)] : null,
          onBackPressed: popFromAppBar,
        ),
        SliverToBoxAdapter(child: kinoraPhoneLayout(context) ? _buildKinoraHeader() : _buildHeader()),
        ...buildStateSlivers(),
        // Albums arrive newest-first from both backends — no client-side sort.
        if (hasItems) ..._buildDiscographySlivers(context),
        // Keep the last rows reachable above the floating mini-player.
        SliverToBoxAdapter(child: SizedBox(height: context.watch<MiniPlayerInsetController?>()?.overlayHeight ?? 0)),
      ],
    );
  }
}
