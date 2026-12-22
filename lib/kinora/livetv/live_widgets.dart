import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/app_locale_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import '../kinora.dart';
import '../phone_layout.dart';
import '../home/home_hero.dart' show kKinoraTabletHeroInset, kKinoraTabletHeroContentWidth;
import 'live_clock.dart';
import 'live_schedule.dart';
import 'phone_guide.dart';

/// Red "EN VIVO" label (KColors.live is the only red in the UI).
class KLiveBadge extends StatelessWidget {
  const KLiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: const BoxDecoration(color: KColors.live, borderRadius: BorderRadius.all(Radius.circular(6))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(color: KColors.text, shape: BoxShape.circle),
            child: SizedBox.square(dimension: 6),
          ),
          const SizedBox(width: 5),
          Text(
            t.liveTv.live,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.44,
              color: KColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

/// Section title with the Apple TV chevron; the whole title is tappable when
/// [onTap] is set.
class KSectionHeader extends StatelessWidget {
  const KSectionHeader({super.key, required this.title, this.onTap, this.trailing, this.subtitle});
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    Widget heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(title, style: KText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 3),
          const Icon(Symbols.chevron_right_rounded, size: 22, weight: 700, color: KColors.textTertiary),
        ],
      ],
    );
    if (onTap != null) {
      heading = Semantics(
        button: true,
        child: Pressable(onTap: onTap, child: heading),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.screenH, 0, KSpace.screenH, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: heading),
              ),
              ?trailing,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!, style: KText.callout.copyWith(fontSize: 15, color: KColors.textTertiary)),
            ),
        ],
      ),
    );
  }
}

/// Thin white progress bar on a translucent track.
class KProgressBar extends StatelessWidget {
  const KProgressBar({super.key, required this.value, this.width, this.height = 4});
  final double value;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0x4DFFFFFF), borderRadius: BorderRadius.circular(height / 2)),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(color: KColors.progressFill, borderRadius: BorderRadius.circular(height / 2)),
            ),
          ),
        ),
      ),
    );
  }
}

double _progressAt(LiveTvProgram program, int nowEpoch) {
  final begins = program.beginsAt, ends = program.endsAt;
  if (begins == null || ends == null || ends <= begins) return 0;
  return ((nowEpoch - begins) / (ends - begins)).clamp(0.0, 1.0);
}

String _channelLabel(LiveTvChannel channel) {
  final number = channel.number;
  final name = channel.displayName;
  return number == null || number.isEmpty ? name : '$name · $number';
}

/// Image path for a program, falling back to its channel's artwork.
String? kProgramImage(LiveTvProgram program, LiveTvChannel? channel) =>
    program.art ?? program.thumb ?? channel?.art ?? channel?.thumb;

/// Live TV hero height. Phones: `min(560, h * 0.66)`, untouched. Tablet
/// landscape never goes below 440 so the scaled text block clears the header.
double kinoraLiveHeroHeightFor(BuildContext context) {
  final h = MediaQuery.sizeOf(context).height;
  final base = math.min(560.0, h * 0.66);
  return kinoraTabletLandscape(context) ? base.clamp(440.0, 560.0) : base;
}

/// Live hero at the top of the page: what is on now on the featured channel.
class KLiveHero extends StatelessWidget {
  const KLiveHero({
    super.key,
    required this.channel,
    required this.program,
    required this.client,
    required this.now,
    required this.height,
    required this.onWatch,
    this.onDetails,
    this.onRecord,
    this.recording = false,
  });

  final LiveTvChannel channel;
  final LiveTvProgram program;
  final MediaServerClient? client;
  final ValueListenable<int> now;
  final double height;
  final VoidCallback onWatch;
  final VoidCallback? onDetails;
  final VoidCallback? onRecord;
  final bool recording;

  String? _subtitle() {
    if (program.grandparentTitle != null) {
      final se = program.parentIndex != null && program.index != null
          ? '${seasonEpisodeCode(program.parentIndex!, program.index!)} · '
          : '';
      return '$se${program.title}';
    }
    return program.year?.toString();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final image = kProgramImage(program, channel);
    final subtitle = _subtitle();
    final start = program.startTime, end = program.endTime;
    // Tablets: the Home hero's language. Landscape is left-aligned at the
    // Home inset; text, pill and progress bar scale by cardScale. Phones: k is 1.
    final k = kinoraTablet(context) ? KTablet.cardScale : 1.0;
    final startAligned = kinoraTabletLandscape(context);
    final textAlign = startAligned ? TextAlign.start : TextAlign.center;

    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: KColors.surface),
          if (image != null && client != null)
            OptimizedMediaImage(
              client: client,
              imagePath: image,
              width: width,
              height: height,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.4),
              imageType: ImageType.art,
              fadeInDuration: KMotion.d(context, KMotion.normal),
            ),
          const Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x80000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: height * 0.62,
              width: double.infinity,
              child: const ProgressiveBlur(maxBlur: 22, tint: Color(0xC7000000)),
            ),
          ),
          PositionedDirectional(
            start: startAligned ? kKinoraTabletHeroInset : KSpace.screenH,
            end: KSpace.screenH,
            bottom: 26,
            child: Align(
              alignment: startAligned ? AlignmentDirectional.bottomStart : Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: startAligned ? kKinoraTabletHeroContentWidth : double.infinity),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: startAligned ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const KLiveBadge(),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0x66000000),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: const Color(0x4DFFFFFF)),
                            ),
                            child: Text(
                              _channelLabel(channel),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13 * k,
                                fontWeight: FontWeight.w600,
                                color: KColors.text,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12 * k),
                    Semantics(
                      header: true,
                      child: Text(
                        program.grandparentTitle ?? program.title,
                        maxLines: 2,
                        textAlign: textAlign,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 36 * k,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8 * k,
                          height: 1.05,
                          color: KColors.text,
                          shadows: const [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
                        ),
                      ),
                    ),
                    if (subtitle != null) ...[
                      SizedBox(height: 6 * k),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: textAlign,
                        style: TextStyle(fontFamily: 'Inter', fontSize: 15 * k, color: const Color(0xE0FFFFFF)),
                      ),
                    ],
                    if (start != null && end != null) ...[
                      SizedBox(height: 14 * k),
                      SizedBox(
                        width: 260 * k,
                        child: Row(
                          children: [
                            Text(formatClockTime(start, is24Hour: is24h), style: _timeStyle),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ValueListenableBuilder<int>(
                                valueListenable: now,
                                builder: (context, nowEpoch, _) => KProgressBar(value: _progressAt(program, nowEpoch)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(formatClockTime(end, is24Hour: is24h), style: _timeStyle),
                          ],
                        ),
                      ),
                    ],
                    SizedBox(height: 16 * k),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          button: true,
                          child: Pressable(
                            onTap: onWatch,
                            onLongPress: onDetails,
                            child: Container(
                              height: 46 * k,
                              padding: EdgeInsets.symmetric(horizontal: 28 * k),
                              decoration: BoxDecoration(
                                color: const Color(0xF5FFFFFF),
                                borderRadius: BorderRadius.circular(23 * k),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Symbols.play_arrow_rounded,
                                    fill: 1,
                                    size: 22 * k,
                                    color: const Color(0xFF000000),
                                  ),
                                  SizedBox(width: 6 * k),
                                  Text(
                                    t.liveTv.watchLive,
                                    style: KText.button.copyWith(fontSize: 17 * k, color: const Color(0xFF000000)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (onRecord != null) ...[
                          SizedBox(width: 12 * k),
                          Semantics(
                            button: true,
                            label: recording ? t.liveTv.manageRecording : t.liveTv.record,
                            child: Pressable(
                              onTap: onRecord,
                              child: GlassCircle(
                                size: 46 * k,
                                child: _RecordGlyph(active: recording),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const TextStyle _timeStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontFeatures: [FontFeature.tabularFigures()],
    color: Color(0xBFFFFFFF),
  );
}

class _RecordGlyph extends StatelessWidget {
  const _RecordGlyph({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: KColors.text, width: 2),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 8.4,
        height: 8.4,
        decoration: BoxDecoration(shape: BoxShape.circle, color: active ? KColors.live : KColors.text),
      ),
    );
  }
}

/// Translucent dark label used on artwork inside scrolling lists (glass is
/// reserved for floating pieces, so no backdrop blur here).
class _ArtLabel extends StatelessWidget {
  const _ArtLabel({required this.child, this.radius = 8});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0x8C1C1C1E),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: KColors.glassBorder),
      ),
      child: child,
    );
  }
}

/// "En vivo ahora" card: current program art, channel tag, title and a white
/// progress bar of the program.
class KLiveNowCard extends StatelessWidget {
  const KLiveNowCard({
    super.key,
    required this.channel,
    required this.program,
    required this.client,
    required this.now,
    required this.onTap,
    required this.onMore,
  });

  static const double width = 250;
  static const double height = 172;

  /// Card size: phone-sized on phones, [KTablet.cardScale] larger on tablets.
  static double widthOf(BuildContext context) => kinoraTablet(context) ? width * KTablet.cardScale : width;
  static double heightOf(BuildContext context) => kinoraTablet(context) ? height * KTablet.cardScale : height;

  final LiveTvChannel channel;
  final LiveTvProgram program;
  final MediaServerClient? client;
  final ValueListenable<int> now;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final image = program.thumb ?? program.art ?? channel.art ?? channel.thumb;
    final (light, dark) = kChannelColors(channel);
    final title = program.grandparentTitle ?? program.title;
    final width = widthOf(context), height = heightOf(context);
    return Semantics(
      button: true,
      label: '${_channelLabel(channel)}, $title',
      child: Pressable(
        onTap: onTap,
        onLongPress: onMore,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [light, dark],
                    ),
                  ),
                ),
                if (image != null && client != null)
                  OptimizedMediaImage(
                    client: client,
                    imagePath: image,
                    width: width,
                    height: height,
                    fit: BoxFit.cover,
                    imageType: ImageType.thumb,
                    fadeInDuration: KMotion.d(context, KMotion.normal),
                  ),
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: 0.6,
                    widthFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xA6000000)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  right: 60,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _ArtLabel(
                      child: SizedBox(
                        height: 24,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const DecoratedBox(
                              decoration: BoxDecoration(color: KColors.live, shape: BoxShape.circle),
                              child: SizedBox.square(dimension: 6),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _channelLabel(channel).toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: KColors.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 4,
                  bottom: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: KColors.text,
                          ),
                        ),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: now,
                        builder: (context, nowEpoch, _) {
                          final ends = program.endsAt;
                          final begins = program.beginsAt;
                          final String left;
                          if (begins != null && begins > nowEpoch) {
                            left = t.liveTv.startsAt(
                              time: formatClockTime(
                                program.startTime!,
                                is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
                              ),
                            );
                          } else if (ends != null) {
                            left = formatTimeLeft(Duration(minutes: ((ends - nowEpoch) / 60).ceil().clamp(0, 9999)));
                          } else {
                            left = '';
                          }
                          return Row(
                            children: [
                              if (begins != null && ends != null) ...[
                                KProgressBar(value: _progressAt(program, nowEpoch), width: 40),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Text(
                                  left,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: Color(0xC7FFFFFF)),
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: MaterialLocalizations.of(context).moreButtonTooltip,
                                child: Pressable(
                                  onTap: onMore,
                                  child: const SizedBox(
                                    width: 40,
                                    height: 30,
                                    child: Icon(Symbols.more_horiz_rounded, size: 22, color: KColors.text),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                      border: Border.fromBorderSide(BorderSide(color: Color(0x24FFFFFF))),
                    ),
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

/// Category chip: white capsule when selected, glass otherwise.
class KCategoryChip extends StatelessWidget {
  const KCategoryChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFF000000) : KColors.text;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 17, fill: selected ? 1 : 0, color: color), const SizedBox(width: 6)],
        Text(
          label,
          maxLines: 1,
          style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedSwitcher(
          duration: KMotion.d(context, KMotion.fast),
          child: selected
              ? DecoratedBox(
                  key: const ValueKey(true),
                  decoration: BoxDecoration(color: KColors.text, borderRadius: BorderRadius.circular(17)),
                  child: SizedBox(
                    height: 34,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      child: Center(widthFactor: 1, child: content),
                    ),
                  ),
                )
              : GlassCapsule(
                  key: const ValueKey(false),
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// "Tus grabaciones" card for a scheduled or in-progress DVR grab.
class KRecordingCard extends StatelessWidget {
  const KRecordingCard({super.key, required this.grab, required this.onTap});

  static const double width = 200;
  static const double imageHeight = 114;

  static double widthOf(BuildContext context) => kinoraTablet(context) ? width * KTablet.cardScale : width;
  static double imageHeightOf(BuildContext context) =>
      kinoraTablet(context) ? imageHeight * KTablet.cardScale : imageHeight;

  final KScheduledGrab grab;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final program = grab.op.program;
    final title = program == null
        ? (grab.op.metadata?['title'] as String? ?? t.liveTv.unknownProgram)
        : (program.grandparentTitle ?? program.title);
    final status = grab.op.status?.toLowerCase();
    final inProgress = status == 'recording' || status == 'grabbing';
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final start = program?.startTime;
    final meta = inProgress
        ? t.liveTv.recordingInProgress
        : start == null
        ? ''
        : _dayTime(start, is24h);
    final duration = program == null || program.durationMinutes <= 0
        ? null
        : formatDurationTextual(program.durationMinutes * 60000);
    final image = program?.thumb ?? program?.art;
    final width = widthOf(context), imageHeight = imageHeightOf(context);

    return Semantics(
      button: true,
      label: [title, meta].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(KRadii.card),
                child: SizedBox(
                  width: width,
                  height: imageHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: KColors.surface),
                      if (image != null)
                        OptimizedMediaImage(
                          client: grab.client,
                          imagePath: image,
                          width: width,
                          height: imageHeight,
                          fit: BoxFit.cover,
                          imageType: ImageType.thumb,
                          fadeInDuration: KMotion.d(context, KMotion.normal),
                        )
                      else
                        const Center(
                          child: Icon(Symbols.radio_button_checked_rounded, size: 32, color: KColors.textTertiary),
                        ),
                      if (inProgress) const Positioned(top: 8, left: 8, child: KLiveBadge()),
                      if (duration != null)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: _ArtLabel(
                            radius: 7,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                duration,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: KColors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.all(Radius.circular(KRadii.card)),
                            border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: KColors.text,
                ),
              ),
              if (meta.isNotEmpty)
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: KColors.textTertiary),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _dayTime(DateTime start, bool is24h) {
    final now = kLiveNow();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(start.year, start.month, start.day);
    final diff = day.difference(today).inDays;
    final time = formatClockTime(start, is24Hour: is24h);
    if (diff == 0) return t.liveTv.dayAtTime(day: t.liveTv.today, time: time);
    if (diff == 1) return t.liveTv.dayAtTime(day: t.liveTv.tomorrow, time: time);
    return t.liveTv.dayAtTime(
      day: DateFormat.EEEE(LocaleSettings.currentLocale.intlLocaleName).format(start),
      time: time,
    );
  }
}
