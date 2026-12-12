import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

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
import '../phone_layout.dart';
import '../pressable.dart';
import '../resume_progress.dart';
import '../tokens.dart';

/// Episode card width in the horizontal season row.
const double kEpisodeTileWidth = 264;
const double _episodeBaseHeight = 234;
const double _episodeImageHeight = kEpisodeTileWidth * 9 / 16;

/// Episode card width in this window: [kEpisodeTileWidth], scaled by
/// [KTablet.cardScale] on tablets (exactly 1.0 on phones).
double kEpisodeTileWidthOf(BuildContext context) =>
    kEpisodeTileWidth * (kinoraTablet(context) ? KTablet.cardScale : 1.0);
const double _episodeRadius = 16;

/// Height of a [KEpisodeTile] (and of the season row) at the current text
/// scale: 234 at 1.0, as on the canvas.
double kEpisodeRowHeight(BuildContext context) =>
    _episodeImageHeight * (kinoraTablet(context) ? KTablet.cardScale : 1.0) +
    MediaQuery.textScalerOf(context).scale(1) * (_episodeBaseHeight - _episodeImageHeight);

/// Apple TV episode card: one rounded card with the still continuous edge to
/// edge, its bottom ~60% dissolved through a pre-baked progressive Gaussian blur
/// and velvety dark scrim; over that, "EPISODIO 3", title, 3-line summary, and
/// a row with progress/duration and a right-aligned ••• button.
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
    final progress = duration != null && hasMeaningfulProgress(offset, duration) && !episode.isWatched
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
    final tileWidth = kEpisodeTileWidthOf(context);
    final soft = _softProvider(context, episode, cardHeight, width: blur ? _spoilerWidth : _softWidth);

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
              color: Color(0xB3FFFFFF),
            ),
          ),
        const SizedBox(height: 3),
        Text(
          episode.title ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            height: 1.2,
            color: KColors.text,
          ),
        ),
        if (!blur && summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            summary,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.32, color: Color(0xC7FFFFFF)),
          ),
        ],
        const SizedBox(height: 5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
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
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xCCFFFFFF),
                        ),
                      ),
                    ),
                  if (!widget.isOffline && episode.serverId != null) _DownloadBadge(episode: episode),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              onTap: showContextMenu,
              child: Semantics(
                button: true,
                label: t.common.options,
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(10, 4, 0, 4),
                  child: AppIcon(Symbols.more_horiz_rounded, size: 20, color: Color(0xCCFFFFFF)),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    // A hidden spoiler is the still decoded at ~20 pixels and scaled up
    // with a smoothing filter: it reads as blurred and costs nothing per frame
    // (it used to be an ImageFiltered, re-blurred every frame the row scrolled).
    // Without artwork there is nothing to hide: the placeholder as usual.
    final stillContent = blur && soft != null
        ? Image(
            image: soft,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.35),
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const ColoredBox(color: KColors.surface),
          )
        : _thumbnail(episode, tileWidth, cardHeight);
    final content = RepaintBoundary(
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(_episodeRadius)),
        child: SizedBox(
          width: tileWidth,
          height: cardHeight,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              const Positioned.fill(child: ColoredBox(color: KColors.surface)),
              Positioned.fill(
                child: soft != null && !blur ? _EpisodeSoftArt(image: soft, child: stillContent) : stillContent,
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0x00000000),
                        Color(0x2E000000),
                        Color(0x7A000000),
                        Color(0xB8000000),
                        Color(0xD6000000),
                      ],
                      stops: [0.0, 0.28, 0.44, 0.62, 0.82, 1.0],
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
              Positioned(left: 14, right: 14, bottom: 10, child: text),
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(_episodeRadius)),
                      border: Border.fromBorderSide(BorderSide(color: Color(0x24FFFFFF), width: 0.75)),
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

  /// Decode width of the soft art behind a watched/unwatched still.
  static const _softWidth = 72;

  /// Decode width of a hidden spoiler: so few pixels that, smoothly upscaled
  /// ~15x, nothing recognizable survives (just colour and light).
  static const _spoilerWidth = 20;

  /// The still at a few dozen pixels (same file URL as [_thumbnail], tiny
  /// decode), or null without artwork.
  ImageProvider? _softProvider(BuildContext context, MediaItem episode, double cardHeight, {required int width}) {
    final softWidth = width;
    final local = widget.localPosterPath;
    if (widget.isOffline && local != null) {
      return ResizeImage(FileImage(File(local)), width: softWidth, policy: ResizeImagePolicy.fit);
    }
    final path = episode.thumbPath;
    if (path == null || path.isEmpty) return null;
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: widget.client,
      thumbPath: path,
      maxWidth: kEpisodeTileWidthOf(context),
      maxHeight: cardHeight,
      pixelRatio: MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.thumb),
      imageType: ImageType.thumb,
    );
    if (url.isEmpty) return null;
    return MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: softWidth, memHeight: softWidth);
  }

  Widget _thumbnail(MediaItem episode, double tileWidth, double cardHeight) {
    const fallback = PlaceholderContainer(child: AppIcon(Symbols.movie_rounded, fill: 1, size: 32));
    const stillAlignment = Alignment(0, -0.35);
    if (widget.isOffline && widget.localPosterPath != null) {
      return OptimizedMediaImage.thumb(
        client: null,
        imagePath: null,
        localFilePath: widget.localPosterPath,
        width: tileWidth,
        height: cardHeight,
        fit: BoxFit.cover,
        alignment: stillAlignment,
        errorWidget: (_, _, _) => fallback,
      );
    }
    if (episode.thumbPath == null) return fallback;
    return OptimizedMediaImage.thumb(
      client: widget.client,
      imagePath: episode.thumbPath,
      width: tileWidth,
      height: cardHeight,
      fit: BoxFit.cover,
      alignment: stillAlignment,
      placeholder: (_, _) => const PlaceholderContainer(),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

/// Paints an episode card's lower progressive Gaussian blur over the continuous
/// full-bleed [child] still.
///
/// Resolves one tiny decode of the episode still, bakes a blurred + vertically
/// masked `64×57` image into a small shared LRU cache once, and draws that
/// single texture over the bottom ~60% of the card — zero mirror flip, zero
/// stepped bands, zero live blur filters during scroll.
class _EpisodeSoftArt extends StatefulWidget {
  const _EpisodeSoftArt({required this.image, required this.child});

  /// The still at a few dozen pixels.
  final ImageProvider image;

  final Widget child;

  @override
  State<_EpisodeSoftArt> createState() => _EpisodeSoftArtState();
}

class _EpisodeSoftArtState extends State<_EpisodeSoftArt> {
  static final LinkedHashMap<Object, ui.Image> _blurCache = LinkedHashMap<Object, ui.Image>();
  static const int _maxCache = 32;
  static const int _blurWidth = 64;
  static const int _blurHeight = 57;

  ImageStream? _stream;
  ui.Image? _baked;
  late final ImageStreamListener _listener = ImageStreamListener(_onImage, onError: (_, _) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_EpisodeSoftArt old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  static ui.Image? _obtainBakedBlur(Object key, ui.Image src) {
    final cached = _blurCache.remove(key);
    if (cached != null) {
      _blurCache[key] = cached;
      return cached.clone();
    }
    final baked = _bakeProgressiveBlur(src);
    if (baked == null) return null;
    while (_blurCache.length >= _maxCache) {
      _blurCache.remove(_blurCache.keys.first)?.dispose();
    }
    _blurCache[key] = baked;
    return baked.clone();
  }

  static ui.Image? _bakeProgressiveBlur(ui.Image src) {
    if (src.width <= 0 || src.height <= 0) return null;
    final rect = Rect.fromLTWH(0, 0, _blurWidth.toDouble(), _blurHeight.toDouble());
    final srcSize = Size(src.width.toDouble(), src.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, srcSize, rect.size);
    final srcRect = const Alignment(0, -0.35).inscribe(fitted.source, Offset.zero & srcSize);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.saveLayer(rect, Paint());
    canvas.saveLayer(
      rect,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 3.2, sigmaY: 3.2, tileMode: ui.TileMode.clamp),
    );
    canvas.drawImageRect(src, srcRect, rect, Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
            Color(0x52FFFFFF),
            Color(0xC7FFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
          ],
          const [0.0, 0.30, 0.42, 0.54, 0.66, 1.0],
        ),
    );
    canvas.restore();

    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_blurWidth, _blurHeight);
    } catch (_) {
      return null;
    } finally {
      picture.dispose();
    }
  }

  void _onImage(ImageInfo info, bool sync) {
    if (!mounted) {
      info.dispose();
      return;
    }
    final baked = _obtainBakedBlur(widget.image, info.image);
    info.dispose();
    if (baked == null) return;
    final old = _baked;
    // Gapless: the previous picture stays until the new one is ready.
    if (sync) {
      _baked = baked;
    } else {
      setState(() => _baked = baked);
    }
    old?.dispose();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _baked?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baked = _baked;
    return CustomPaint(foregroundPainter: baked == null ? null : _EpisodeSoftPainter(baked), child: widget.child);
  }
}

class _EpisodeSoftPainter extends CustomPainter {
  const _EpisodeSoftPainter(this.image);

  final ui.Image image;

  static final Paint _paint = Paint()..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, Offset.zero & size, _paint);
  }

  @override
  bool shouldRepaint(_EpisodeSoftPainter old) => !identical(old.image, image);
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

  /// Card height for [width] (the extras row is this tall).
  static double heightFor(double width) => width * 0.62;

  /// Card width in this window: 300 scaled by [KTablet.cardScale] on tablets.
  static double widthOf(BuildContext context) => 300 * (kinoraTablet(context) ? KTablet.cardScale : 1.0);
  final MediaItem item;
  final VoidCallback onTap;
  final MediaServerClient? client;
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = heightFor(width);
    final duration = item.durationMs;
    return Pressable(
      onTap: onTap,
      pressedScale: 0.97,
      child: Semantics(
        button: true,
        label: item.displayTitle,
        excludeSemantics: true,
        // No KHeroSource: an extra opens the player, not a page that grows
        // out of the card.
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
    );
  }
}
