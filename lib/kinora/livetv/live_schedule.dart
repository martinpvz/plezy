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

/// EPG data for the phone Live TV page: one schedule window (now → +6 h)
/// indexed per channel, plus the DVR's scheduled grabs (the record badges
/// and "your recordings" shelf). Mirrors the classic guide's loading rules
/// (same endpoints, same recording-key matching) without its focus state.
class KLiveSchedule extends ChangeNotifier {
  KLiveSchedule() {
    _anchor(kLiveNow());
  }

  static const Duration windowLength = Duration(hours: 6);
  static const int minutesPerSlot = 30;

  late DateTime start;
  late DateTime end;

  List<LiveTvProgram> _programs = const [];
  Map<String, List<LiveTvProgram>> _byChannel = const {};
  Set<String> _recordingKeys = const {};
  Map<String, bool> _overrides = const {};
  List<KScheduledGrab> _grabs = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  bool _disposed = false;
  int _generation = 0;

  bool get loading => _loading;
  bool get loadedOnce => _loadedOnce;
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
  bool needsReanchor(DateTime now) => now.difference(start) >= const Duration(minutes: 90) || now.isBefore(start);

  Future<void> load(MultiServerProvider multiServer, List<LiveTvChannel> channels, {bool reanchor = false}) async {
    if (reanchor) _anchor(kLiveNow());
    final generation = ++_generation;
    bool isCurrent() => !_disposed && generation == _generation;
    _loading = true;
    notifyListeners();

    final from = DateTime.fromMillisecondsSinceEpoch(startEpoch * 1000, isUtc: true);
    final to = DateTime.fromMillisecondsSinceEpoch(endEpoch * 1000, isUtc: true);
    final programs = <LiveTvProgram>[];
    final keys = <String>{};
    final grabs = <KScheduledGrab>[];

    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      isCurrent: isCurrent,
      body: (client, serverInfo) async {
        final schedule = await client.liveTv.fetchSchedule(from: from, to: to);
        if (!isCurrent()) return;
        programs.addAll(schedule);
        await _collectGrabs(client, serverInfo.serverId, keys, grabs, isCurrent);
      },
      onError: (client, serverInfo, error, stackTrace) {
        appLogger.e('Live TV (phone): failed to load programs from ${serverInfo.serverId}', error: error);
      },
    );
    if (!isCurrent()) return;

    grabs.sort((a, b) => (a.op.program?.beginsAt ?? 0).compareTo(b.op.program?.beginsAt ?? 0));
    _programs = programs;
    _byChannel = _index(programs, channels);
    _recordingKeys = keys;
    _overrides = const {};
    _grabs = grabs;
    _loading = false;
    _loadedOnce = true;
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
      appLogger.d('Live TV (phone): scheduled recordings unavailable for $serverId', error: e);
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
      appLogger.d('Live TV (phone): recording grabs unavailable for $serverId', error: e);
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
    _byChannel = _index(_programs, channels);
  }

  List<LiveTvProgram> programsFor(LiveTvChannel channel) => _byChannel[liveTvChannelScopeKey(channel)] ?? const [];

  LiveTvProgram? currentFor(LiveTvChannel channel, int nowEpoch) {
    for (final program in programsFor(channel)) {
      final begins = program.beginsAt, ends = program.endsAt;
      if (begins == null || ends == null) continue;
      if (begins <= nowEpoch && nowEpoch < ends) return program;
      if (begins > nowEpoch) break;
    }
    return null;
  }

  LiveTvProgram? nextFor(LiveTvChannel channel, int nowEpoch) {
    for (final program in programsFor(channel)) {
      final begins = program.beginsAt;
      if (begins != null && begins > nowEpoch) return program;
    }
    return null;
  }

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
