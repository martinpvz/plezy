import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../models/media_grab_operation.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/livetv/live_tv_server_iteration.dart';
import '../../utils/app_logger.dart';
import '../../utils/live_tv_matching.dart';
import 'live_clock.dart';

/// A scheduled or in-progress DVR grab, with the client that owns it.
class KScheduledGrab {
  const KScheduledGrab({required this.client, required this.serverId, required this.op});
  final MediaServerClient client;
  final String serverId;
  final MediaGrabOperation op;
}

/// The programme of [programs] (ordered by start) on air at [nowEpoch]; null
/// when none is, or when the ones around it have no start or end time (a
/// programme of unknown length is never "on air"). The one rule the phone and
/// the TV share for "what is airing on this channel".
LiveTvProgram? liveTvAiringAt(List<LiveTvProgram> programs, int nowEpoch) {
  for (final program in programs) {
    final begins = program.beginsAt, ends = program.endsAt;
    if (begins == null || ends == null) continue;
    if (begins <= nowEpoch && nowEpoch < ends) return program;
    if (begins > nowEpoch) break;
  }
  return null;
}

/// The first programme of [programs] (ordered by start) that begins after
/// [nowEpoch].
LiveTvProgram? liveTvNextAfter(List<LiveTvProgram> programs, int nowEpoch) {
  for (final program in programs) {
    final begins = program.beginsAt;
    if (begins != null && begins > nowEpoch) return program;
  }
  return null;
}

/// EPG data for the Live TV page: one schedule window (now → +6 h) indexed
/// per channel, plus the DVR's scheduled grabs (the record badges and "your
/// recordings" shelf). Mirrors the classic guide's loading rules (same
/// endpoints, same recording-key matching) without its focus state. The phone
/// and the TV pages read it through one `KLiveGuideController`.
class KLiveSchedule extends ChangeNotifier {
  KLiveSchedule({DateTime Function()? clock}) : _clock = clock ?? kLiveNow {
    _anchor(_clock());
  }

  final DateTime Function() _clock;

  static const Duration windowLength = Duration(hours: 6);
  static const int minutesPerSlot = 30;

  late DateTime start;
  late DateTime end;

  List<LiveTvProgram> _programs = const [];
  Map<String, List<LiveTvProgram>> _byChannel = const {};
  Set<String> _recordingKeys = const {};
  Map<String, bool> _overrides = const {};
  List<KScheduledGrab> _grabs = const [];
  List<LiveTvChannel> _channels = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  bool _failed = false;
  bool _disposed = false;
  int _generation = 0;

  bool get loading => _loading;
  bool get loadedOnce => _loadedOnce;

  /// The last load found every server down: the programmes shown are the ones
  /// of the load before (none, if it was the first).
  bool get failed => _failed;

  /// Some programme is loaded (a failed refresh keeps the last ones).
  bool get hasPrograms => _programs.isNotEmpty;
  List<KScheduledGrab> get grabs => _grabs;
  int get startEpoch => start.millisecondsSinceEpoch ~/ 1000;
  int get endEpoch => end.millisecondsSinceEpoch ~/ 1000;

  void _anchor(DateTime now) {
    final base = DateTime(now.year, now.month, now.day, now.hour);
    start = now.minute >= 30 ? base.add(const Duration(minutes: 30)) : base;
    end = start.add(windowLength);
  }

  /// Whether the window should move forward (the live line drifted past the
  /// first 90 minutes).
  bool needsReanchor([DateTime? now]) {
    final at = now ?? _clock();
    return at.difference(start) >= const Duration(minutes: 90) || at.isBefore(start);
  }

  /// Forgets everything loaded (the profile switched): nothing of the old
  /// profile shows, and an answer that was on its way is dropped.
  void reset() {
    _generation++;
    _programs = const [];
    _byChannel = const {};
    _recordingKeys = const {};
    _overrides = const {};
    _grabs = const [];
    _channels = const [];
    _loading = false;
    _loadedOnce = false;
    _failed = false;
    _anchor(_clock());
    notifyListeners();
  }

  Future<void> load(MultiServerProvider multiServer, List<LiveTvChannel> channels, {bool reanchor = false}) async {
    if (reanchor) _anchor(_clock());
    _channels = channels;
    final generation = ++_generation;
    bool isCurrent() => !_disposed && generation == _generation;
    _loading = true;
    notifyListeners();

    final from = DateTime.fromMillisecondsSinceEpoch(startEpoch * 1000, isUtc: true);
    final to = DateTime.fromMillisecondsSinceEpoch(endEpoch * 1000, isUtc: true);
    final programs = <LiveTvProgram>[];
    final keys = <String>{};
    final grabs = <KScheduledGrab>[];
    var tried = 0, down = 0;

    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      isCurrent: isCurrent,
      body: (client, serverInfo) async {
        tried++;
        final schedule = await client.liveTv.fetchSchedule(from: from, to: to);
        if (!isCurrent()) return;
        programs.addAll(schedule);
        await _collectGrabs(client, serverInfo.serverId, keys, grabs, isCurrent);
      },
      onError: (client, serverInfo, error, stackTrace) {
        down++;
        appLogger.e('Live TV: failed to load programs from ${serverInfo.serverId}', error: error);
      },
    );
    if (!isCurrent()) return;

    _loading = false;
    _loadedOnce = true;
    if (tried > 0 && down == tried) {
      // Every server is down: what was loaded stays (a failed refresh must not
      // blank a good guide) and the page can say it failed. Nothing asks again
      // by itself: the window was already moved, so no tick sees a drift.
      _failed = true;
      notifyListeners();
      return;
    }
    _failed = false;
    grabs.sort((a, b) => (a.op.program?.beginsAt ?? 0).compareTo(b.op.program?.beginsAt ?? 0));
    _programs = programs;
    // The channels as they are now, not as they were when this was asked.
    _byChannel = _index(programs, _channels);
    _recordingKeys = keys;
    _overrides = const {};
    _grabs = grabs;
    notifyListeners();
  }

  /// Re-reads the DVR grabs only (after scheduling or cancelling a recording).
  Future<void> refreshGrabs(MultiServerProvider multiServer) async {
    final generation = _generation;
    final keys = <String>{};
    final grabs = <KScheduledGrab>[];
    bool isCurrent() => !_disposed && generation == _generation;
    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      isCurrent: isCurrent,
      body: (client, serverInfo) => _collectGrabs(client, serverInfo.serverId, keys, grabs, isCurrent),
    );
    if (!isCurrent()) return;
    grabs.sort((a, b) => (a.op.program?.beginsAt ?? 0).compareTo(b.op.program?.beginsAt ?? 0));
    _recordingKeys = keys;
    _grabs = grabs;
    notifyListeners();
  }

  Future<void> _collectGrabs(
    MediaServerClient client,
    String serverId,
    Set<String> keys,
    List<KScheduledGrab> grabs,
    bool Function() isCurrent,
  ) async {
    final dvr = client.liveTvDvr;
    if (dvr == null) return;
    final seen = <String>{};
    try {
      final scheduled = await dvr.fetchScheduledRecordings();
      if (!isCurrent()) return;
      for (final grab in scheduled) {
        if (!_isActiveGrab(grab)) continue;
        if (seen.add(grab.operationKey)) grabs.add(KScheduledGrab(client: client, serverId: serverId, op: grab));
        _addKeys(grab, serverId, keys);
      }
    } catch (e) {
      appLogger.d('Live TV: scheduled recordings unavailable for $serverId', error: e);
    }
    try {
      final rules = await dvr.fetchRecordingRules(includeGrabs: true, includeStorage: false);
      if (!isCurrent()) return;
      for (final rule in rules) {
        for (final grab in rule.grabOperations) {
          if (!_isActiveGrab(grab)) continue;
          if (seen.add(grab.operationKey)) grabs.add(KScheduledGrab(client: client, serverId: serverId, op: grab));
          _addKeys(grab, serverId, keys);
        }
      }
    } catch (e) {
      appLogger.d('Live TV: recording grabs unavailable for $serverId', error: e);
    }
  }

  static bool _isActiveGrab(MediaGrabOperation grab) {
    final status = grab.status?.trim().toLowerCase();
    return status == null || status.isEmpty || status == 'scheduled' || status == 'grabbing' || status == 'recording';
  }

  void _addKeys(MediaGrabOperation grab, String serverId, Set<String> keys) {
    final program = grab.program;
    if (program == null) return;
    keys.addAll(_keysFor(program, fallbackServerId: serverId));
  }

  Set<String> _keysFor(LiveTvProgram program, {String? fallbackServerId}) {
    final serverId = liveTvNonEmpty(program.serverId) ?? liveTvNonEmpty(fallbackServerId);
    if (serverId == null) return const <String>{};
    final keys = <String>{};
    for (final id in [program.ratingKey, program.guid, program.key]) {
      final normalized = liveTvNonEmpty(id);
      if (normalized != null) keys.add('$serverId\u0000media\u0000$normalized');
    }
    final channelIdentifier = liveTvNonEmpty(program.channelIdentifier);
    final beginsAt = program.beginsAt;
    if (channelIdentifier != null && beginsAt != null) {
      keys.add('$serverId\u0000slot\u0000$channelIdentifier|$beginsAt|${program.endsAt ?? ''}');
    }
    return keys;
  }

  bool isRecordingScheduled(LiveTvProgram program) {
    final keys = _keysFor(program);
    for (final key in keys) {
      final override = _overrides[key];
      if (override != null) return override;
    }
    if (program.recordingRuleKey != null) return true;
    return keys.any(_recordingKeys.contains);
  }

  /// Local, optimistic record state until the next load returns fresh tags.
  void setRecordingOverride(LiveTvProgram program, bool scheduled) {
    final keys = _keysFor(program);
    if (keys.isEmpty) return;
    _overrides = {..._overrides, for (final key in keys) key: scheduled};
    notifyListeners();
  }

  /// Re-index the loaded programs for a new channel list (favorites filter,
  /// refresh) without refetching.
  void reindex(List<LiveTvChannel> channels) {
    _channels = channels;
    _byChannel = _index(_programs, channels);
  }

  List<LiveTvProgram> programsFor(LiveTvChannel channel) => _byChannel[liveTvChannelScopeKey(channel)] ?? const [];

  LiveTvProgram? currentFor(LiveTvChannel channel, int nowEpoch) => liveTvAiringAt(programsFor(channel), nowEpoch);

  LiveTvProgram? nextFor(LiveTvChannel channel, int nowEpoch) => liveTvNextAfter(programsFor(channel), nowEpoch);

  static Map<String, List<LiveTvProgram>> _index(List<LiveTvProgram> programs, List<LiveTvChannel> channels) {
    final byIdentifier = <String, List<LiveTvProgram>>{};
    for (final program in programs) {
      final identifier = program.channelIdentifier?.trim();
      if (identifier == null || identifier.isEmpty) continue;
      (byIdentifier[identifier] ??= []).add(program);
    }
    final indexed = <String, List<LiveTvProgram>>{};
    for (final channel in channels) {
      final candidates = <LiveTvProgram>{...?byIdentifier[channel.key]};
      final identifier = channel.identifier;
      if (identifier != null && identifier != channel.key) candidates.addAll(byIdentifier[identifier] ?? const []);
      final matching = candidates.where((p) => liveTvProgramMatchesChannel(p, channel)).toList()
        ..sort((a, b) => (a.beginsAt ?? 0).compareTo(b.beginsAt ?? 0));
      indexed[liveTvChannelScopeKey(channel)] = matching;
    }
    return indexed;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
