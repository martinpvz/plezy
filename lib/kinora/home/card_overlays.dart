import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../services/settings_service.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/media_progress_bar.dart';
import '../tokens.dart';

/// Kinora phone version of `WatchedIndicator` for card artwork: a white
/// "glass" check / unwatched count in the corner and a white progress bar
/// floating above the bottom edge. Same settings gates as the original.
///
/// The glass is faked with a translucent dark fill and a hairline rim: real
/// backdrop sampling inside every card of a scrolling row would cost a
/// BackdropFilter per card per frame.
class KCardWatchOverlay extends StatelessWidget {
  const KCardWatchOverlay({super.key, required this.item, this.wide = false});

  final MediaItem item;

  /// Landscape (16:9) cards get a slightly wider progress inset.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instance;
    final showCount = settings.read(SettingsService.showUnwatchedCount);
    final showWatched = settings.read(SettingsService.showWatchedIndicators);
    final hasActiveProgress = item.hasActiveProgress;
    final unwatched = item.unwatchedCount;
    final inset = wide ? 10.0 : 7.0;

    return Stack(
      children: [
        if (showWatched && item.isWatched && !hasActiveProgress)
          const Positioned(
            top: 6,
            right: 6,
            child: _GlassBadge(
              child: AppIcon(Symbols.check_rounded, fill: 1, weight: 700, color: KColors.text, size: 13),
            ),
          ),
        if (showCount &&
            !item.isWatched &&
            (item.kind == MediaKind.show || item.kind == MediaKind.season) &&
            unwatched != null &&
            unwatched > 0)
          Positioned(
            top: 6,
            right: 6,
            child: _GlassBadge(
              wide: unwatched > 9,
              child: Text(
                '$unwatched',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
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
            child: MediaProgressBar(viewOffset: item.viewOffsetMs!, duration: item.durationMs!, minHeight: 4),
          ),
        if (item.isSeason && item.isPartiallyWatched)
          Positioned(
            left: inset,
            right: inset,
            bottom: inset,
            child: KProgressBar(value: item.leafWatchFraction ?? 0, height: 4),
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
  const KContinueCardOverlay({super.key, required this.item});

  final MediaItem item;

  /// An episode nobody has started: the next one from On Deck. It gets the
  /// "Siguiente episodio" capsule instead of a progress bar.
  static bool isNextEpisode(MediaItem item) {
    if (!item.isEpisode) return false;
    final offset = item.viewOffsetMs ?? 0;
    return offset <= 0;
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
    if (duration != null && duration > 0 && offset > 0 && offset < duration) {
      parts.add(t.discover.minutesLeft(minutes: ((duration - offset) / 60000).ceil().toString()));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final duration = item.durationMs;
    final offset = item.viewOffsetMs ?? 0;
    final progress = duration != null && duration > 0 && offset > 0 ? (offset / duration).clamp(0.0, 1.0) : null;
    final nextEpisode = isNextEpisode(item);
    final meta = nextEpisode ? nextEpisodeMetaFor(item) : metaFor(item);
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000), Color(0xB3000000)],
              stops: [0, 0.42, 0.72, 1],
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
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
                  letterSpacing: -0.2,
                  height: 1.2,
                  color: KColors.text,
                ),
              ),
              if (nextEpisode || progress != null || meta != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (nextEpisode) ...[const _NextEpisodeCapsule(), const SizedBox(width: 7)],
                    if (!nextEpisode && progress != null) ...[
                      SizedBox(width: 30, child: KProgressBar(value: progress < 0.06 ? 0.06 : progress)),
                      const SizedBox(width: 7),
                    ],
                    if (meta != null)
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: Color(0xD9FFFFFF),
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
  const _NextEpisodeCapsule();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFFFFFFFF), borderRadius: BorderRadius.all(Radius.circular(10))),
      child: SizedBox(
        height: 20,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            widthFactor: 1,
            child: Text(
              t.kinoraHome.nextEpisode,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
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
  const _GlassBadge({required this.child, this.wide = false});
  final Widget child;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x73000000),
        borderRadius: const BorderRadius.all(Radius.circular(KRadii.capsule)),
        border: const Border.fromBorderSide(BorderSide(color: Color(0x4DFFFFFF), width: 0.8)),
      ),
      child: SizedBox(
        height: 20,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: wide ? 6 : 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 20),
            child: Center(widthFactor: 1, child: child),
          ),
        ),
      ),
    );
  }
}
