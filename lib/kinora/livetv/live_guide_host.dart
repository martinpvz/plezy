import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../media/ids.dart';
import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/livetv/live_tv_actions_mixin.dart';
import '../../screens/livetv/live_tv_refresh_mixin.dart';
import '../../screens/livetv/livetv_recording_actions.dart';
import '../data/k_live_guide_controller.dart';

/// What the phone and the TV Live TV pages share around their
/// [KLiveGuideController]: they create it, hand it the channels and the active
/// profile, let it own the one clock (the refresh mixin only reports the page's
/// gates to it), rebuild when it changes, and open or record a programme the
/// same way. A page mixes it in and only renders.
mixin KLiveGuideHost<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver, LiveTvRefreshMixin<T>, LiveTvActionsMixin<T> {
  /// The one controller of this page.
  late final KLiveGuideController guide = KLiveGuideController(multiServer: multiServer);

  ActiveProfileProvider? _profiles;

  MultiServerProvider get multiServer => context.read<MultiServerProvider>();

  // The refresh mixin keeps the gates (tab selected, subtree visible, app in
  // the foreground); the clock and its timer are the controller's.
  @override
  bool get runsRefreshTimer => false;

  @override
  Duration get refreshInterval => guide.tickInterval;

  @override
  void onRefreshTick() {}

  @override
  void onRefreshPaused() => guide.setActive(false);

  @override
  void onRefreshResumed(LiveTvRefreshResumeReason reason) =>
      guide.resume(refreshGrabs: reason != LiveTvRefreshResumeReason.tabSelected);

  @override
  void initState() {
    super.initState();
    guide.addListener(_onGuide);
    _profiles = Provider.of<ActiveProfileProvider?>(context, listen: false);
    guide.adoptProfile(_profiles?.activeId);
    _profiles?.addListener(_onProfile);
    guide.setChannels(liveTvChannels);
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    guide.setChannels(liveTvChannels);
  }

  @override
  void dispose() {
    _profiles?.removeListener(_onProfile);
    guide.removeListener(_onGuide);
    guide.dispose();
    super.dispose();
  }

  void _onGuide() {
    if (mounted) setState(() {});
  }

  void _onProfile() => guide.adoptProfile(_profiles?.activeId);

  /// The client of [serverId], when it is a known server.
  MediaServerClient? clientFor(String? serverId) {
    final id = serverIdOrNull(serverId);
    return id == null ? null : multiServer.getClientForServer(id);
  }

  /// The details of [program]; a recording scheduled or cancelled from there
  /// shows on the guide at once and the DVR's grabs are read again.
  void openProgram(LiveTvChannel? channel, LiveTvProgram program) {
    showProgramDetails(
      program: program,
      channel: channel ?? findChannelForProgram(program),
      posterThumb: program.thumb,
      posterServerId: channel?.serverId ?? program.serverId,
      onRecordingStateChanged: (scheduled) {
        guide.schedule.setRecordingOverride(program, scheduled);
        unawaited(guide.refreshGrabs());
      },
    );
  }

  /// Records [program] of [channel]; when it already is, opens its details.
  Future<void> recordOn(LiveTvChannel channel, LiveTvProgram program) async {
    if (guide.schedule.isRecordingScheduled(program)) {
      openProgram(channel, program);
      return;
    }
    final client = clientFor(channel.serverId);
    if (client == null) return;
    final outcome = await recordProgram(context, client, program);
    if (!mounted) return;
    if (outcome == RecordOutcome.scheduled || outcome == RecordOutcome.alreadyScheduled) {
      guide.schedule.setRecordingOverride(program, true);
      unawaited(guide.refreshGrabs());
    }
  }
}
