import 'dart:io';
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
import '../../utils/media_image_helper.dart';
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
const double _episodeRadius = 14;

/// Height of a [KEpisodeTile] (and of the season row) at the current text
/// scale: 234 at 1.0, as on the canvas.
double kEpisodeRowHeight(BuildContext context) =>
    _episodeImageHeight + MediaQuery.textScalerOf(context).scale(1) * (234 - _episodeImageHeight);

/// Apple TV episode card: one rounded card. The still sits on top and the
/// card's lower part carries on from it, blurred, darkened and tinted by the
/// still itself; over that, "EPISODIO 3", the title, a 3-line description and
/// a row with the progress, the duration and a ••• button for the item's
/// context menu.
///
/// The blur is not a filter. The lower part is a second decode of the same
/// still at a few dozen pixels, stretched: a soft, colour-true texture that
/// costs one quad. A short ramp of translucent bands of it over the bottom of
/// the sharp still stands in for the progressive blur.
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

    final cardHeight = kEpisodeRowHeight(context);
    final soft = _softProvider(context, episode);
    const softAlignment = Alignment.bottomCenter;

    Widget softImage({double opacity = 1}) => Image(
      image: soft!,
      width: kEpisodeTileWidth,
      height: _episodeImageHeight,
      fit: BoxFit.cover,
      alignment: softAlignment,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      opacity: opacity == 1 ? null : AlwaysStoppedAnimation<double>(opacity),
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    final summary = episode.summary;
    final text = Column(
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
        const SizedBox(height: 3),
        Text(
          episode.title ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600, color: KColors.text),
        ),
        if (!blur && summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            summary,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.32, color: Color(0xB8FFFFFF)),
          ),
        ],
        const SizedBox(height: 5),
        Row(
          children: [
            if (progress != null) ...[
              SizedBox(width: 40, child: _ProgressBar(value: progress)),
              const SizedBox(width: 7),
            ] else if (episode.isWatched) ...[
              const AppIcon(Symbols.check_circle_rounded, fill: 1, size: 15, color: Color(0xD9FFFFFF)),
              const SizedBox(width: 5),
            ],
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
                  padding: EdgeInsets.fromLTRB(12, 2, 0, 2),
                  child: AppIcon(Symbols.more_horiz_rounded, size: 22, color: Color(0xD9FFFFFF)),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    const rampBands = 6;
    const rampHeight = 54.0;
    final content = KHeroSource(
      id: episode.id,
      borderRadius: const BorderRadius.all(Radius.circular(_episodeRadius)),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(_episodeRadius)),
        child: SizedBox(
          width: kEpisodeTileWidth,
          height: cardHeight,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              const Positioned.fill(child: ColoredBox(color: KColors.surface)),
              // The lower part: the still again, tiny and stretched, upside
              // down so it carries on from the still's bottom edge.
              if (soft != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: _episodeImageHeight,
                  bottom: 0,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: _episodeImageHeight,
                      maxHeight: _episodeImageHeight,
                      child: Transform.flip(flipY: true, child: softImage()),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: _episodeImageHeight,
                child: blur
                    ? ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: _thumbnail(episode))
                    : _thumbnail(episode),
              ),
              // Sharp to soft: bands of the soft copy, each a step denser.
              if (soft != null && !blur)
                for (var i = 0; i < rampBands; i++)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: _episodeImageHeight,
                    child: ClipRect(
                      clipper: _BandClipper(
                        _episodeImageHeight - rampHeight + i * rampHeight / rampBands,
                        _episodeImageHeight - rampHeight + (i + 1) * rampHeight / rampBands,
                      ),
                      child: softImage(opacity: (i + 1) / (rampBands + 1)),
                    ),
                  ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x00000000), Color(0x52000000), Color(0x8C000000)],
                      stops: [0, 0.32, 0.6, 1],
                    ),
                  ),
                ),
              ),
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
              Positioned(left: 12, right: 12, bottom: 9, child: text),
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(_episodeRadius)),
                      border: Border.fromBorderSide(BorderSide(color: Color(0x1FFFFFFF))),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return MergeSemantics(
      child: FocusableWrapper(
        focusNode: widget.focusNode,
        enableLongPress: true,
        onNavigateUp: widget.onNavigateUp,
        onSelect: widget.onTap,
        onLongPress: showContextMenuFromTap,
        borderRadius: _episodeRadius,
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

  /// The still at a few dozen pixels (same file as [_thumbnail], its own tiny
  /// decode), or null without artwork.
  ImageProvider? _softProvider(BuildContext context, MediaItem episode) {
    const softWidth = 40;
    final local = widget.localPosterPath;
    if (widget.isOffline && local != null) {
      return ResizeImage(FileImage(File(local)), width: softWidth, policy: ResizeImagePolicy.fit);
    }
    final path = episode.thumbPath;
    if (path == null || path.isEmpty) return null;
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: widget.client,
      thumbPath: path,
      maxWidth: kEpisodeTileWidth,
      maxHeight: _episodeImageHeight,
      pixelRatio: MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.thumb),
      imageType: ImageType.thumb,
    );
    if (url.isEmpty) return null;
    return MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: softWidth, memHeight: softWidth);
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

/// Clips to the horizontal band between [top] and [bottom].
class _BandClipper extends CustomClipper<Rect> {
  const _BandClipper(this.top, this.bottom);
  final double top;
  final double bottom;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top, size.width, bottom);

  @override
  bool shouldReclip(_BandClipper old) => old.top != top || old.bottom != bottom;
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
