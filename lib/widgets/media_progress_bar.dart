import 'package:flutter/material.dart';

import '../kinora/tokens.dart';
import '../utils/platform_detector.dart';

/// Reusable media progress bar widget for displaying watch progress
///
/// Shows a linear progress indicator based on viewOffset and duration.
/// Kinora: on touch devices and desktop the bar is a white, fully rounded
/// capsule on a translucent white track (the design's only progress colour);
/// TV keeps the theme-coloured indicator. Explicit colours always win.
class MediaProgressBar extends StatelessWidget {
  final int viewOffset; // Progress position in milliseconds
  final int duration; // Total duration in milliseconds
  final Color? backgroundColor;
  final Color? valueColor;
  final double? minHeight;

  const MediaProgressBar({
    super.key,
    required this.viewOffset,
    required this.duration,
    this.backgroundColor,
    this.valueColor,
    this.minHeight,
  });

  @override
  Widget build(BuildContext context) {
    final progress = duration > 0 ? viewOffset / duration : 0.0;

    if (!PlatformDetector.isTV()) {
      return KProgressBar(
        value: progress,
        height: minHeight ?? 4,
        trackColor: backgroundColor ?? KColors.progressTrack,
        fillColor: valueColor ?? KColors.progressFill,
      );
    }

    return LinearProgressIndicator(
      value: progress.clamp(0.0, 1.0),
      backgroundColor: backgroundColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
      valueColor: AlwaysStoppedAnimation<Color>(valueColor ?? Theme.of(context).colorScheme.primary),
      minHeight: minHeight ?? 4,
    );
  }
}

/// Kinora capsule progress bar: white fill on a translucent white track,
/// both fully rounded. Painted in one pass (no indicator machinery).
class KProgressBar extends StatelessWidget {
  const KProgressBar({
    super.key,
    required this.value,
    this.height = 4,
    this.trackColor = KColors.progressTrack,
    this.fillColor = KColors.progressFill,
  });

  final double value;
  final double height;
  final Color trackColor;
  final Color fillColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _CapsuleProgressPainter(value.clamp(0.0, 1.0), trackColor, fillColor)),
    );
  }
}

class _CapsuleProgressPainter extends CustomPainter {
  _CapsuleProgressPainter(this.value, this.track, this.fill);
  final double value;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, radius), Paint()..color = track);
    if (value <= 0) return;
    // Never thinner than a dot, so a just-started item still shows progress.
    final width = (size.width * value).clamp(size.height, size.width);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & Size(width, size.height), radius), Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_CapsuleProgressPainter old) => old.value != value || old.track != track || old.fill != fill;
}
