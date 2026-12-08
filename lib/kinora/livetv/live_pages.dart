import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../screens/livetv/tabs/guide_tab.dart';
import '../../screens/livetv/tabs/recordings_tab.dart';
import '../../screens/livetv/tabs/whats_on_tab.dart';
import '../kinora.dart';
import '../page_transitions.dart';
import 'guide_scroll.dart';
import 'live_schedule.dart';
import 'phone_guide.dart';

Route<void> _route(BuildContext context, WidgetBuilder builder) => kinoraPageRoute<void>(context, builder);

/// Black Material page for the classic Plezy Live TV views kept reachable
/// from the phone page (day/time guide, DVR manager, What's On hubs).
class _ClassicLivePage extends StatelessWidget {
  const _ClassicLivePage({required this.title, required this.body, this.actions = const []});
  final String title;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KColors.bg,
      appBar: AppBar(
        backgroundColor: KColors.bg,
        surfaceTintColor: const Color(0x00000000),
        title: Text(title, style: KText.title.copyWith(fontSize: 18)),
        actions: actions,
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}

/// The classic guide (day picker, time navigation, D-pad focus), unchanged.
Future<void> openClassicGuide(
  BuildContext context, {
  required List<LiveTvChannel> channels,
  required bool Function(LiveTvChannel channel) isFavoriteChannel,
  required void Function(LiveTvChannel channel) onToggleFavorite,
}) {
  return Navigator.of(context).push(
    _route(
      context,
      (_) => _ClassicLivePage(
        title: t.liveTv.guide,
        body: GuideTab(channels: channels, isFavoriteChannel: isFavoriteChannel, onToggleFavorite: onToggleFavorite),
      ),
    ),
  );
}

/// DVR manager: scheduled grabs and recording rules (edit/delete), with the
/// rule re-evaluation action when the server supports it.
Future<void> openRecordingsManager(
  BuildContext context, {
  required bool canProcessRules,
  required Future<void> Function() onProcessRules,
}) {
  final key = GlobalKey<RecordingsTabState>();
  return Navigator.of(context).push(
    _route(
      context,
      (context) => _ClassicLivePage(
        title: t.liveTv.recordings,
        actions: [
          if (canProcessRules)
            IconButton(
              tooltip: t.liveTv.processRecordingRules,
              icon: const Icon(Symbols.bolt_rounded),
              onPressed: () async {
                await onProcessRules();
                await key.currentState?.reload();
              },
            ),
          IconButton(
            tooltip: t.common.refresh,
            icon: const Icon(Symbols.refresh_rounded),
            onPressed: () => unawaited(key.currentState?.reload()),
          ),
        ],
        body: RecordingsTab(key: key),
      ),
    ),
  );
}

/// Plex Live TV hubs ("What's On").
Future<void> openWhatsOn(BuildContext context, {required List<LiveTvChannel> channels}) {
  return Navigator.of(context).push(
    _route(
      context,
      (_) => _ClassicLivePage(
        title: t.liveTv.whatsOn,
        body: WhatsOnTab(channels: channels),
      ),
    ),
  );
}

/// What a guide page shares with the Live TV page that opened it.
class KGuideActions {
  const KGuideActions({
    required this.contextFor,
    required this.onProgramTap,
    required this.onSearch,
    required this.onOpenClassic,
  });

  /// Row inputs (callbacks, clock, window) bound to the page's own
  /// horizontal scroll controller.
  final KGuideRowContext Function(KGuideScrollController scroll) contextFor;
  final void Function(LiveTvChannel channel, LiveTvProgram program) onProgramTap;
  final VoidCallback onSearch;
  final VoidCallback onOpenClassic;
}

/// Full-screen phone guide: every channel, sticky time header and channel
/// badges, synced horizontal scroll, both axes bouncing.
Future<void> openFullGuide(
  BuildContext context, {
  required KLiveSchedule schedule,
  required List<LiveTvChannel> channels,
  required KGuideActions actions,
  LiveTvChannel? initialChannel,
  LiveTvProgram? initialProgram,
}) {
  return Navigator.of(context).push(
    _route(
      context,
      (_) => KFullGuidePage(
        schedule: schedule,
        channels: channels,
        actions: actions,
        initialChannel: initialChannel,
        initialProgram: initialProgram,
      ),
    ),
  );
}

class KFullGuidePage extends StatefulWidget {
  const KFullGuidePage({
    super.key,
    required this.schedule,
    required this.channels,
    required this.actions,
    this.initialChannel,
    this.initialProgram,
  });

  final KLiveSchedule schedule;
  final List<LiveTvChannel> channels;
  final KGuideActions actions;
  final LiveTvChannel? initialChannel;
  final LiveTvProgram? initialProgram;

  @override
  State<KFullGuidePage> createState() => _KFullGuidePageState();
}

class _KFullGuidePageState extends State<KFullGuidePage> with SingleTickerProviderStateMixin {
  late final KGuideScrollController _scroll = KGuideScrollController(vsync: this);
  final ScrollController _vertical = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealInitial());
  }

  void _revealInitial() {
    if (!mounted) return;
    final channel = widget.initialChannel;
    if (channel != null) {
      final index = widget.channels.indexWhere((c) => c.key == channel.key && c.serverId == channel.serverId);
      if (index > 0 && _vertical.hasClients) {
        final target = index * KGuideMetrics.rowHeight - KGuideMetrics.rowHeight;
        _vertical.jumpTo(target.clamp(0.0, _vertical.position.maxScrollExtent));
      }
    }
    final program = widget.initialProgram;
    final begins = program?.beginsAt;
    if (begins != null) {
      final x = (begins - widget.schedule.startEpoch) * KGuideMetrics.pxPerSecond;
      _scroll.animateTo(x - KGuideMetrics.slotWidth / 2, reduced: KMotion.reduced(context));
    }
    if (channel != null && program != null) widget.actions.onProgramTap(channel, program);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final ctx = widget.actions.contextFor(_scroll);
    _scroll.setDimensions(
      viewport: media.size.width,
      content: KGuideMetrics.contentWidth(ctx.endEpoch - ctx.startEpoch),
      devicePixelRatio: media.devicePixelRatio,
    );
    final topBar = media.padding.top + 56;

    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: widget.schedule,
            builder: (context, _) => CustomScrollView(
              controller: _vertical,
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _PinnedHeader(
                    height: topBar + KGuideMetrics.headerHeight + 8,
                    child: Container(
                      color: KColors.bg,
                      padding: EdgeInsets.only(top: topBar, bottom: 8),
                      child: KGuideHeaderRow(ctx: ctx),
                    ),
                  ),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: KGuideMetrics.rowHeight,
                  itemCount: widget.channels.length,
                  itemBuilder: (context, index) {
                    final channel = widget.channels[index];
                    return KGuideChannelRow(
                      key: ValueKey('${channel.serverId}/${channel.key}'),
                      ctx: ctx,
                      channel: channel,
                      programs: widget.schedule.programsFor(channel),
                    );
                  },
                ),
                SliverToBoxAdapter(child: SizedBox(height: media.padding.bottom + 24)),
              ],
            ),
          ),
          Positioned(
            top: media.padding.top + 6,
            left: 16,
            right: 16,
            child: Row(
              children: [
                Semantics(
                  button: true,
                  label: MaterialLocalizations.of(context).backButtonTooltip,
                  child: Pressable(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const GlassCircle(child: Icon(Symbols.chevron_left_rounded, size: 28, color: KColors.text)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(t.liveTv.guide, style: KText.title, maxLines: 1)),
                Semantics(
                  button: true,
                  label: t.liveTv.searchGuide,
                  child: Pressable(
                    onTap: widget.actions.onSearch,
                    child: const GlassCircle(child: Icon(Symbols.search_rounded, size: 22, color: KColors.text)),
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: '${t.liveTv.guide} (${t.liveTv.today}, ${t.liveTv.tomorrow})',
                  child: Pressable(
                    onTap: widget.actions.onOpenClassic,
                    child: const GlassCircle(
                      child: Icon(Symbols.calendar_month_rounded, size: 21, color: KColors.text),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;

  @override
  bool shouldRebuild(_PinnedHeader old) => old.height != height || old.child != child;
}
