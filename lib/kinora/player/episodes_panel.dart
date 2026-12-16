import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../providers/playback_state_provider.dart';
import '../../services/settings_service.dart';
import '../../utils/formatters.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/scroll_utils.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/video_controls/widgets/media_selector_thumbnail.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import 'player_glass.dart';

/// Desktop "Episodios" side panel of the player (Reproductor desktop mockup):
/// a glass sheet on the right edge, 400 px wide with a 28 px radius, listing
/// the season being played (the play queue) with each episode's still,
/// progress and length. The episode playing is highlighted; a click plays one.
///
/// Placed by its owner (right 16, top 16, bottom 16); it paints nothing outside
/// its own bounds. It slides in from the right once, and leaves with the
/// chrome (it is unmounted, there is no exit animation to keep running).
class PlayerEpisodesPanel extends StatefulWidget {
  const PlayerEpisodesPanel({super.key, required this.onSelected, required this.onClose});

  static const double width = 400;
  static const double margin = 16;
  static const double radius = 28;

  final ValueChanged<MediaItem> onSelected;
  final VoidCallback onClose;

  @override
  State<PlayerEpisodesPanel> createState() => _PlayerEpisodesPanelState();
}

class _PlayerEpisodesPanelState extends State<PlayerEpisodesPanel> {
  final _initialScroll = InitialItemScrollController();

  @override
  void dispose() {
    _initialScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduced ? 1 : 0, end: 1),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Transform.translate(
        offset: Offset((1 - t) * (PlayerEpisodesPanel.width + PlayerEpisodesPanel.margin), 0),
        child: child,
      ),
      // Swallows clicks on the panel's own surface, so they never reach the
      // video behind (where a click toggles playback).
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: GlassSurface(
          borderRadius: const BorderRadius.all(Radius.circular(PlayerEpisodesPanel.radius)),
          blur: 34,
          saturation: 1.9,
          tint: const Color(0x9E1E1E22),
          backdrop: kPlayerGlassReadsVideo,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Consumer<PlaybackStateProvider>(builder: (context, playback, _) => _buildContent(context, playback)),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, PlaybackStateProvider playback) {
    final items = playback.loadedItems;
    final currentId = playback.currentPlayQueueItemID;
    final currentIndex = items.indexWhere((i) => playback.playQueueItemIdFor(i) == currentId);
    final current = currentIndex >= 0 ? items[currentIndex] : (items.isEmpty ? null : items.first);
    final season = current?.parentIndex;
    final title = season != null ? t.common.seasonNumber(number: season.toString()) : t.kinoraPlayer.episodes;
    _initialScroll.maybeScrollTo(currentIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
            ),
            Tooltip(
              message: t.common.close,
              excludeFromSemantics: true,
              child: Semantics(
                button: true,
                label: t.common.close,
                onTap: widget.onClose,
                excludeSemantics: true,
                child: Pressable(
                  onTap: widget.onClose,
                  pressedScale: 0.9,
                  child: const PlayerGlassCircle(
                    size: 34,
                    child: AppIcon(Symbols.close_rounded, fill: 0, weight: 700, color: Colors.white, size: 15),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SettingValueBuilder<bool>(
            pref: SettingsService.hideSpoilers,
            builder: (context, hideSpoilers, _) => ListView.builder(
              controller: _initialScroll.controller,
              padding: EdgeInsets.zero,
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return _EpisodeRow(
                  key: index == 0 ? _initialScroll.firstItemKey : null,
                  item: item,
                  isCurrent: index == currentIndex,
                  hideSpoilers: hideSpoilers,
                  onTap: () => widget.onSelected(item),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeRow extends StatefulWidget {
  const _EpisodeRow({
    super.key,
    required this.item,
    required this.isCurrent,
    required this.hideSpoilers,
    required this.onTap,
  });

  final MediaItem item;
  final bool isCurrent;
  final bool hideSpoilers;
  final VoidCallback onTap;

  @override
  State<_EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends State<_EpisodeRow> {
  static const double _thumbW = 132;
  static const double _thumbH = 74;
  static const TextStyle _muted = TextStyle(fontFamily: 'Inter', fontSize: 12, color: Color(0x99EBEBF5), height: 1.25);

  bool _hover = false;

  double get _progress {
    final item = widget.item;
    if (item.isWatched && !item.hasActiveProgress) return 1;
    final duration = item.durationMs ?? 0;
    final offset = item.viewOffsetMs ?? 0;
    if (duration <= 0 || offset <= 0) return 0;
    return (offset / duration).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final number = item.index;
    final label = number != null ? t.kinoraDetail.episodeNumber(number: number.toString()) : null;
    final duration = item.durationMs;
    final progress = _progress;
    final client = context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));
    final bg = widget.isCurrent
        ? const Color(0x1FFFFFFF)
        : _hover
        ? const Color(0x14FFFFFF)
        : Colors.transparent;

    return Semantics(
      button: true,
      selected: widget.isCurrent,
      label: item.title,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.all(Radius.circular(16))),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _thumbW,
                    height: _thumbH,
                    child: Stack(
                      children: [
                        MediaSelectorThumbnail(
                          width: _thumbW,
                          height: _thumbH,
                          radius: 10,
                          isCurrent: false,
                          borderColor: Colors.white,
                          blurThumbnail: widget.hideSpoilers && item.shouldHideSpoiler,
                          thumbnail: item.thumbPath == null
                              ? null
                              : OptimizedMediaImage.thumb(
                                  client: client,
                                  imagePath: item.thumbPath,
                                  width: _thumbW,
                                  height: _thumbH,
                                  fit: BoxFit.cover,
                                  errorWidget: (context, url, error) =>
                                      const AppIcon(Symbols.image_rounded, fill: 1, color: Colors.white54, size: 28),
                                ),
                        ),
                        if (progress > 0)
                          Positioned(
                            left: 6,
                            right: 6,
                            bottom: 5,
                            height: 3,
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                color: Color(0x4DFFFFFF),
                                borderRadius: BorderRadius.all(Radius.circular(2)),
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: progress,
                                  heightFactor: 1,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.all(Radius.circular(2)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (label != null) Text(label, style: _muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 3),
                        Text(
                          item.title ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            height: 1.25,
                          ),
                        ),
                        if (duration != null && duration > 0) ...[
                          const SizedBox(height: 3),
                          Text(formatDurationTextual(duration), style: _muted),
                        ],
                      ],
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
