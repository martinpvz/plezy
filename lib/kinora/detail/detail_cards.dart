import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../mixins/context_menu_tap_mixin.dart';
import '../../models/download_models.dart';
import '../../providers/download_provider.dart';
import '../../providers/watch_state_store.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/download_status_icon.dart';
import '../../widgets/media_context_menu.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/placeholder_container.dart';
import '../hero_source.dart';
import '../pressable.dart';
import '../tokens.dart';

/// Episode card width in the horizontal season row.
const double kEpisodeTileWidth = 250;
const double _episodeImageHeight = kEpisodeTileWidth * 9 / 16;

/// Height the season row needs for [KEpisodeTile]s at the current text scale.
double kEpisodeRowHeight(BuildContext context) =>
    _episodeImageHeight + 10 + MediaQuery.textScalerOf(context).scale(1) * 108;

/// Apple TV episode card: 16:9 artwork (white progress bar, watched tick,
/// play glyph), "EPISODIO 3", title, 2-line description and duration with a
/// ••• button for the item's context menu.
class KEpisodeTile extends StatefulWidget {
  const KEpisodeTile({
    super.key,
    required this.episode,
    required this.onTap,
    this.client,
    this.isOffline = false,
    this.localPosterPath,
    this.hideSpoilers = false,
    this.focusNode,
    this.onNavigateUp,
    this.onRefresh,
    this.onListRefresh,
  });

  final MediaItem episode;
  final VoidCallback onTap;
  final MediaServerClient? client;
  final bool isOffline;
  final String? localPosterPath;
  final bool hideSpoilers;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final Future<void> Function(MediaItem source)? onRefresh;
  final Future<void> Function()? onListRefresh;

  @override
  State<KEpisodeTile> createState() => _KEpisodeTileState();
}

class _KEpisodeTileState extends State<KEpisodeTile> with ContextMenuTapMixin<KEpisodeTile> {
  @override
  Widget build(BuildContext context) {
    final episode = context.withFreshWatchState(widget.episode);
    final blur = widget.hideSpoilers && episode.shouldHideSpoiler;
    final duration = episode.durationMs;
    final offset = episode.viewOffsetMs ?? 0;
    final progress = duration != null && duration > 0 && offset > 0 && !episode.isWatched
        ? (offset / duration).clamp(0.0, 1.0)
        : null;
    final String? durationText;
    if (duration == null) {
      durationText = null;
    } else if (progress != null) {
      durationText = t.discover.minutesLeft(minutes: ((duration - offset) / 60000).ceil().toString());
    } else {
      durationText = formatDurationTextual(duration);
    }
    final index = episode.index;

    Widget image = ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(KRadii.card)),
      child: SizedBox(
        width: kEpisodeTileWidth,
        height: _episodeImageHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (blur)
              ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: _thumbnail(episode))
            else
              _thumbnail(episode),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0x00000000), Color(0x80000000)],
                  stops: [0, 0.55, 1],
                ),
              ),
            ),
            const Positioned(
              left: 10,
              bottom: 9,
              child: AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 22, color: Colors.white),
            ),
            if (progress != null) Positioned(left: 38, right: 12, bottom: 18, child: _ProgressBar(value: progress)),
            if (episode.isWatched)
              const Positioned(
                top: 8,
                right: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xE6FFFFFF), shape: BoxShape.circle),
                  child: Padding(
                    padding: EdgeInsets.all(2),
                    child: AppIcon(Symbols.check_rounded, size: 14, color: Colors.black, weight: 700),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(KRadii.card)),
                border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
              ),
            ),
          ],
        ),
      ),
    );
    image = KHeroSource(
      id: episode.id,
      borderRadius: const BorderRadius.all(Radius.circular(KRadii.card)),
      child: image,
    );

    final summary = episode.summary;
    final content = SizedBox(
      width: kEpisodeTileWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          image,
          const SizedBox(height: 10),
          // The row has a fixed height; very large text scales clip here
          // instead of overflowing.
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: AlignmentDirectional.topStart,
                maxHeight: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index != null)
                      Text(
                        t.kinoraDetail.episodeNumber(number: index.toString()).toUpperCase(),
                        maxLines: 1,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.66,
                          color: Color(0x99FFFFFF),
                        ),
                      ),
                    Text(
                      episode.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: KColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(13 * 1.32 * 2),
                      child: !blur && summary != null && summary.isNotEmpty
                          ? Text(
                              summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                height: 1.32,
                                color: Color(0xB8FFFFFF),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (durationText != null)
                          Flexible(
                            child: Text(
                              durationText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Color(0xD9FFFFFF)),
                            ),
                          ),
                        if (!widget.isOffline && episode.serverId != null) _DownloadBadge(episode: episode),
                        const Spacer(),
                        Pressable(
                          onTap: showContextMenu,
                          child: Semantics(
                            button: true,
                            label: t.common.options,
                            child: const Padding(
                              padding: EdgeInsets.fromLTRB(10, 2, 2, 2),
                              child: AppIcon(Symbols.more_horiz_rounded, size: 22, color: Color(0xD9FFFFFF)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return MergeSemantics(
      child: FocusableWrapper(
        focusNode: widget.focusNode,
        enableLongPress: true,
        onNavigateUp: widget.onNavigateUp,
        onSelect: widget.onTap,
        onLongPress: showContextMenuFromTap,
        borderRadius: KRadii.card,
        disableScale: true,
        child: MediaContextMenu(
          key: contextMenuKey,
          item: episode,
          onRefresh: widget.onRefresh,
          onListRefresh: widget.onListRefresh,
          child: Listener(
            key: Key(episode.id),
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) => storeTapPosition(TapDownDetails(globalPosition: e.position, kind: e.kind)),
            child: GestureDetector(
              onSecondaryTap: showContextMenuFromTap,
              child: Pressable(
                onTap: widget.onTap,
                onLongPress: showContextMenuFromTap,
                pressedScale: 0.97,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumbnail(MediaItem episode) {
    const fallback = PlaceholderContainer(child: AppIcon(Symbols.movie_rounded, fill: 1, size: 32));
    if (widget.isOffline && widget.localPosterPath != null) {
      return OptimizedMediaImage.thumb(
        client: null,
        imagePath: null,
        localFilePath: widget.localPosterPath,
        width: kEpisodeTileWidth,
        height: _episodeImageHeight,
        errorWidget: (_, _, _) => fallback,
      );
    }
    if (episode.thumbPath == null) return fallback;
    return OptimizedMediaImage.thumb(
      client: widget.client,
      imagePath: episode.thumbPath,
      width: kEpisodeTileWidth,
      height: _episodeImageHeight,
      placeholder: (_, _) => const PlaceholderContainer(),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 4,
      decoration: const BoxDecoration(color: KColors.progressTrack, borderRadius: BorderRadius.all(Radius.circular(2))),
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0.04, 1.0),
        child: const DecoratedBox(
          decoration: BoxDecoration(color: KColors.progressFill, borderRadius: BorderRadius.all(Radius.circular(2))),
          child: SizedBox.expand(),
        ),
      ),
    );
  }
}

class _DownloadBadge extends StatelessWidget {
  const _DownloadBadge({required this.episode});
  final MediaItem episode;

  @override
  Widget build(BuildContext context) {
    return Selector<DownloadProvider, (DownloadStatus?, double?, bool)>(
      selector: (_, p) {
        final progress = p.getProgress(episode.globalKey);
        return (progress?.status, progress?.progressPercent, p.isQueueing(episode.globalKey));
      },
      builder: (context, slice, _) {
        final (status, percent, queueing) = slice;
        const muted = Color(0xB3FFFFFF);
        Widget? icon;
        if (queueing) {
          icon = const DownloadQueueingSpinner(size: 12, color: muted);
        } else if (status != null) {
          icon = DownloadStatusIcon(
            status: status,
            size: status == DownloadStatus.downloading ? 14 : 12,
            variant: DownloadStatusIconVariant.muted,
            mutedBase: muted,
            progress: percent,
          );
        }
        if (icon == null) return const SizedBox.shrink();
        return Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: icon);
      },
    );
  }
}

/// Trailer / extra card (300×186-ish, 16 radius) with title and duration.
class KExtraCard extends StatelessWidget {
  const KExtraCard({super.key, required this.item, required this.onTap, this.client, this.width = 300});
  final MediaItem item;
  final VoidCallback onTap;
  final MediaServerClient? client;
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = width * 0.62;
    final duration = item.durationMs;
    return Pressable(
      onTap: onTap,
      pressedScale: 0.97,
      child: Semantics(
        button: true,
        label: item.displayTitle,
        excludeSemantics: true,
        child: KHeroSource(
          id: item.id,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          child: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OptimizedMediaImage.thumb(
                    client: client,
                    imagePath: item.thumbPath ?? item.artPath,
                    width: width,
                    height: height,
                    placeholder: (_, _) => const PlaceholderContainer(),
                    errorWidget: (_, _, _) => const PlaceholderContainer(),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x00000000), Color(0x99000000)],
                        stops: [0, 0.5, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 11,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: KColors.text,
                          ),
                        ),
                        if (duration != null)
                          Text(
                            formatDurationTextual(duration),
                            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Color(0xBFFFFFFF)),
                          ),
                      ],
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                      border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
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
