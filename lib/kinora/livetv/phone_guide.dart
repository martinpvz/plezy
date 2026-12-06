import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../utils/formatters.dart';
import '../../widgets/optimized_media_image.dart';
import '../kinora.dart';
import 'guide_scroll.dart';

/// Geometry of the phone EPG (TV canvas): 110 px per 30 minutes, 64 px rows,
/// a 56 px sticky channel badge 20 px from the left edge.
class KGuideMetrics {
  KGuideMetrics._();
  static const double slotWidth = 110;
  static const int slotMinutes = 30;
  static const double rowHeight = 64;
  static const double headerHeight = 26;
  static const double badgeLeft = 20;
  static const double badgeSize = 56;

  /// Where the timeline's x = 0 sits inside a row.
  static const double origin = badgeLeft + badgeSize + 10;
  static const double trailing = 20;

  static const double pxPerSecond = slotWidth / (slotMinutes * 60);

  static double contentWidth(int windowSeconds) => origin + windowSeconds * pxPerSecond + trailing;
}

/// Inputs every guide row shares; one instance per guide build.
class KGuideRowContext {
  const KGuideRowContext({
    required this.scroll,
    required this.now,
    required this.startEpoch,
    required this.endEpoch,
    required this.isRecording,
    required this.onProgramTap,
    required this.onChannelTap,
    required this.onChannelLongPress,
    required this.isFavorite,
    required this.clientFor,
  });

  final KGuideScrollController scroll;

  /// Current time in epoch seconds, ticking once a minute.
  final ValueListenable<int> now;
  final int startEpoch;
  final int endEpoch;
  final bool Function(LiveTvProgram program) isRecording;
  final void Function(LiveTvChannel channel, LiveTvProgram program) onProgramTap;
  final void Function(LiveTvChannel channel) onChannelTap;
  final void Function(LiveTvChannel channel)? onChannelLongPress;
  final bool Function(LiveTvChannel channel) isFavorite;
  final MediaServerClient? Function(LiveTvChannel channel) clientFor;

  double xForEpoch(int epoch) => (epoch - startEpoch) * KGuideMetrics.pxPerSecond;
}

/// Time labels row ("Ahora", 20:30, 21:00 …) with the head of the now line.
class KGuideHeaderRow extends StatelessWidget {
  const KGuideHeaderRow({super.key, required this.ctx});
  final KGuideRowContext ctx;

  @override
  Widget build(BuildContext context) {
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final slots = ((ctx.endEpoch - ctx.startEpoch) / (KGuideMetrics.slotMinutes * 60)).ceil();
    const style = TextStyle(
      fontFamily: 'Inter',
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: KColors.textTertiary,
    );
    final labels = <Widget>[
      for (var i = 0; i < slots; i++)
        Text(
          i == 0
              ? t.liveTv.now
              : formatClockTime(
                  DateTime.fromMillisecondsSinceEpoch((ctx.startEpoch + i * KGuideMetrics.slotMinutes * 60) * 1000),
                  is24Hour: is24h,
                ),
          style: style,
          maxLines: 1,
        ),
    ];
    return KGuideDragRegion(
      controller: ctx.scroll,
      child: SizedBox(
        height: KGuideMetrics.headerHeight,
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Flow(clipBehavior: Clip.hardEdge, delegate: _HeaderFlowDelegate(ctx.scroll), children: labels),
              IgnorePointer(
                child: CustomPaint(painter: _NowLinePainter(ctx: ctx, head: true)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderFlowDelegate extends FlowDelegate {
  _HeaderFlowDelegate(this.scroll) : super(repaint: scroll);
  final KGuideScrollController scroll;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.loose(Size(KGuideMetrics.slotWidth, constraints.maxHeight));

  @override
  void paintChildren(FlowPaintingContext context) {
    final width = context.size.width;
    for (var i = 0; i < context.childCount; i++) {
      final x = KGuideMetrics.origin + i * KGuideMetrics.slotWidth - scroll.value;
      if (x > width || x + KGuideMetrics.slotWidth < 0) continue;
      context.paintChild(i, transform: Matrix4.translationValues(x, 2, 0));
    }
  }

  @override
  bool shouldRepaint(_HeaderFlowDelegate old) => old.scroll != scroll;
}

/// One channel row: the sticky badge plus the program cells under it.
class KGuideChannelRow extends StatelessWidget {
  const KGuideChannelRow({super.key, required this.ctx, required this.channel, required this.programs});

  final KGuideRowContext ctx;
  final LiveTvChannel channel;
  final List<LiveTvProgram> programs;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: KGuideMetrics.rowHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            KGuideDragRegion(
              controller: ctx.scroll,
              child: ValueListenableBuilder<int>(
                valueListenable: ctx.scroll.chunk,
                builder: (context, chunk, _) => _buildCells(context, chunk),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(painter: _NowLinePainter(ctx: ctx, head: false)),
            ),
            Positioned(
              left: KGuideMetrics.badgeLeft,
              top: (KGuideMetrics.rowHeight - KGuideMetrics.badgeSize) / 2,
              width: KGuideMetrics.badgeSize,
              height: KGuideMetrics.badgeSize,
              child: KChannelBadge(
                channel: channel,
                client: ctx.clientFor(channel),
                isFavorite: ctx.isFavorite(channel),
                onTap: () => ctx.onChannelTap(channel),
                onLongPress: ctx.onChannelLongPress == null ? null : () => ctx.onChannelLongPress!(channel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds only the cells around the viewport for this [chunk].
  Widget _buildCells(BuildContext context, int chunk) {
    final viewport = ctx.scroll.viewport > 0 ? ctx.scroll.viewport : MediaQuery.sizeOf(context).width;
    final windowStart = (chunk - 1) * KGuideScrollController.chunkWidth - KGuideMetrics.origin;
    final windowEnd = (chunk + 2) * KGuideScrollController.chunkWidth + viewport;

    final lefts = <double>[];
    final widths = <double>[];
    final cells = <Widget>[];
    if (programs.isEmpty) {
      lefts.add(0);
      widths.add((ctx.endEpoch - ctx.startEpoch) * KGuideMetrics.pxPerSecond - 4);
      cells.add(_EmptyCell(label: t.liveTv.noPrograms));
    }
    for (final program in programs) {
      final begins = (program.beginsAt ?? ctx.startEpoch).clamp(ctx.startEpoch, ctx.endEpoch);
      final ends = (program.endsAt ?? ctx.endEpoch).clamp(ctx.startEpoch, ctx.endEpoch);
      if (ends <= begins) continue;
      final left = ctx.xForEpoch(begins);
      final width = (ends - begins) * KGuideMetrics.pxPerSecond - 4;
      if (width < 4 || left + width < windowStart || left > windowEnd) continue;
      lefts.add(left);
      widths.add(width);
      cells.add(
        _ProgramCell(
          key: ObjectKey(program),
          program: program,
          now: ctx.now,
          recording: ctx.isRecording(program),
          onTap: () => ctx.onProgramTap(channel, program),
        ),
      );
    }
    return Flow(
      clipBehavior: Clip.hardEdge,
      delegate: _CellsFlowDelegate(scroll: ctx.scroll, lefts: lefts, widths: widths),
      children: cells,
    );
  }
}

class _CellsFlowDelegate extends FlowDelegate {
  _CellsFlowDelegate({required this.scroll, required this.lefts, required this.widths}) : super(repaint: scroll);
  final KGuideScrollController scroll;
  final List<double> lefts;
  final List<double> widths;

  static const double _inset = 4;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size(widths[i], constraints.maxHeight - _inset * 2));

  @override
  void paintChildren(FlowPaintingContext context) {
    final width = context.size.width;
    for (var i = 0; i < context.childCount; i++) {
      final x = KGuideMetrics.origin + lefts[i] - scroll.value;
      if (x > width || x + widths[i] < 0) continue;
      context.paintChild(i, transform: Matrix4.translationValues(x, _inset, 0));
    }
  }

  @override
  bool shouldRelayout(_CellsFlowDelegate old) => old.widths != widths;

  @override
  bool shouldRepaint(_CellsFlowDelegate old) => old.scroll != scroll || old.lefts != lefts;
}

/// The white "now" line (canvas: 2 px white with a soft glow, a dot on top).
class _NowLinePainter extends CustomPainter {
  _NowLinePainter({required this.ctx, required this.head}) : super(repaint: Listenable.merge([ctx.scroll, ctx.now]));
  final KGuideRowContext ctx;
  final bool head;

  static final Paint _line = Paint()..color = KColors.text;
  static final Paint _glow = Paint()..color = const Color(0x33FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final x = KGuideMetrics.origin + ctx.xForEpoch(ctx.now.value) - ctx.scroll.value;
    if (x < KGuideMetrics.origin - 1 || x > size.width) return;
    final top = head ? size.height - 4 : 0.0;
    canvas.drawRect(Rect.fromLTRB(x - 3, top, x + 3, size.height), _glow);
    canvas.drawRRect(RRect.fromLTRBR(x - 1, top, x + 1, size.height, const Radius.circular(1)), _line);
    if (head) canvas.drawCircle(Offset(x, top), 4, _line);
  }

  @override
  bool shouldRepaint(_NowLinePainter old) => old.ctx != ctx || old.head != head;
}

class _ProgramCell extends StatelessWidget {
  const _ProgramCell({
    super.key,
    required this.program,
    required this.now,
    required this.recording,
    required this.onTap,
  });

  final LiveTvProgram program;
  final ValueListenable<int> now;
  final bool recording;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final start = program.startTime;
    final end = program.endTime;
    final time = start == null
        ? ''
        : end == null
        ? formatClockTime(start, is24Hour: is24h)
        : '${formatClockTime(start, is24Hour: is24h)} – ${formatClockTime(end, is24Hour: is24h)}';
    final title = program.grandparentTitle ?? program.title;

    return Semantics(
      button: true,
      label: [title, if (time.isNotEmpty) time, if (recording) t.liveTv.recordingScheduled].join(', '),
      excludeSemantics: true,
      child: Pressable(
        pressedScale: 0.97,
        onTap: onTap,
        onLongPress: onTap,
        child: ValueListenableBuilder<int>(
          valueListenable: now,
          builder: (context, nowEpoch, child) {
            final begins = program.beginsAt, ends = program.endsAt;
            final live = begins != null && ends != null && begins <= nowEpoch && nowEpoch < ends;
            final past = ends != null && ends <= nowEpoch;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: live ? const Color(0x24FFFFFF) : const Color(0xFF1C1C1E),
                borderRadius: const BorderRadius.all(Radius.circular(10)),
                border: const Border.fromBorderSide(BorderSide(color: Color(0x0FFFFFFF))),
              ),
              child: Opacity(opacity: past ? 0.5 : 1, child: child),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (recording) ...[
                      const DecoratedBox(
                        decoration: BoxDecoration(color: KColors.live, shape: BoxShape.circle),
                        child: SizedBox.square(dimension: 7),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: KColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  time,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: Color(0x80FFFFFF)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyCell extends StatelessWidget {
  const _EmptyCell({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0x80111113), borderRadius: BorderRadius.all(Radius.circular(10))),
      child: Align(
        alignment: const Alignment(-0.85, 0),
        child: Text(label, style: KText.caption, maxLines: 1),
      ),
    );
  }
}

/// Dark gradients for channel badges (TV canvas `.chb`), picked by channel.
const List<(Color, Color)> _badgePalette = [
  (Color(0xFF1E6B52), Color(0xFF0E3B2E)),
  (Color(0xFF2E5BBA), Color(0xFF17305F)),
  (Color(0xFF7A2E2E), Color(0xFF3D1414)),
  (Color(0xFF6B3FA0), Color(0xFF321B50)),
  (Color(0xFFB8742A), Color(0xFF5E3A12)),
  (Color(0xFF3B2A72), Color(0xFF1A1236)),
];

(Color, Color) kChannelColors(LiveTvChannel channel) {
  var hash = 0;
  for (final unit in channel.key.codeUnits) {
    hash = (hash * 31 + unit) & 0x3fffffff;
  }
  return _badgePalette[hash % _badgePalette.length];
}

/// Short text mark for a channel without a logo.
String kChannelMark(LiveTvChannel channel) {
  final source = (channel.callSign?.trim().isNotEmpty ?? false) ? channel.callSign!.trim() : channel.displayName;
  return source.length <= 6 ? source.toUpperCase() : source.substring(0, 6).toUpperCase();
}

/// Sticky channel badge: logo (or call sign) and number on the channel's
/// colour. Tap tunes; long-press toggles the favourite.
class KChannelBadge extends StatelessWidget {
  const KChannelBadge({
    super.key,
    required this.channel,
    required this.client,
    required this.isFavorite,
    required this.onTap,
    this.onLongPress,
    this.size = KGuideMetrics.badgeSize,
  });

  final LiveTvChannel channel;
  final MediaServerClient? client;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (light, dark) = kChannelColors(channel);
    final thumb = channel.thumb;
    final number = channel.number;
    return Semantics(
      button: true,
      label: [channel.displayName, if (number != null) t.liveTv.channelNumber(number: number)].join(', '),
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onLongPress!();
              },
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: const Alignment(-0.5, -1),
              end: const Alignment(0.5, 1),
              colors: [light, dark],
            ),
            borderRadius: BorderRadius.circular(size / 4),
            border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Center(
                          child: thumb != null && client != null
                              ? OptimizedMediaImage.thumb(
                                  client: client,
                                  imagePath: thumb,
                                  width: size - 12,
                                  height: size * 0.5,
                                  fit: BoxFit.contain,
                                  fadeInDuration: KMotion.d(context, KMotion.normal),
                                  errorWidget: (_, _, _) => _Mark(text: kChannelMark(channel)),
                                )
                              : _Mark(text: kChannelMark(channel)),
                        ),
                      ),
                      if (number != null)
                        Text(
                          number,
                          maxLines: 1,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: KColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (isFavorite)
                const Positioned(
                  top: 3,
                  right: 3,
                  child: Icon(Symbols.star_rounded, fill: 1, size: 11, color: KColors.text),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: KColors.text,
        ),
      ),
    );
  }
}
