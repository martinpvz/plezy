import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/formatters.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';
import 'tv_music_widgets.dart';
import 'tv_track_row.dart';

/// Opens the play queue ("A continuación") as the TV side panel.
Future<void> showKTvQueuePanel(BuildContext context) =>
    showKTvSidePanel<void>(context, builder: (_) => const KTvQueuePanel());

/// The queue as a list of [KTvTrackRow]s: what has played (quieter), the song
/// playing now with the equalizer, and what comes next. Select jumps to a
/// song, Right reaches its "×" (remove), and "Vaciar la cola" under the list
/// clears what is upcoming.
class KTvQueuePanel extends StatefulWidget {
  const KTvQueuePanel({super.key});

  @override
  State<KTvQueuePanel> createState() => _KTvQueuePanelState();
}

class _KTvQueuePanelState extends State<KTvQueuePanel> {
  static const double _extent = 92;

  late final ScrollController _scroll;
  late final KTvIndexFocus _focus;
  final FocusNode _footer = FocusNode(debugLabel: 'queue_clear');
  bool _focusedOnce = false;

  @override
  void initState() {
    super.initState();
    final service = context.read<MusicPlaybackService>();
    final current = math.max(0, service.currentIndex);
    _scroll = ScrollController(initialScrollOffset: math.max(0, (current - 2) * _extent));
    _focus = KTvIndexFocus(scroll: _scroll, extent: _extent, debugLabel: 'queue');
  }

  @override
  void dispose() {
    _focus.dispose();
    _footer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _focusCurrent(int count, int current) {
    if (_focusedOnce || count == 0) return;
    _focusedOnce = true;
    kTvMusicAfterFrame(() {
      if (mounted) _focus.focus(math.max(0, current));
    });
  }

  FocusOnKeyEventCallback _keys(int index, int count, {required bool hasFooter}) => kTvMusicKeys(
    up: () {
      if (!_focus.step(index, -1)) {} // the top of the list: nothing above
    },
    down: () {
      if (!_focus.step(index, 1) && hasFooter) _footer.requestFocus();
    },
  );

  void _remove(MusicPlaybackService service, int index) {
    service.removeAt(index);
    kTvMusicAfterFrame(() {
      // What is left now, not what there was: the queue may have changed on its own too. Empty: "Cerrar" has focus.
      final count = service.queue.length;
      if (mounted && count > 0) _focus.focus(math.min(index, count - 1));
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<MusicPlaybackService>();
    final queue = service.queue;
    final current = service.currentIndex;
    _focus.count = queue.length;
    _focusCurrent(queue.length, current);
    final hasUpcoming = current >= 0 && current < queue.length - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 56, 40, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              header: true,
              child: Text(
                t.music.upNext,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KTvMusic.text(40, weight: FontWeight.w800, height: 1.15),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Text(
              t.music.trackCount(n: queue.length),
              style: KTvMusic.text(KTv.textSmall, weight: FontWeight.w500, color: KTvMusic.quiet),
            ),
          ),
          Expanded(
            child: queue.isEmpty
                ? Center(
                    child: Text(
                      t.messages.noItemsAvailable,
                      textAlign: TextAlign.center,
                      style: KTvMusic.text(26, weight: FontWeight.w500, color: KTvMusic.quiet),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    itemExtent: _extent,
                    itemCount: queue.length,
                    itemBuilder: (context, index) {
                      final item = queue[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: _row(service, item, index, queue.length, current, hasFooter: hasUpcoming),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 20),
          if (queue.isEmpty)
            KTvPanelButton(label: t.common.close, autofocus: true, onSelect: () => Navigator.of(context).maybePop())
          else if (hasUpcoming)
            Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: kTvMusicKeys(up: () => _focus.focus(queue.length - 1), trap: {LogicalKeyboardKey.arrowDown}),
              child: KTvPanelButton(
                label: t.music.clearQueue,
                primary: false,
                focusNode: _footer,
                onSelect: () {
                  service.clearUpcoming();
                  kTvMusicAfterFrame(() {
                    if (mounted) _focus.focus(math.max(0, service.currentIndex));
                  });
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(
    MusicPlaybackService service,
    MediaItem item,
    int index,
    int count,
    int current, {
    required bool hasFooter,
  }) {
    final length = item.durationMs;
    return KTvTrackRow(
      title: item.title ?? '',
      subtitle: item.trackArtistTitle,
      trailing: length != null && length > 0 ? formatDurationTimestamp(Duration(milliseconds: length)) : null,
      current: index == current,
      dimmed: index < current,
      height: _extent - 8,
      focusNode: _focus.nodeAt(index),
      actionIcon: Symbols.close_rounded,
      actionLabel: MaterialLocalizations.of(context).deleteButtonTooltip,
      onAction: () => _remove(service, index),
      onSelect: () => unawaited(service.jumpTo(index)),
      onKeyEvent: _keys(index, count, hasFooter: hasFooter),
    );
  }
}
