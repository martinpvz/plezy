import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_source_info.dart';
import '../../mpv/models.dart';
import '../../services/scrub_preview_source.dart';
import '../../utils/formatters.dart';
import '../../widgets/video_controls/helpers/eager_horizontal_drag_recognizer.dart';
import '../../widgets/video_controls/painters/buffer_range_painter.dart';
import '../../widgets/video_controls/widgets/timeline_slider.dart' show ScrubFrameView;
import '../motion.dart';

/// Kinora touch scrubber: elapsed · white 6 px track · −remaining.
///
/// Same contract as `TimelineSlider` (onSeek while dragging, onSeekEnd once,
/// onScrubStart/End bracketing, eager arena claim so the content-strip swipe
/// and long-press 2× cannot steal a scrub — #1302), drawn to the mockup:
/// * the knob is white and grows on a spring while the finger is down, and
///   the track thickens a little;
/// * while scrubbing, the thumbnail preview (when the server has one) or a
///   time capsule rides above the knob on a following spring.
class PlayerScrubber extends StatefulWidget {
  const PlayerScrubber({
    super.key,
    required this.position,
    required this.duration,
    this.bufferRanges = const [],
    this.chapters = const [],
    this.showChapterGaps = true,
    required this.onSeek,
    required this.onSeekEnd,
    this.onScrubStart,
    this.onScrubEnd,
    this.enabled = true,
    this.thumbnailDataBuilder,
  });

  final Duration position;
  final Duration duration;
  final List<BufferRange> bufferRanges;
  final List<MediaChapter> chapters;
  final bool showChapterGaps;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration> onSeekEnd;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;
  final bool enabled;
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  @override
  State<PlayerScrubber> createState() => _PlayerScrubberState();
}

class _PlayerScrubberState extends State<PlayerScrubber> with TickerProviderStateMixin {
  static const double _hitHeight = 30;
  static const double _track = 6;
  static const double _trackActive = 9;
  static const double _knob = 7;
  static const double _knobActive = 11;
  static const double _previewWidth = 176;
  static const double _maxTextScale = 1.3;
  static final SpringDescription _follow = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 240),
    bounce: 0.08,
  );

  /// 0 at rest, 1 while the finger is down (spring; may overshoot slightly).
  late final AnimationController _active = AnimationController.unbounded(vsync: this);

  /// Horizontal centre of the preview, in track pixels.
  late final AnimationController _previewX = AnimationController.unbounded(vsync: this);

  double? _dragValue;
  bool _scrubbing = false;

  // Kept after release so the preview fades out with its last frame.
  ScrubFrame? _previewFrame;
  Duration _previewTime = Duration.zero;
  double _trackWidth = 0;

  @override
  void didUpdateWidget(PlayerScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled && _scrubbing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleScrubEnd();
      });
    }
  }

  @override
  void dispose() {
    if (_scrubbing) widget.onScrubEnd?.call();
    _active.dispose();
    _previewX.dispose();
    super.dispose();
  }

  void _animate(AnimationController c, double target, SpringDescription spring) {
    if (KMotion.reduced(context)) {
      c.value = target;
    } else {
      KMotion.animateTo(c, target, spring: spring, velocity: c.velocity);
    }
  }

  void _handleScrubStart(DragStartDetails details) {
    if (widget.duration.inMilliseconds <= 0) return;
    _scrubbing = true;
    widget.onScrubStart?.call();
    _previewX.value = details.localPosition.dx.clamp(0.0, _trackWidth);
    _animate(_active, 1, KMotion.snappy);
    _applyScrub(details.localPosition.dx);
  }

  void _handleScrubUpdate(DragUpdateDetails details) {
    if (!_scrubbing) return;
    _applyScrub(details.localPosition.dx);
  }

  void _applyScrub(double dx) {
    final durationMs = widget.duration.inMilliseconds;
    if (durationMs <= 0 || _trackWidth <= 0) return;
    final fraction = (dx / _trackWidth).clamp(0.0, 1.0);
    final value = fraction * durationMs;
    _animate(_previewX, fraction * _trackWidth, _follow);
    _previewTime = Duration(milliseconds: value.round());
    _previewFrame = widget.thumbnailDataBuilder?.call(_previewTime);
    setState(() => _dragValue = value);
    widget.onSeek(Duration(milliseconds: value.round()));
  }

  void _handleScrubEnd() {
    if (!_scrubbing) return;
    _scrubbing = false;
    final value = _dragValue;
    _animate(_active, 0, KMotion.smooth);
    setState(() => _dragValue = null);
    try {
      if (value != null) widget.onSeekEnd(Duration(milliseconds: value.round()));
    } finally {
      widget.onScrubEnd?.call();
    }
  }

  void _semanticSeekBy(Duration delta) {
    final durationMs = widget.duration.inMilliseconds;
    if (durationMs <= 0) return;
    final base = _dragValue ?? widget.position.inMilliseconds.toDouble();
    final target = (base + delta.inMilliseconds).clamp(0.0, durationMs.toDouble());
    widget.onSeekEnd(Duration(milliseconds: target.round()));
  }

  static const TextStyle _timeStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: Color(0xCCFFFFFF),
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final max = durationMs > 0 ? durationMs.toDouble() : 0.0;
    final displayValue = max > 0
        ? (_dragValue ?? widget.position.inMilliseconds.toDouble()).clamp(0.0, max).toDouble()
        : 0.0;
    final displayPosition = Duration(milliseconds: displayValue.round());
    final remaining = widget.duration - displayPosition;
    final fraction = max > 0 ? displayValue / max : 0.0;

    // The time labels sit beside the track: cap their scale so a huge system
    // font cannot eat the whole row (and with it the preview's room).
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxTextScale,
      child: Row(
        children: [
          Text(formatDurationTimestamp(displayPosition), style: _timeStyle),
          const SizedBox(width: 12),
          Expanded(child: _buildTrack(fraction, displayValue, displayPosition, max)),
          const SizedBox(width: 12),
          Text('−${formatDurationTimestamp(remaining.isNegative ? Duration.zero : remaining)}', style: _timeStyle),
        ],
      ),
    );
  }

  Widget _buildTrack(double fraction, double displayValue, Duration displayPosition, double max) {
    final durationMs = max.round();
    return LayoutBuilder(
      builder: (context, constraints) {
        _trackWidth = constraints.maxWidth;
        final track = AnimatedBuilder(
          animation: _active,
          builder: (context, _) {
            final a = _active.value;
            return CustomPaint(
              painter: BufferRangePainter(
                ranges: widget.bufferRanges,
                duration: widget.duration,
                chapters: widget.showChapterGaps ? widget.chapters : const [],
                trackHeight: lerpDouble(_track, _trackActive, a.clamp(0.0, 1.0))!,
                trackColor: const Color(0x47FFFFFF),
              ),
              foregroundPainter: _FillKnobPainter(
                fraction: fraction,
                trackHeight: lerpDouble(_track, _trackActive, a.clamp(0.0, 1.0))!,
                knobRadius: lerpDouble(_knob, _knobActive, a)!,
              ),
              size: Size(constraints.maxWidth, _hitHeight),
            );
          },
        );

        return Semantics(
          label: t.videoControls.timelineSlider,
          slider: true,
          value: formatDurationTimestamp(displayPosition),
          increasedValue: formatDurationTimestamp(
            Duration(milliseconds: (displayValue + 10000).clamp(0.0, max).round()),
          ),
          decreasedValue: formatDurationTimestamp(
            Duration(milliseconds: (displayValue - 10000).clamp(0.0, max).round()),
          ),
          enabled: widget.enabled,
          onIncrease: widget.enabled && durationMs > 0 ? () => _semanticSeekBy(const Duration(seconds: 10)) : null,
          onDecrease: widget.enabled && durationMs > 0 ? () => _semanticSeekBy(const Duration(seconds: -10)) : null,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: widget.enabled
                ? <Type, GestureRecognizerFactory>{
                    EagerHorizontalDragGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<EagerHorizontalDragGestureRecognizer>(
                          () =>
                              EagerHorizontalDragGestureRecognizer(debugOwner: this)
                                ..dragStartBehavior = DragStartBehavior.down,
                          (instance) {
                            instance.onStart = _handleScrubStart;
                            instance.onUpdate = _handleScrubUpdate;
                            instance.onEnd = (_) => _handleScrubEnd();
                            instance.onCancel = _handleScrubEnd;
                          },
                        ),
                  }
                : const <Type, GestureRecognizerFactory>{},
            child: SizedBox(
              height: _hitHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: RepaintBoundary(child: track)),
                  // Permanent child so a scrub never changes the structure.
                  Positioned.fill(child: IgnorePointer(child: _buildPreview(constraints.maxWidth))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreview(double width) {
    return AnimatedBuilder(
      animation: Listenable.merge([_active, _previewX]),
      builder: (context, _) {
        final shown = _active.value.clamp(0.0, 1.0);
        if (shown <= 0.01) return const SizedBox.shrink();
        final frame = _previewFrame;
        final time = _previewTime;
        final hasFrame = frame != null;
        // Never wider than the track plus its 24 px overhang each side: a
        // narrow track (small screen, large text) would otherwise invert the
        // clamp range below and throw.
        final previewWidth = math.min(hasFrame ? _previewWidth : 72.0, math.max(0.0, width) + 48);
        final x = _previewX.value;
        final left = (x - previewWidth / 2).clamp(-24.0, math.max(-24.0, width - previewWidth + 24.0)).toDouble();

        final label = Text(
          formatDurationTimestamp(time),
          style: _timeStyle.copyWith(color: Colors.white, fontSize: 13),
        );
        final Widget body = hasFrame
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: previewWidth,
                    height: previewWidth / frame.aspectRatio,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                      border: Border.all(color: const Color(0x40FFFFFF)),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
                    ),
                    child: ScrubFrameView(frame: frame),
                  ),
                  const SizedBox(height: 6),
                  label,
                ],
              )
            : Container(
                width: previewWidth,
                height: 26,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xB3000000),
                  borderRadius: BorderRadius.all(Radius.circular(13)),
                ),
                child: label,
              );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: left,
              bottom: _hitHeight + 2,
              width: previewWidth,
              child: Opacity(
                opacity: shown,
                child: Transform.scale(
                  scale: 0.86 + 0.14 * _active.value,
                  alignment: Alignment.bottomCenter,
                  child: body,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FillKnobPainter extends CustomPainter {
  _FillKnobPainter({required this.fraction, required this.trackHeight, required this.knobRadius});

  final double fraction;
  final double trackHeight;
  final double knobRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final x = fraction.clamp(0.0, 1.0) * size.width;
    final fill = Paint()..color = Colors.white;
    if (x > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, cy - trackHeight / 2, x, trackHeight),
          Radius.circular(trackHeight / 2),
        ),
        fill,
      );
    }
    final shadow = Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawCircle(Offset(x, cy + 1), knobRadius, shadow);
    canvas.drawCircle(Offset(x, cy), knobRadius, fill);
  }

  @override
  bool shouldRepaint(_FillKnobPainter old) =>
      old.fraction != fraction || old.trackHeight != trackHeight || old.knobRadius != knobRadius;
}
