import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';

import '../../../media/media_source_info.dart';
import '../../../mpv/mpv.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/video_controls/widgets/timeline_slider.dart' show ScrubFrameView;
import '../../motion.dart';
import '../tv_glass.dart';
import '../tv_tokens.dart';

/// The TV player's progress bar: elapsed time, the bar and the time left on one line. The bar is cut where a scene
/// starts, grows while the D-pad is on it and, while a D-pad seek is pending, carries a picture of the target with its
/// time and scene.
///
/// The only part of the OSD that follows the position, in one [RepaintBoundary]. It repaints when the time or the bar
/// would look different and not on every tick: on a Fire TV any repaint redraws the whole window.
class KTvScrubber extends StatefulWidget {
  const KTvScrubber({
    super.key,
    required this.player,
    required this.focused,
    required this.preview,
    this.chapters = const [],
    this.cut = true,
    this.thumbnailDataBuilder,
  });

  final Player player;

  /// Whether the bar has the D-pad focus.
  final ValueListenable<bool> focused;

  /// The pending seek target while the D-pad is stepping; null otherwise.
  final ValueListenable<Duration?> preview;

  /// The scenes: the name in the preview and, with [cut], where the bar is cut.
  final List<MediaChapter> chapters;
  final bool cut;
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  static const double height = 40;
  static const double bubbleWidth = 420;

  @override
  State<KTvScrubber> createState() => _KTvScrubberState();
}

/// A position as the bar shows it: whole seconds, and half pixels of the bar.
typedef _Tick = ({int seconds, int step});

class _KTvScrubberState extends State<KTvScrubber> {
  static const _steps = 3200;

  /// From this length on, a second moves the bar five pixels or less: it moves with the seconds, one repaint for both.
  static const _long = Duration(minutes: 5);

  late Stream<_Tick> _ticks = _bind();

  Stream<_Tick> _bind() => widget.player.streams.position.map(_tick).distinct();

  _Tick _tick(Duration position) {
    final duration = widget.player.state.duration;
    final seconds = math.max(position.inSeconds, 0);
    final at = duration >= _long ? seconds * 1000 : position.inMilliseconds;
    final total = duration.inMilliseconds;
    return (seconds: seconds, step: total <= 0 ? 0 : (at * _steps ~/ total).clamp(0, _steps));
  }

  @override
  void didUpdateWidget(KTvScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) _ticks = _bind();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: StreamBuilder<Duration>(
        stream: widget.player.streams.duration,
        initialData: widget.player.state.duration,
        builder: (context, duration) => StreamBuilder<_Tick>(
          stream: _ticks,
          initialData: _tick(widget.player.state.position),
          builder: (context, tick) => ListenableBuilder(
            listenable: Listenable.merge([widget.preview, widget.focused]),
            builder: (context, _) => _line(context, duration.requireData, tick.requireData),
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, Duration duration, _Tick playing) {
    final pending = widget.preview.value;
    final focused = widget.focused.value;
    final target = pending == null ? null : _clamp(pending, duration);
    final tick = target == null ? playing : _tick(target);
    final total = duration.inSeconds;
    final elapsed = total > 0 ? math.min(tick.seconds, total) : tick.seconds;
    final longest = formatDurationTimestamp(duration);
    final fraction = tick.step / _steps;
    return SizedBox(
      height: KTvScrubber.height,
      child: Row(
        children: [
          _Time(formatDurationTimestamp(Duration(seconds: elapsed)), widest: longest),
          const SizedBox(width: 26),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: focused ? 1 : 0),
                        duration: KMotion.d(context, const Duration(milliseconds: 180)),
                        curve: Curves.easeOut,
                        builder: (context, grow, _) => CustomPaint(
                          painter: _BarPainter(fraction: fraction, grow: grow, cuts: _cuts(duration)),
                        ),
                      ),
                    ),
                    if (target != null && focused) _bubble(target, width, fraction),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 26),
          _Time('-${formatDurationTimestamp(Duration(seconds: math.max(total - elapsed, 0)))}', widest: '-$longest'),
        ],
      ),
    );
  }

  static Duration _clamp(Duration position, Duration duration) {
    if (position.isNegative) return Duration.zero;
    if (duration > Duration.zero && position > duration) return duration;
    return position;
  }

  List<double> _cuts(Duration duration) {
    final total = duration.inMilliseconds;
    if (total <= 0 || !widget.cut) return const [];
    return [
      for (final chapter in widget.chapters)
        if (chapter.startTimeOffset case final start? when start > 0 && start < total) start / total,
    ];
  }

  Widget _bubble(Duration target, double width, double fraction) {
    final builder = widget.thumbnailDataBuilder;
    final index = MediaChapter.indexAtPosition(target, widget.chapters);
    final scene = index == null ? null : widget.chapters[index].label;
    const half = KTvScrubber.bubbleWidth / 2;
    return Positioned(
      left: width <= half * 2 ? 0 : (width * fraction).clamp(half, width - half) - half,
      bottom: KTvScrubber.height + 14,
      width: KTvScrubber.bubbleWidth,
      child: builder == null
          ? _TimeBubble(time: formatDurationTimestamp(target), scene: scene)
          : _PictureBubble(frame: builder(target), time: formatDurationTimestamp(target), scene: scene),
    );
  }
}

/// A time that does not move the bar as its digits come and go: it is as wide as [widest].
class _Time extends StatelessWidget {
  const _Time(this.text, {required this.widest});

  final String text;
  final String widest;

  static const _style = TextStyle(
    fontFamily: 'Inter',
    fontSize: 26,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: Color(0xE6FFFFFF),
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: widest, style: DefaultTextStyle.of(context).style.merge(_style)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: width),
      child: Text(text, textAlign: text.startsWith('-') ? TextAlign.end : TextAlign.start, style: _style),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({required this.fraction, required this.grow, required this.cuts});

  final double fraction;

  /// 0 at rest, 1 with the D-pad on the bar.
  final double grow;
  final List<double> cuts;

  static const double _gap = 5;

  /// Scenes closer than this are drawn as one: the gaps would eat the bar.
  static const double _minPiece = 18;
  static const _track = Color(0x47FFFFFF);
  static const _played = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final height = lerpDouble(10, 16, grow)!;
    final top = (size.height - height) / 2;
    final x = size.width * fraction;
    final edges = [0.0];
    for (final cut in cuts) {
      final at = cut * size.width;
      if (at - edges.last >= _minPiece && size.width - at >= _minPiece) edges.add(at);
    }
    edges.add(size.width);

    final paint = Paint();
    final round = Radius.circular(height / 2);
    const square = Radius.circular(2.5);
    void piece(double from, double to, Radius left, Radius right, Color color) => canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        from,
        top,
        to,
        top + height,
        topLeft: left,
        bottomLeft: left,
        topRight: right,
        bottomRight: right,
      ),
      paint..color = color,
    );

    for (var i = 0; i < edges.length - 1; i++) {
      final first = i == 0;
      final last = i == edges.length - 2;
      final from = edges[i] + (first ? 0 : _gap / 2);
      final to = edges[i + 1] - (last ? 0 : _gap / 2);
      final left = first ? round : square;
      final right = last ? round : square;
      piece(from, to, left, right, _track);
      if (x > from) piece(from, math.min(x, to), left, x >= to ? right : square, _played);
    }

    final knob = Offset(x, size.height / 2);
    final radius = lerpDouble(11, 17, grow)!;
    canvas
      ..drawCircle(knob, radius + 3, paint..color = const Color(0x40000000))
      ..drawCircle(knob, radius, paint..color = _played);
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.fraction != fraction || old.grow != grow || !listEquals(old.cuts, cuts);
}

const _bubbleTime = TextStyle(
  fontFamily: 'Inter',
  fontSize: 30,
  fontWeight: FontWeight.w800,
  height: 1.2,
  color: Colors.white,
  fontFeatures: [FontFeature.tabularFigures()],
);
const _bubbleScene = TextStyle(
  fontFamily: 'Inter',
  fontSize: KTv.textSmall,
  fontWeight: FontWeight.w500,
  height: 1.3,
  color: Color(0xD9FFFFFF),
);

/// Where the seek is going, over the picture of that moment.
class _PictureBubble extends StatelessWidget {
  const _PictureBubble({required this.frame, required this.time, required this.scene});

  final ScrubFrame? frame;
  final String time;
  final String? scene;

  @override
  Widget build(BuildContext context) {
    final frame = this.frame;
    // The box takes the picture's own shape: a sheet's tile is stretched to it.
    final height = (KTvScrubber.bubbleWidth / (frame?.aspectRatio ?? 16 / 9)).clamp(170.0, 300.0);
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: Colors.white, width: 3),
      ),
      decoration: const BoxDecoration(color: Color(0xFF1C1C1E), borderRadius: BorderRadius.all(Radius.circular(20))),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (frame != null) ScrubFrameView(frame: frame),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 48, 20, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xD9000000)],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(time, style: _bubbleTime),
                  if (scene case final scene?)
                    Text(scene, maxLines: 1, overflow: TextOverflow.ellipsis, style: _bubbleScene),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The same without a picture: the server has none for this file.
class _TimeBubble extends StatelessWidget {
  const _TimeBubble({required this.time, required this.scene});

  final String time;
  final String? scene;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DecoratedBox(
        decoration: const KTvGlassDecoration(radius: 28),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(time, style: _bubbleTime),
              if (scene case final scene?)
                Text(scene, maxLines: 1, overflow: TextOverflow.ellipsis, style: _bubbleScene),
            ],
          ),
        ),
      ),
    );
  }
}
