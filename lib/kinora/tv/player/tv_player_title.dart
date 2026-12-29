import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../models/transcode_quality_preset.dart';
import '../../../mpv/mpv.dart';
import '../../../utils/formatters.dart';
import '../../../utils/provider_extensions.dart';
import '../../player/quality_label.dart';
import '../detail/tv_detail_parts.dart' show KTvOutlineBadge, kTvQualityBadges;
import '../home/tv_home_info.dart';
import '../home/tv_title_block.dart';
import '../tv_tokens.dart';

/// What is playing, at the bottom left of the player: the show's or the film's logo (its name without one), then the
/// episode or the year and the quality really playing.
class KTvPlayerTitle extends StatelessWidget {
  const KTvPlayerTitle({
    super.key,
    required this.item,
    this.versionIndex = 0,
    this.convertedTo,
    this.logoWidth = 440,
    this.logoHeight = 100,
    this.fontSize = 56,
    this.lineSize = 27,
  });

  final MediaItem item;

  /// The version of [item] being played.
  final int versionIndex;

  /// The quality the server is converting to; null while the file plays as it is.
  final TranscodeQualityPreset? convertedTo;
  final double logoWidth;
  final double logoHeight;
  final double fontSize;
  final double lineSize;

  static const double lineHeight = 36;
  static const double lineGap = 18;

  double get height => logoHeight + lineGap + lineHeight;

  List<Widget> get _badges {
    // Converted by the server: only its resolution is sure.
    if (convertedTo case final preset? when !preset.isOriginal) {
      final label = playerQualityLabel(item, isTranscoding: true, preset: preset);
      return [if (label != null) KTvOutlineBadge(label)];
    }
    return kTvQualityBadges(traits: KTvHomeInfo.heroTraits(item, versionIndex: versionIndex));
  }

  @override
  Widget build(BuildContext context) {
    final season = item.parentIndex;
    final episode = item.index;
    final line = item.grandparentTitle != null
        ? [if (season != null && episode != null) seasonEpisodeCode(season, episode), ?item.title].join(' · ')
        : '${item.year ?? ''}';
    final badges = _badges;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KTvTitle(
          item: item,
          client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
          logoWidth: logoWidth,
          logoHeight: logoHeight,
          textWidth: logoWidth * 2,
          fontSize: fontSize,
          letterSpacing: -1.5,
        ),
        const SizedBox(height: lineGap),
        SizedBox(
          height: lineHeight,
          child: Row(
            children: [
              if (line.isNotEmpty)
                Flexible(
                  child: Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: lineSize,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: const Color(0xF2FFFFFF),
                    ),
                  ),
                ),
              if (line.isNotEmpty && badges.isNotEmpty) const SizedBox(width: 30),
              for (final (i, badge) in badges.indexed) ...[if (i > 0) const SizedBox(width: 14), badge],
            ],
          ),
        ),
      ],
    );
  }
}

/// The wall clock at the top right and, with a [player], when it will be over at this speed. Looks at the time every
/// 15 seconds and rebuilds when a minute changes; a seek or a new speed moves the end at once.
class KTvOsdClock extends StatefulWidget {
  const KTvOsdClock({super.key, this.player});

  final Player? player;

  @override
  State<KTvOsdClock> createState() => _KTvOsdClockState();
}

class _KTvOsdClockState extends State<KTvOsdClock> {
  DateTime _now = DateTime.now();
  DateTime? _end;
  Timer? _timer;
  final _subscriptions = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _end = _endFrom(_now);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _look());
    _listen();
  }

  void _listen() {
    final streams = widget.player?.streams;
    if (streams == null) return;
    _subscriptions.addAll([
      streams.playheadJump.listen((target) => _look(target)),
      streams.rate.listen((_) => _look()),
      streams.duration.listen((_) => _look()),
    ]);
  }

  @override
  void didUpdateWidget(KTvOsdClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.player, widget.player)) return;
    _cancel();
    _listen();
    _end = _endFrom(_now);
  }

  void _cancel() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancel();
    super.dispose();
  }

  DateTime? _endFrom(DateTime now, [Duration? position]) {
    final state = widget.player?.state;
    if (state == null || state.duration <= Duration.zero) return null;
    final left = state.duration - (position ?? state.position);
    if (left.isNegative) return null;
    return now.add(left * (1 / (state.rate <= 0 ? 1 : state.rate)));
  }

  void _look([Duration? position]) {
    if (!mounted) return;
    final now = DateTime.now();
    final end = _endFrom(now, position);
    if (now.minute == _now.minute && end?.minute == _end?.minute && end?.hour == _end?.hour) return;
    setState(() {
      _now = now;
      _end = end;
    });
  }

  @override
  Widget build(BuildContext context) {
    final is24 = MediaQuery.alwaysUse24HourFormatOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatClockTime(_now, is24Hour: is24),
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 32,
            fontWeight: FontWeight.w700,
            height: 1.2,
            color: Colors.white,
          ),
        ),
        if (_end case final end?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              _endsAt(end, is24),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w500,
                height: 1.3,
                color: Color(0xA6FFFFFF),
              ),
            ),
          ),
      ],
    );
  }

  /// Spanish says "a la 1:10" and "a las 2:10".
  static String _endsAt(DateTime end, bool is24) {
    final time = formatClockTime(end, is24Hour: is24);
    final one = is24 ? end.hour == 1 : end.hour % 12 == 1;
    return one ? t.kinoraPlayer.endsAtOne(time: time) : t.kinoraPlayer.endsAt(time: time);
  }
}
