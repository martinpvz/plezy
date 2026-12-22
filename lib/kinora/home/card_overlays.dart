import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../services/settings_service.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/media_progress_bar.dart';
import '../../widgets/rasterized_gradient.dart';
import '../resume_progress.dart';
import '../tokens.dart';
import '../tv/tv_layout.dart';

/// Kinora phone version of `WatchedIndicator` for card artwork: a white
/// "glass" check / unwatched count in the corner and a white progress bar
/// floating above the bottom edge. Same settings gates as the original.
///
/// The glass is faked with a translucent dark fill and a hairline rim: real
/// backdrop sampling inside every card of a scrolling row would cost a
/// BackdropFilter per card per frame.
class KCardWatchOverlay extends StatelessWidget {
  const KCardWatchOverlay({super.key, required this.item, this.wide = false, this.scale = 1});

  final MediaItem item;

  /// Size factor of the badges and the bar (the TV cards draw them larger).
  final double scale;

  /// Landscape (16:9) cards get a slightly wider progress inset.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instance;
    final showCount = settings.read(SettingsService.showUnwatchedCount);
    final showWatched = settings.read(SettingsService.showWatchedIndicators);
    final hasActiveProgress = item.hasResumeProgress;
    final unwatched = item.unwatchedCount;
    final inset = (wide ? 10.0 : 7.0) * scale;

    return Stack(
      children: [
        if (showWatched && item.isWatched && !hasActiveProgress)
          Positioned(
            top: 6 * scale,
            right: 6 * scale,
            child: _GlassBadge(
              scale: scale,
              child: AppIcon(Symbols.check_rounded, fill: 1, weight: 700, color: KColors.text, size: 13 * scale),
            ),
          ),
        if (showCount &&
            !item.isWatched &&
            (item.kind == MediaKind.show || item.kind == MediaKind.season) &&
            unwatched != null &&
            unwatched > 0)
          Positioned(
            top: 6 * scale,
            right: 6 * scale,
            child: _GlassBadge(
              wide: unwatched > 9,
              scale: scale,
              child: Text(
                '$unwatched',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11 * scale,
                  fontWeight: FontWeight.w700,
                  color: KColors.text,
                  height: 1,
                ),
              ),
            ),
          ),
        if (hasActiveProgress)
          Positioned(
            left: inset,
            right: inset,
            bottom: inset,
            child: MediaProgressBar(viewOffset: item.viewOffsetMs!, duration: item.durationMs!, minHeight: 4 * scale),
          ),
        if (item.isSeason && item.isPartiallyWatched)
          Positioned(
            left: inset,
            right: inset,
            bottom: inset,
            child: KProgressBar(value: item.leafWatchFraction ?? 0, height: 4 * scale),
          ),
      ],
    );
  }
}

/// What a Kinora phone "Continue Watching" card carries inside its artwork,
/// as on the canvas and in the Apple TV app's Up Next: the title, and under
/// it a short progress bar with what is left ("T1E3 · quedan 21 min"), over a
/// gradient scrim. Nothing sits under the card.
class KContinueCardOverlay extends StatelessWidget {
  const KContinueCardOverlay({super.key, required this.item, this.scale = 1});

  final MediaItem item;

  /// Size factor of the text, bar and capsule (the TV cards are drawn larger).
  final double scale;

  static const LinearGradient _scrim = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000), Color(0xB3000000)],
    stops: [0, 0.42, 0.72, 1],
  );

  /// An episode nobody has started: the next one from On Deck. It gets the
  /// "Siguiente episodio" capsule instead of a progress bar.
  static bool isNextEpisode(MediaItem item) {
    if (!item.isEpisode) return false;
    return !item.hasResumeProgress;
  }

  /// The secondary line of an unstarted next episode: "T1 E5 · 48 min".
  static String? nextEpisodeMetaFor(MediaItem item) {
    final parts = <String>[];
    final season = item.parentIndex;
    final episode = item.index;
    if (season != null && episode != null) {
      parts.add(t.kinoraHome.nextEpisodeLabel(season: season.toString(), episode: episode.toString()));
    }
    final duration = item.durationMs;
    if (duration != null && duration > 0) {
      parts.add(t.kinoraHome.minutesShort(minutes: (duration / 60000).round().clamp(1, 1 << 30).toString()));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static String? metaFor(MediaItem item) {
    final parts = <String>[];
    final season = item.parentIndex;
    final episode = item.index;
    if (item.isEpisode && season != null && episode != null) {
      parts.add(t.discover.playEpisode(season: season.toString(), episode: episode.toString()));
    }
    final duration = item.durationMs;
    final offset = item.viewOffsetMs ?? 0;
    if (item.hasResumeProgress && duration != null) {
      parts.add(t.discover.minutesLeft(minutes: ((duration - offset) / 60000).ceil().toString()));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final duration = item.durationMs;
    final offset = item.viewOffsetMs ?? 0;
    final progress = duration != null && item.hasResumeProgress ? (offset / duration).clamp(0.0, 1.0) : null;
    final nextEpisode = isNextEpisode(item);
    final meta = nextEpisode ? nextEpisodeMetaFor(item) : metaFor(item);
    return Stack(
      fit: StackFit.expand,
      children: [
        // On a TV the scrim is a strip stretched over the card: Skia shades a
        // live gradient again on every frame the row repaints. Elsewhere it
        // stays the plain gradient.
        if (kinoraTvLayout(context))
          const RasterizedGradient(gradient: _scrim)
        else
          const DecoratedBox(decoration: BoxDecoration(gradient: _scrim)),
        Positioned(
          left: 12 * scale,
          right: 12 * scale,
          bottom: 10 * scale,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15 * scale,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  height: 1.2,
                  color: KColors.text,
                ),
              ),
              if (nextEpisode || progress != null || meta != null) ...[
                SizedBox(height: 4 * scale),
                Row(
                  children: [
                    if (nextEpisode) ...[
                      Flexible(child: _NextEpisodeCapsule(scale: scale)),
                      SizedBox(width: 7 * scale),
                    ],
                    if (!nextEpisode && progress != null) ...[
                      SizedBox(
                        width: 30 * scale,
                        child: KProgressBar(value: progress < 0.06 ? 0.06 : progress, height: 4 * scale),
                      ),
                      SizedBox(width: 7 * scale),
                    ],
                    if (meta != null)
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13 * scale,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: const Color(0xD9FFFFFF),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The white "Siguiente episodio" capsule: white fill, black 11px bold text.
class _NextEpisodeCapsule extends StatelessWidget {
  const _NextEpisodeCapsule({this.scale = 1});

  final double scale;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(10 * scale)),
      child: SizedBox(
        height: 20 * scale,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8 * scale),
          child: Center(
            widthFactor: 1,
            child: Text(
              t.kinoraHome.nextEpisode,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // Fixed 20 pt capsule: its label does not grow past 1.3x.
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11 * scale,
                fontWeight: FontWeight.w700,
                height: 1,
                color: Color(0xFF000000),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassBadge extends StatelessWidget {
  const _GlassBadge({required this.child, this.wide = false, this.scale = 1});
  final Widget child;
  final bool wide;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x73000000),
        borderRadius: const BorderRadius.all(Radius.circular(KRadii.capsule)),
        border: const Border.fromBorderSide(BorderSide(color: Color(0x4DFFFFFF), width: 0.8)),
      ),
      child: SizedBox(
        height: 20 * scale,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: wide ? 6 * scale : 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: 20 * scale),
            child: Center(widthFactor: 1, child: child),
          ),
        ),
      ),
    );
  }
}
