import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../mpv/mpv.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../utils/formatters.dart';
import '../../../utils/live_tv_matching.dart';
import '../tv_focus.dart';

/// What the TV OSD needs to present live TV (Kinora style): the channel, what
/// is on now, and the channel zap callbacks. Passing one to `KTvVideoControls`
/// switches it from the VOD layout (scrubber, +/-10, chapters) to the live one
/// (programme progress, EN VIVO, channel up / down).
class KTvLiveInfo {
  const KTvLiveInfo({
    required this.channelName,
    this.channelNumber,
    this.logo,
    this.loadProgram,
    this.onChannelUp,
    this.onChannelDown,
    this.canTimeShift = false,
    this.isAtLiveEdge = true,
    this.epochForPosition,
    this.onJumpToLive,
  });

  final String channelName;
  final String? channelNumber;

  /// The channel logo (null: the name only).
  final Widget? logo;

  /// Resolves the programme airing now on the tuned channel.
  final Future<LiveTvProgram?> Function()? loadProgram;

  /// Zap to the next / previous channel (null at the end of the list).
  final VoidCallback? onChannelUp;
  final VoidCallback? onChannelDown;

  /// The stream supports time-shift (a capture buffer): the OSD then offers
  /// +/-10 s, shows the playback position against the live edge and, while
  /// behind it, the "En vivo" jump-to-live capsule.
  final bool canTimeShift;

  /// Playback is at the live edge (always true without time-shift).
  final bool isAtLiveEdge;

  /// Maps a player position to the wall-clock epoch seconds it shows.
  final int Function(Duration position)? epochForPosition;

  /// Jumps back to the live edge (null when already there / unsupported).
  final VoidCallback? onJumpToLive;
}

/// The programme airing now on [channel]'s server, from the EPG window around
/// the current time; null when nothing is scheduled or the server cannot say.
Future<LiveTvProgram?> loadKinoraTvLiveProgram(
  MultiServerProvider multiServer,
  MediaItem channelItem, {
  DateTime? now,
}) async {
  final serverId = channelItem.serverId;
  if (serverId == null) return null;
  final client = multiServer.getClientForServer(ServerId(serverId));
  if (client == null) return null;
  final at = (now ?? DateTime.now()).toUtc();
  final schedule = await client.liveTv.fetchSchedule(
    from: at.subtract(const Duration(hours: 1)),
    to: at.add(const Duration(minutes: 30)),
  );
  return pickAiringProgram(schedule, LiveTvChannel(key: channelItem.id, serverId: serverId), at);
}

/// The programme of [schedule] on [channel] that is airing at [now].
LiveTvProgram? pickAiringProgram(List<LiveTvProgram> schedule, LiveTvChannel channel, DateTime now) {
  final epoch = now.millisecondsSinceEpoch ~/ 1000;
  for (final program in schedule) {
    final begins = program.beginsAt;
    final ends = program.endsAt;
    if (begins == null || ends == null || epoch < begins || epoch >= ends) continue;
    if (liveTvProgramMatchesChannel(program, channel) || program.channelIdentifier == channel.key) return program;
  }
  return null;
}

/// "21:30 - 22:15" for a programme, empty when its times are unknown.
String liveProgramTimeRange(BuildContext context, LiveTvProgram program) {
  final begins = program.beginsAt;
  final ends = program.endsAt;
  if (begins == null || ends == null) return '';
  final is24 = MediaQuery.alwaysUse24HourFormatOf(context);
  String fmt(int epoch) => formatClockTime(DateTime.fromMillisecondsSinceEpoch(epoch * 1000), is24Hour: is24);
  return '${fmt(begins)} - ${fmt(ends)}';
}

/// The red "EN VIVO" badge.
class KTvLiveBadge extends StatelessWidget {
  const KTvLiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(color: Color(0xFFFF3B30), borderRadius: BorderRadius.all(Radius.circular(10))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 11,
            height: 11,
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            t.liveTv.live,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// The "En vivo" capsule that jumps back to the live edge; shown (focusable)
/// only while time-shifted behind it. Same pill language as the VOD buttons.
class KTvGoLiveCapsule extends StatelessWidget {
  const KTvGoLiveCapsule({super.key, required this.node, required this.onSelect, required this.onKey});

  final FocusNode node;
  final VoidCallback? onSelect;
  final KeyEventResult Function(FocusNode node, KeyEvent event) onKey;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      focusNode: node,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(44)),
      semanticLabel: t.liveTv.goToLive,
      onSelect: onSelect,
      onKeyEvent: onKey,
      child: Container(
        height: 88,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color(0xBF3C3C42), borderRadius: BorderRadius.all(Radius.circular(44))),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFFFF3B30), shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              t.liveTv.live,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How far into [program] the wall clock is, 0..1 (0 when unknown).
double liveProgramFraction(LiveTvProgram? program, DateTime now) {
  final begins = program?.beginsAt;
  final ends = program?.endsAt;
  if (begins == null || ends == null || ends <= begins) return 0;
  final epoch = now.millisecondsSinceEpoch / 1000;
  return ((epoch - begins) / (ends - begins)).clamp(0.0, 1.0);
}

/// The live OSD's bottom strip: the EN VIVO badge, the programme's progress
/// bar and its start / end times. Ticks every 15 s on its own; nothing else
/// of the OSD rebuilds with it.
class KTvLiveProgress extends StatefulWidget {
  const KTvLiveProgress({
    super.key,
    required this.program,
    this.player,
    this.epochForPosition,
    this.isAtLiveEdge = true,
  });

  final LiveTvProgram? program;

  /// With [epochForPosition] (time-shift): the bar shows the playback position
  /// and a live-edge tick, and the badge gives way to the offset behind live.
  final Player? player;
  final int Function(Duration position)? epochForPosition;
  final bool isAtLiveEdge;

  @override
  State<KTvLiveProgress> createState() => _KTvLiveProgressState();
}

class _KTvLiveProgressState extends State<KTvLiveProgress> {
  late DateTime _now = DateTime.now();
  Timer? _timer;

  /// The player's position in whole seconds; cached so the StreamBuilder keeps
  /// one subscription across rebuilds.
  Stream<int>? _positionSeconds;

  @override
  void initState() {
    super.initState();
    _bindPlayer();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void didUpdateWidget(KTvLiveProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) _bindPlayer();
  }

  void _bindPlayer() {
    _positionSeconds = widget.player?.streams.position.map((p) => p.inSeconds).distinct();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _timeShift => widget.player != null && widget.epochForPosition != null;

  @override
  Widget build(BuildContext context) {
    if (!_timeShift) return _buildStrip(context, now: _now, playbackEpoch: null);
    final player = widget.player!;
    return StreamBuilder<int>(
      stream: _positionSeconds,
      initialData: player.state.position.inSeconds,
      // "Now" is read per rebuild (once a second, with the position) so the
      // behind-live counter holds steady instead of drifting between ticks.
      builder: (context, snapshot) => _buildStrip(
        context,
        now: DateTime.now(),
        playbackEpoch: widget.epochForPosition!(Duration(seconds: snapshot.requireData)),
      ),
    );
  }

  Widget _buildStrip(BuildContext context, {required DateTime now, required int? playbackEpoch}) {
    final program = widget.program;
    final behind = playbackEpoch != null && !widget.isAtLiveEdge;
    final fraction = liveProgramFraction(
      program,
      playbackEpoch == null || !behind ? now : DateTime.fromMillisecondsSinceEpoch(playbackEpoch * 1000),
    );
    final edgeFraction = liveProgramFraction(program, now);
    final behindSeconds = behind ? (now.millisecondsSinceEpoch ~/ 1000 - playbackEpoch).clamp(0, 86400) : 0;
    final begins = program?.beginsAt;
    final ends = program?.endsAt;
    final is24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String? fmt(int? epoch) =>
        epoch == null ? null : formatClockTime(DateTime.fromMillisecondsSinceEpoch(epoch * 1000), is24Hour: is24);
    const timeStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 26,
      fontWeight: FontWeight.w600,
      color: Color(0xCCFFFFFF),
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (behind)
                Container(
                  key: const ValueKey('ktv-live-behind'),
                  height: 44,
                  constraints: const BoxConstraints(minWidth: 96),
                  alignment: Alignment.center,
                  child: Text('-${formatDurationTimestamp(Duration(seconds: behindSeconds))}', style: timeStyle),
                )
              else
                const KTvLiveBadge(),
              const SizedBox(width: 24),
              Expanded(
                child: Semantics(
                  label: program == null ? null : liveProgramTimeRange(context, program),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(6)),
                    child: SizedBox(
                      key: const ValueKey('ktv-live-progress'),
                      height: 12,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Color(0x40FFFFFF)),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: fraction,
                            child: const ColoredBox(color: Colors.white),
                          ),
                          if (behind)
                            Align(
                              alignment: Alignment(edgeFraction * 2 - 1, 0),
                              child: const SizedBox(width: 6, child: ColoredBox(color: Color(0xFFFF3B30))),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (begins != null && ends != null)
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(fmt(begins)!, style: timeStyle),
                  Text(fmt(ends)!, style: timeStyle),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
