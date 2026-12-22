import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/download_models.dart';
import '../utils/platform_detector.dart';
import '../widgets/app_icon.dart';
import '../kinora/phone_layout.dart';
import '../kinora/tokens.dart';
import '../kinora/tv/tv_layout.dart';
import 'loading_indicator_box.dart';

/// Visual weight preset.
///
/// - [muted] blends the status color with the surrounding muted text color
///   (used in compact list contexts like episode rows where a saturated color
///   would fight the primary content).
/// - [saturated] uses the status color directly (used in tree view / expanded
///   contexts where the status is the primary signal).
enum DownloadStatusIconVariant { muted, saturated }

/// Renders a compact status indicator for a download: queued/paused/failed/etc.
/// When [status] is [DownloadStatus.downloading] and [progress] is non-null,
/// renders a dual-ring progress indicator instead of a static icon.
///
/// Returns `SizedBox.shrink()` for any status that shouldn't have a visible
/// indicator in the caller's context (e.g. partial).
class DownloadStatusIcon extends StatelessWidget {
  final DownloadStatus? status;
  final double size;
  final DownloadStatusIconVariant variant;

  /// Optional 0.0–1.0 progress for the downloading state's ring.
  /// If null while downloading, shows an indeterminate spinner.
  final double? progress;

  /// Color to blend with in [DownloadStatusIconVariant.muted]. Required when
  /// variant=muted (usually `tokens(context).textMuted`).
  final Color? mutedBase;

  /// Optional override for the primary color (e.g. used in downloading
  /// variant=muted to pick the theme's primary rather than a fixed blue).
  final Color? overrideColor;

  const DownloadStatusIcon({
    super.key,
    required this.status,
    this.size = 16,
    this.variant = DownloadStatusIconVariant.saturated,
    this.progress,
    this.mutedBase,
    this.overrideColor,
  });

  Color _tint(Color base) {
    if (variant == DownloadStatusIconVariant.saturated || mutedBase == null) return base;
    return Color.lerp(mutedBase, base, 0.3) ?? base;
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformDetector.isAppleTV()) return const SizedBox.shrink();
    final s = status;
    if (s == null) return const SizedBox.shrink();

    // Kinora has no accent colours: the states are told apart by their
    // shape, in white (live or done) and grey (waiting, stopped).
    if (kinoraPhoneLayout(context) || kinoraTvLayout(context)) return _neutral(s);

    switch (s) {
      case DownloadStatus.queued:
        return AppIcon(Symbols.schedule_rounded, fill: 1, size: size, color: _tint(Colors.orange));
      case DownloadStatus.downloading:
        // No progress value — render a static "downloading" icon (callers
        // without per-item progress, e.g. the download tree view).
        if (progress == null) {
          return AppIcon(Symbols.downloading_rounded, fill: 1, size: size, color: _tint(overrideColor ?? Colors.blue));
        }
        final primary = overrideColor ?? Theme.of(context).colorScheme.primary;
        final tinted = _tint(primary);
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: .center,
            children: [
              CircularProgressIndicator(
                value: 1.0,
                strokeWidth: size * 0.1,
                valueColor: AlwaysStoppedAnimation<Color>(tinted.withValues(alpha: 0.3)),
              ),
              CircularProgressIndicator(
                value: progress,
                strokeWidth: size * 0.1,
                valueColor: AlwaysStoppedAnimation<Color>(tinted),
              ),
            ],
          ),
        );
      case DownloadStatus.paused:
        return AppIcon(
          Symbols.pause_circle_outline_rounded,
          fill: 1,
          size: size,
          color: _tint(variant == DownloadStatusIconVariant.muted ? Colors.amber : Colors.grey),
        );
      case DownloadStatus.failed:
        return AppIcon(
          variant == DownloadStatusIconVariant.muted ? Symbols.error_outline_rounded : Symbols.error_rounded,
          fill: 1,
          size: size,
          color: _tint(Colors.red),
        );
      case DownloadStatus.cancelled:
        return AppIcon(Symbols.cancel_rounded, fill: 1, size: size, color: _tint(Colors.grey));
      case DownloadStatus.completed:
        return AppIcon(
          variant == DownloadStatusIconVariant.muted
              ? Symbols.file_download_done_rounded
              : Symbols.check_circle_rounded,
          fill: 1,
          size: size,
          color: _tint(Colors.green),
        );
      case DownloadStatus.partial:
        return AppIcon(Symbols.downloading_rounded, fill: 1, size: size, color: _tint(Colors.orange));
    }
  }
}

/// Kinora's neutral look of [build]: white for what is happening or done,
/// grey for what waits or stopped. Nothing is orange, blue, green or red.
extension on DownloadStatusIcon {
  Widget _neutral(DownloadStatus s) {
    const white = KColors.text;
    const grey = KColors.textSecondary;
    switch (s) {
      case DownloadStatus.queued:
        return AppIcon(Symbols.schedule_rounded, fill: 1, size: size, color: grey);
      case DownloadStatus.downloading:
        if (progress == null) {
          return AppIcon(Symbols.downloading_rounded, fill: 1, size: size, color: overrideColor ?? white);
        }
        final color = overrideColor ?? white;
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: 1.0,
                strokeWidth: size * 0.1,
                valueColor: AlwaysStoppedAnimation<Color>(color.withValues(alpha: 0.3)),
              ),
              CircularProgressIndicator(
                value: progress,
                strokeWidth: size * 0.1,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ],
          ),
        );
      case DownloadStatus.paused:
        return AppIcon(Symbols.pause_circle_outline_rounded, fill: 1, size: size, color: grey);
      case DownloadStatus.failed:
        return AppIcon(
          variant == DownloadStatusIconVariant.muted ? Symbols.error_outline_rounded : Symbols.error_rounded,
          fill: 1,
          size: size,
          color: grey,
        );
      case DownloadStatus.cancelled:
        return AppIcon(Symbols.cancel_rounded, fill: 1, size: size, color: grey);
      case DownloadStatus.completed:
        return AppIcon(
          variant == DownloadStatusIconVariant.muted
              ? Symbols.file_download_done_rounded
              : Symbols.check_circle_rounded,
          fill: 1,
          size: size,
          color: white,
        );
      case DownloadStatus.partial:
        return AppIcon(Symbols.downloading_rounded, fill: 1, size: size, color: grey);
    }
  }
}

/// Indeterminate spinner used while the download is being queued (pre-status).
/// Separate widget because it doesn't correspond to a [DownloadStatus] value.
class DownloadQueueingSpinner extends StatelessWidget {
  final double size;
  final Color? color;

  const DownloadQueueingSpinner({super.key, this.size = 12, this.color});

  @override
  Widget build(BuildContext context) {
    return LoadingIndicatorBox(size: size, color: color ?? KColors.text);
  }
}
