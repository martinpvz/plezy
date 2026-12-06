import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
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
