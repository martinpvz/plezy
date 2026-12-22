import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_server_client.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../livetv/live_schedule.dart';
import '../../livetv/live_widgets.dart' show kProgramImage;
import '../../livetv/phone_guide.dart' show kChannelColors, kChannelMark;
import '../../tokens.dart';
import '../browse/tv_browse_kit.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import '../../loader.dart';

/// One category chip of the TV guide ("Todos", "Favoritos", ...).
class KTvLiveCategory {
  const KTvLiveCategory({required this.label, required this.selected, required this.onSelect, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onSelect;
  final IconData? icon;
}

/// Geometry of the TV guide on the 1920 canvas (TV.dc.html): a 1760 x 480
/// panel, a 44 px time header, 80 px rows, the channel column 260 px wide.
abstract final class KTvGuideMetrics {
  static const double panelLeft = KTv.padH;
  static const double panelTop = 560;
  static const double panelWidth = 1760;
  static const double panelHeight = 480;
  static const double panelBottom = 40;

  /// The guide panel's height on a canvas [canvasHeight] tall (1080 on the
  /// design): what is left under [panelTop] less the bottom margin, at least a
  /// header and one row.
  static double panelHeightFor(double canvasHeight) =>
      (canvasHeight - panelTop - panelBottom).clamp(headerHeight + rowHeight, double.infinity);
  static const double headerHeight = 44;
  static const double rowHeight = 80;
  static const double channelColumn = 260;
  static const double timelineWidth = panelWidth - channelColumn;
}

/// The Live TV board of the Kinora TV design (1920 x 1080): the program on
/// top (artwork, EN VIVO badge, title, time, summary, "Ver en vivo" and
/// "Grabar"), the category chips, and the channel guide under them with its
/// now line.
///
/// Data-less: [schedule] holds the programs, [channels] are the rows. The
/// screen's [KLiveTvTvView] owns loading, favourites and tuning.
///
/// D-pad: the bar -> "Ver en vivo" -> "Grabar" ... Down -> the chips -> the
/// guide. In the guide Left / Right walk a channel's programs, Up / Down move
/// to the program under the focused one in the next channel; Select tunes a
/// live program (or opens the details of a later one), the context-menu key
/// opens the details. The preview follows the focused program.
///
/// Performance: no blur, no video (the preview is the program's artwork), the
/// guide rows are built lazily and only the preview repaints on a focus move.
class KinoraTvLive extends StatefulWidget {
  const KinoraTvLive({
    super.key,
    required this.schedule,
    required this.channels,
    required this.now,
    required this.categories,
    required this.clientFor,
    required this.isRecording,
    required this.onWatch,
    required this.onProgram,
    required this.onFocusTopBar,
    required this.onSearchGuide,
    this.onRecord,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    this.emptyMessage,
    this.guideFailed = false,
    this.onRetryGuide,
  });

  /// The guide failed to load and nothing is loaded: the channels stay (every
  /// row is one cell that tunes it), the empty cells say so and the chips end
  /// with Reintentar ([onRetryGuide]).
  final bool guideFailed;
  final VoidCallback? onRetryGuide;

  final KLiveSchedule schedule;
  final List<LiveTvChannel> channels;

  /// Current time in epoch seconds; ticks about once a minute.
  final ValueListenable<int> now;
  final List<KTvLiveCategory> categories;
  final MediaServerClient? Function(LiveTvChannel channel) clientFor;
  final bool Function(LiveTvProgram program) isRecording;

  /// Tune [channel] (the live stream).
  final void Function(LiveTvChannel channel) onWatch;

  /// Open the details of a program.
  final void Function(LiveTvChannel channel, LiveTvProgram program) onProgram;

  /// Record [program]; null when no DVR is available.
  final void Function(LiveTvChannel channel, LiveTvProgram program)? onRecord;
  final VoidCallback onFocusTopBar;
  final VoidCallback onSearchGuide;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final String? emptyMessage;

  @override
  State<KinoraTvLive> createState() => KinoraTvLiveState();
}

class _Selection {
  const _Selection(this.channel, this.program);

  final LiveTvChannel channel;
  final LiveTvProgram? program;
}

class KinoraTvLiveState extends State<KinoraTvLive> {
  final ValueNotifier<_Selection?> _selection = ValueNotifier(null);
  final ScrollController _rows = ScrollController();

  /// The focused guide cell: its row paints it last, so a neighbour never covers its ring and scale.
  final ValueNotifier<(int, int)?> _focusedCell = ValueNotifier(null);
  final FocusNode _watchNode = FocusNode(debugLabel: 'ktv-live-watch');
  final FocusNode _recordNode = FocusNode(debugLabel: 'ktv-live-record');
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-live-retry');
  final List<FocusNode> _chipNodes = [];
  final Map<(int, int), FocusNode> _cells = {};
  (int, int) _lastCell = (0, 0);

  /// The time Up / Down aim at in the next channel, in epoch seconds; null is
  /// "now". Only Left / Right (and a jump to a program) change it, so a long
  /// film does not drag the D-pad away from what is on air.
  int? _anchor;

  /// Whether the preview shows a program the D-pad focused. Until then it
  /// follows the first channel's current program as the clock moves and the
  /// data loads.
  bool _focusDriven = false;

  FocusNode _chipNode(int i) {
    while (_chipNodes.length <= i) {
      _chipNodes.add(FocusNode(debugLabel: 'ktv-live-chip-${_chipNodes.length}'));
    }
    return _chipNodes[i];
  }

  FocusNode _cellNode(int row, int col) =>
      _cells.putIfAbsent((row, col), () => FocusNode(debugLabel: 'ktv-live-cell-$row-$col'));

  @override
  void initState() {
    super.initState();
    widget.schedule.addListener(_onSchedule);
    widget.now.addListener(_onNow);
    _ensureSelection();
  }

  @override
  void didUpdateWidget(KinoraTvLive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.schedule, widget.schedule)) {
      oldWidget.schedule.removeListener(_onSchedule);
      widget.schedule.addListener(_onSchedule);
    }
    if (!identical(oldWidget.now, widget.now)) {
      oldWidget.now.removeListener(_onNow);
      widget.now.addListener(_onNow);
    }
    _ensureSelection();
    _schedulePrune();
  }

  @override
  void dispose() {
    widget.schedule.removeListener(_onSchedule);
    widget.now.removeListener(_onNow);
    for (final node in [..._cells.values, ..._chipNodes, _watchNode, _recordNode, _retryNode]) {
      node.dispose();
    }
    _rows.dispose();
    _selection.dispose();
    _focusedCell.dispose();
    super.dispose();
  }

  /// Drops the focus nodes of cells that no longer exist (the guide data
  /// changed) and are not built.
  void _pruneCells() {
    final gone = [
      for (final e in _cells.entries)
        if (e.key.$1 >= widget.channels.length || e.key.$2 >= _cellCount(e.key.$1))
          if (e.value.parent == null) e.key,
    ];
    for (final key in gone) {
      _cells.remove(key)?.dispose();
    }
  }

  void _schedulePrune() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _pruneCells();
      })
      ..scheduleFrame();
  }

  /// Number of cell focus nodes held (tests).
  @visibleForTesting
  int get cellNodeCount => _cells.length;

  void _onSchedule() {
    if (!mounted) return;
    setState(_ensureSelection);
    _schedulePrune();
  }

  /// The preview follows the clock: a time boundary moves it to the next
  /// program (unless the D-pad picked one).
  void _onNow() {
    if (mounted) _ensureSelection();
  }

  /// Without a focus yet the preview shows the first channel's current
  /// program; a selection whose channel left the list falls back to it. As
  /// the clock moves and the data arrives or changes, the preview is brought
  /// up to date: an unfocused preview follows the current program, a focused
  /// one keeps its airing (re-resolved in the new data).
  void _ensureSelection() {
    final channels = widget.channels;
    if (channels.isEmpty) {
      _selection.value = null;
      return;
    }
    final current = _selection.value;
    final live = current == null ? null : channels.where((c) => c.key == current.channel.key).firstOrNull;
    final channel = live ?? channels.first;
    if (live == null) _focusDriven = false;
    final programs = widget.schedule.programsFor(channel);
    final focused = current?.program;
    LiveTvProgram? program;
    if (live != null && _focusDriven && focused != null) {
      program = programs.where((p) => p.beginsAt == focused.beginsAt && p.title == focused.title).firstOrNull;
      if (program == null) _focusDriven = false;
    }
    if (!_focusDriven) {
      program = widget.schedule.currentFor(channel, widget.now.value) ?? programs.where(_hasTimes).firstOrNull;
    }
    if (current != null && live != null && identical(current.program, program) && current.channel.key == channel.key) {
      return;
    }
    _selection.value = _Selection(channel, program);
  }

  static bool _hasTimes(LiveTvProgram p) => p.beginsAt != null && p.endsAt != null;

  // ----------------------------------------------------------------- focus ---

  /// The D-pad into the page: "Ver en vivo", else the chips, else the guide.
  bool focusInitial() {
    for (final node in [_watchNode, _retryNode, if (_chipNodes.isNotEmpty) _chipNodes[_selectedChip()]]) {
      if (node.context != null && node.canRequestFocus) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  /// Whether the D-pad is anywhere on the page.
  bool get hasFocus =>
      _watchNode.hasFocus ||
      _recordNode.hasFocus ||
      _retryNode.hasFocus ||
      _chipNodes.any((n) => n.hasFocus) ||
      _cells.values.any((n) => n.hasFocus);

  int _selectedChip() {
    final index = widget.categories.indexWhere((c) => c.selected);
    return index < 0 ? 0 : index;
  }

  void _focusChips() {
    if (_chipNodes.isEmpty) return;
    _chipNodes[_selectedChip()].requestFocus();
  }

  void _focusGuide() {
    final count = widget.channels.length;
    if (count == 0) return;
    // The remembered row (every channel has a cell, even without programs).
    final row = _lastCell.$1.clamp(0, count - 1);
    if (row != _lastCell.$1) _anchor = null;
    _focusCell(row, row == _lastCell.$1 ? _lastCell.$2 : _colAt(row, widget.now.value));
  }

  /// The cells of a row: its programs, or the one "no programs" cell that
  /// still tunes the channel.
  int _cellCount(int row) => math.max(1, _programsOf(row).length);

  /// Programs of a row, those that overlap the window.
  List<LiveTvProgram> _programsOf(int row) {
    final channel = widget.channels[row];
    final start = widget.schedule.startEpoch, end = widget.schedule.endEpoch;
    return [
      for (final program in widget.schedule.programsFor(channel))
        if (program.beginsAt != null && program.endsAt != null && program.endsAt! > start && program.beginsAt! < end)
          program,
    ];
  }

  void _focusCell(int row, int col, {int tries = 0}) {
    if (row < 0 || row >= widget.channels.length) return;
    final c = col.clamp(0, _cellCount(row) - 1);
    final node = _cellNode(row, c);
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
      return;
    }
    if (tries >= 4 || !_rows.hasClients) return;
    final position = _rows.position;
    _rows.jumpTo(
      (row * KTvGuideMetrics.rowHeight - position.viewportDimension * 0.4).clamp(0.0, position.maxScrollExtent),
    );
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _focusCell(row, c, tries: tries + 1);
      })
      ..scheduleFrame();
  }

  /// The program of [row] under x position [centerEpoch] (seconds), else the
  /// nearest.
  int _colAt(int row, int centerEpoch) {
    final cells = _programsOf(row);
    var best = 0;
    var bestDistance = 1 << 60;
    for (var i = 0; i < cells.length; i++) {
      final begins = cells[i].beginsAt!, ends = cells[i].endsAt!;
      final distance = centerEpoch < begins ? begins - centerEpoch : (centerEpoch >= ends ? centerEpoch - ends : 0);
      if (distance < bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  KeyEventResult _onCellKey(int row, int col, KeyEvent event) {
    final cells = _programsOf(row);
    final program = col < cells.length ? cells[col] : null;
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      final next = key == LogicalKeyboardKey.arrowLeft ? col - 1 : col + 1;
      if (next >= 0 && next < cells.length) {
        _anchor = _centerOf(cells[next]);
        _focusCell(row, next);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      final dir = key == LogicalKeyboardKey.arrowUp ? -1 : 1;
      final r = row + dir;
      if (r >= 0 && r < widget.channels.length) {
        _focusCell(r, _colAt(r, _anchor ?? widget.now.value));
      } else if (dir < 0) {
        _focusChips();
      }
      return KeyEventResult.handled;
    }
    if (key.isContextMenuKey && program != null) {
      widget.onProgram(widget.channels[row], program);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The middle of [program] inside the guide window.
  int _centerOf(LiveTvProgram program) =>
      (program.beginsAt!.clamp(widget.schedule.startEpoch, widget.schedule.endEpoch) +
          program.endsAt!.clamp(widget.schedule.startEpoch, widget.schedule.endEpoch)) ~/
      2;

  void _selectCell(int row, int col) {
    final cells = _programsOf(row);
    if (row >= widget.channels.length || col >= _cellCount(row)) return;
    _lastCell = (row, col);
    _focusDriven = true;
    final next = _Selection(widget.channels[row], col < cells.length ? cells[col] : null);
    final current = _selection.value;
    if (current?.program != next.program || current?.channel.key != next.channel.key) _selection.value = next;
  }

  void _activateCell(int row, int col) {
    final cells = _programsOf(row);
    final channel = widget.channels[row];
    if (col >= cells.length) {
      // No guide data for the channel: Select still tunes it.
      if (cells.isEmpty) widget.onWatch(channel);
      return;
    }
    final program = cells[col];
    final now = widget.now.value;
    final live = program.beginsAt! <= now && now < program.endsAt!;
    if (live) {
      widget.onWatch(channel);
    } else {
      widget.onProgram(channel, program);
    }
  }

  /// Focuses the guide cell of [channel] (the program [program] when given):
  /// a guide search result.
  void jumpTo(LiveTvChannel channel, {LiveTvProgram? program}) {
    final row = widget.channels.indexWhere((c) => c.key == channel.key);
    if (row < 0) return;
    final programs = _programsOf(row);
    final col = program == null
        ? 0
        : programs.indexWhere((p) => p.beginsAt == program.beginsAt && p.title == program.title);
    _anchor = col < 0 || program == null ? null : _centerOf(programs[col]);
    _focusCell(row, col < 0 ? 0 : col);
  }

  KeyEventResult _onButtonKey(KeyEvent event, {required bool isRecord}) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      widget.onFocusTopBar();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _focusChips();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (isRecord) _watchNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (!isRecord && widget.onRecord != null && _recordNode.context != null) _recordNode.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ----------------------------------------------------------------- build ---

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (widget.errorMessage != null && widget.channels.isEmpty) {
      body = _centered(widget.errorMessage!, retry: true);
    } else if (widget.loading && widget.channels.isEmpty) {
      body = const Center(child: KLoader(size: 40));
    } else if (widget.channels.isEmpty && widget.categories.isEmpty) {
      body = _centered(widget.emptyMessage ?? t.liveTv.noChannels);
    } else {
      body = _board(context);
    }
    return SizedBox(width: KTv.designWidth, height: _canvasHeight(context), child: body);
  }

  /// Height of the [KTvCanvas] this page sits in (1080 on the design).
  double _canvasHeight(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return h.isFinite && h > 0 ? h : KTv.designHeight;
  }

  Widget _centered(String text, {bool retry = false}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: KText.title.copyWith(fontSize: 30), textAlign: TextAlign.center),
          if (retry) ...[
            const SizedBox(height: 24),
            KTvFocusable(
              focusNode: _retryNode,
              scrollIntoView: false,
              borderRadius: BorderRadius.circular(28),
              onSelect: widget.onRetry,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  widget.onFocusTopBar();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(28)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                  child: Text(
                    t.common.retry,
                    style: KText.button.copyWith(fontSize: 24, color: const Color(0xFF000000)),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _board(BuildContext context) {
    final categories = widget.categories;
    final specs = <KTvChipSpec>[
      for (final category in categories)
        KTvChipSpec(
          label: category.label,
          icon: category.icon,
          selected: category.selected,
          onSelect: category.onSelect,
        ),
      KTvChipSpec(
        label: t.liveTv.searchGuide,
        icon: Symbols.search_rounded,
        trailing: true,
        onSelect: widget.onSearchGuide,
      ),
      if (widget.guideFailed && widget.onRetryGuide != null)
        KTvChipSpec(
          label: t.common.retry,
          icon: Symbols.refresh_rounded,
          trailing: true,
          onSelect: () {
            // The chip leaves when the retry lands: keep the D-pad on the chips.
            _chipNodes[_selectedChip()].requestFocus();
            widget.onRetryGuide!();
          },
        ),
    ];
    return Stack(
      children: [
        Positioned(
          left: KTv.padH,
          top: 140,
          right: KTv.padH,
          height: 315,
          child: ValueListenableBuilder<_Selection?>(
            valueListenable: _selection,
            builder: (context, selection, _) => _Preview(
              selection: selection,
              now: widget.now,
              client: selection == null ? null : widget.clientFor(selection.channel),
              isRecording: widget.isRecording,
              watchNode: _watchNode,
              recordNode: _recordNode,
              canRecord: widget.onRecord != null,
              onWatch: () {
                final channel = selection?.channel;
                if (channel != null) widget.onWatch(channel);
              },
              onRecord: () {
                final channel = selection?.channel, program = selection?.program;
                if (channel != null && program != null) widget.onRecord?.call(channel, program);
              },
              onKey: _onButtonKey,
            ),
          ),
        ),
        Positioned(
          left: KTv.padH,
          right: KTv.padH,
          top: 492,
          child: KTvChipRow(
            chips: specs,
            nodes: [for (var i = 0; i < specs.length; i++) _chipNode(i)],
            height: 48,
            onUp: () {
              if (_watchNode.context != null) {
                _watchNode.requestFocus();
              } else {
                widget.onFocusTopBar();
              }
            },
            onDown: _focusGuide,
          ),
        ),
        Positioned(
          left: KTvGuideMetrics.panelLeft,
          top: KTvGuideMetrics.panelTop,
          width: KTvGuideMetrics.panelWidth,
          height: KTvGuideMetrics.panelHeightFor(_canvasHeight(context)),
          child: _guide(context),
        ),
      ],
    );
  }

  double _px(int epoch) {
    final start = widget.schedule.startEpoch, end = widget.schedule.endEpoch;
    return (epoch.clamp(start, end) - start) / (end - start) * KTvGuideMetrics.timelineWidth;
  }

  Widget _guide(BuildContext context) {
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final schedule = widget.schedule;
    final slots = <Widget>[];
    for (var epoch = schedule.startEpoch; epoch < schedule.endEpoch; epoch += 3600) {
      slots.add(
        Positioned(
          left: KTvGuideMetrics.channelColumn + _px(epoch) + 10,
          top: 0,
          height: KTvGuideMetrics.headerHeight,
          child: Center(
            child: Text(
              formatClockTime(DateTime.fromMillisecondsSinceEpoch(epoch * 1000), is24Hour: is24h),
              style: KText.callout.copyWith(fontSize: 19, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: KColors.surface,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: KTvGuideMetrics.headerHeight,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: KColors.hairline)),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 20,
                      top: 0,
                      height: KTvGuideMetrics.headerHeight,
                      child: Center(
                        child: ValueListenableBuilder<int>(
                          valueListenable: widget.now,
                          builder: (context, now, _) => Text(
                            '${t.liveTv.today} · ${formatClockTime(DateTime.fromMillisecondsSinceEpoch(now * 1000), is24Hour: is24h)}',
                            style: KText.callout.copyWith(fontSize: 19, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                    ...slots,
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: KTvGuideMetrics.headerHeight,
              right: 0,
              bottom: 0,
              child: Stack(
                children: [
                  ListView.builder(
                    controller: _rows,
                    padding: EdgeInsets.zero,
                    itemExtent: KTvGuideMetrics.rowHeight,
                    addAutomaticKeepAlives: false,
                    addSemanticIndexes: false,
                    itemCount: widget.channels.length,
                    itemBuilder: (context, row) => _row(context, row),
                  ),
                  // The now line.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ValueListenableBuilder<int>(
                        valueListenable: widget.now,
                        builder: (context, now, _) {
                          if (now < schedule.startEpoch || now > schedule.endEpoch) return const SizedBox.shrink();
                          return Stack(
                            children: [
                              Positioned(
                                left: KTvGuideMetrics.channelColumn + _px(now),
                                top: 0,
                                bottom: 0,
                                width: 2,
                                child: const ColoredBox(color: Color(0xFFFFFFFF)),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int row) {
    final channel = widget.channels[row];
    final programs = _programsOf(row);
    final now = widget.now.value;
    final (light, dark) = kChannelColors(channel);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x12FFFFFF))),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 20,
            top: 0,
            bottom: 0,
            width: KTvGuideMetrics.channelColumn - 20,
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [light, dark]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: Text(
                        kChannelMark(channel),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: KText.button.copyWith(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KText.button.copyWith(fontSize: 21, fontWeight: FontWeight.w700),
                      ),
                      if (channel.number != null)
                        Text(
                          t.liveTv.channelNumber(number: channel.number!),
                          maxLines: 1,
                          style: KText.callout.copyWith(fontSize: 16, color: KColors.textTertiary),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // The focused cell is built last (painted on top); keys keep each cell's state when the order changes.
          Positioned.fill(
            child: ValueListenableBuilder<(int, int)?>(
              valueListenable: _focusedCell,
              builder: (context, focused, _) {
                final top = focused != null && focused.$1 == row && focused.$2 < programs.length ? focused.$2 : -1;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (programs.isEmpty) _emptyCell(row, channel),
                    for (var col = 0; col < programs.length; col++)
                      if (col != top) _cell(context, row, col, programs[col], now, channel),
                    if (top >= 0) _cell(context, row, top, programs[top], now, channel),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// A channel with no guide data: one cell across the row, so the D-pad
  /// reaches it and Select tunes it.
  Widget _emptyCell(int row, LiveTvChannel channel) {
    return Positioned(
      key: const ValueKey(0),
      left: KTvGuideMetrics.channelColumn + 2,
      top: 6,
      width: KTvGuideMetrics.timelineWidth - 6,
      height: 68,
      child: KTvFocusable(
        focusNode: _cellNode(row, 0),
        scrollIntoView: false,
        scale: 1.01,
        shadow: false,
        borderRadius: BorderRadius.circular(12),
        semanticLabel: channel.displayName,
        onSelect: () => _activateCell(row, 0),
        onFocusChange: (focused) {
          if (focused) {
            _focusedCell.value = (row, 0);
            _selectCell(row, 0);
          }
        },
        onKeyEvent: (_, event) => _onCellKey(row, 0, event),
        child: DecoratedBox(
          decoration: BoxDecoration(color: const Color(0x0DFFFFFF), borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.guideFailed ? t.errors.unableToLoad(context: t.liveTv.title) : t.liveTv.noPrograms,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KText.callout.copyWith(fontSize: 18, color: KColors.textSecondary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, int row, int col, LiveTvProgram program, int now, LiveTvChannel channel) {
    final begins = program.beginsAt!, ends = program.endsAt!;
    final left = KTvGuideMetrics.channelColumn + _px(begins) + (begins <= widget.schedule.startEpoch ? 2 : 0);
    final right = KTvGuideMetrics.channelColumn + _px(ends) - 4;
    final width = (right - left).clamp(24.0, KTvGuideMetrics.panelWidth);
    final live = begins <= now && now < ends;
    final subtitle = program.grandparentTitle != null ? program.title : program.type;
    return Positioned(
      key: ValueKey(col),
      left: left,
      top: 6,
      width: width,
      height: 68,
      child: KTvFocusable(
        focusNode: _cellNode(row, col),
        scrollIntoView: false,
        scale: 1.03,
        // The cell fill is translucent: a shadow under it shows as a dark box.
        shadow: false,
        borderRadius: BorderRadius.circular(12),
        semanticLabel: program.displayTitle,
        onSelect: () => _activateCell(row, col),
        onFocusChange: (focused) {
          if (focused) {
            _focusedCell.value = (row, col);
            _selectCell(row, col);
          }
        },
        onKeyEvent: (_, event) => _onCellKey(row, col, event),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: live ? const Color(0x33FFFFFF) : const Color(0x17FFFFFF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  program.grandparentTitle ?? program.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KText.button.copyWith(fontSize: 20, fontWeight: FontWeight.w700, height: 1.15),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KText.callout.copyWith(fontSize: 16, color: KColors.textSecondary, height: 1.15),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The program on top of the board: artwork with the EN VIVO badge and
/// progress, and next to it the channel, title, time, summary and buttons.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.selection,
    required this.now,
    required this.client,
    required this.isRecording,
    required this.watchNode,
    required this.recordNode,
    required this.canRecord,
    required this.onWatch,
    required this.onRecord,
    required this.onKey,
  });

  final _Selection? selection;
  final ValueListenable<int> now;
  final MediaServerClient? client;
  final bool Function(LiveTvProgram program) isRecording;
  final FocusNode watchNode;
  final FocusNode recordNode;
  final bool canRecord;
  final VoidCallback onWatch;
  final VoidCallback onRecord;
  final KeyEventResult Function(KeyEvent event, {required bool isRecord}) onKey;

  @override
  Widget build(BuildContext context) {
    final selection = this.selection;
    if (selection == null) return const SizedBox.shrink();
    final channel = selection.channel;
    final program = selection.program;
    final is24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final start = program?.startTime, end = program?.endTime;
    final time = start == null
        ? null
        : end == null
        ? formatClockTime(start, is24Hour: is24h)
        : '${formatClockTime(start, is24Hour: is24h)} – ${formatClockTime(end, is24Hour: is24h)}';
    final (light, dark) = kChannelColors(channel);
    final art = program == null ? (channel.art ?? channel.thumb) : kProgramImage(program, channel);
    final subtitle = program == null
        ? null
        : program.grandparentTitle != null
        ? program.displayTitle
        : program.type;
    final recording = program != null && isRecording(program);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 560,
          height: 315,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: ValueListenableBuilder<int>(
              valueListenable: now,
              builder: (context, nowEpoch, _) {
                // A program without times is neither live nor has a progress bar.
                final begins = program?.beginsAt, ends = program?.endsAt;
                final live = begins != null && ends != null && begins <= nowEpoch && nowEpoch < ends;
                final progress = begins != null && ends != null && live && ends > begins
                    ? (nowEpoch - begins) / (ends - begins)
                    : 0.0;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFF111113)),
                    if (art != null && client != null)
                      RepaintBoundary(
                        child: OptimizedMediaImage(
                          client: client,
                          imagePath: art,
                          width: 560,
                          height: 315,
                          fadeInDuration: const Duration(milliseconds: 120),
                          placeholder: (_, _) => const PlaceholderContainer(),
                          errorWidget: (_, _, _) => const PlaceholderContainer(),
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.35, 1],
                          colors: [Color(0x59000000), Color(0x00000000), Color(0xCC000000)],
                        ),
                      ),
                    ),
                    if (live)
                      Positioned(
                        left: 18,
                        top: 18,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: KColors.live, borderRadius: BorderRadius.circular(8)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const DecoratedBox(
                                  decoration: BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle),
                                  child: SizedBox.square(dimension: 9),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  t.liveTv.live,
                                  style: KText.button.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (live)
                      Positioned(
                        left: 18,
                        right: 18,
                        bottom: 16,
                        height: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: KColors.progressTrack,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: progress.clamp(0.0, 1.0),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: KColors.progressFill,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 36),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [light, dark]),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: SizedBox.square(
                      dimension: 56,
                      child: Center(
                        child: Text(
                          kChannelMark(channel),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: KText.button.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(
                      [
                        channel.displayName,
                        if (channel.number != null) t.liveTv.channelNumber(number: channel.number!),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KText.callout.copyWith(fontSize: 24, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                program?.grandparentTitle ?? program?.title ?? channel.displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KText.largeTitle.copyWith(
                  fontSize: 56,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -2,
                  height: 1.02,
                ),
              ),
              if (time != null || subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    [?time, if (subtitle != null && subtitle.isNotEmpty) subtitle].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KText.callout.copyWith(fontSize: 24),
                  ),
                ),
              // The summary takes whatever room the title block leaves above the
              // buttons: two lines when they fit, fewer (down to none) when a long
              // title leaves less, so the column never overflows the 315 pt preview.
              Expanded(
                child: program?.summary == null || program!.summary!.isEmpty
                    ? const SizedBox.shrink()
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          const topGap = 10.0;
                          final lineHeight = MediaQuery.textScalerOf(context).scale(22) * 1.3;
                          final lines = ((constraints.maxHeight - topGap) / lineHeight).floor().clamp(0, 2);
                          if (lines == 0) return const SizedBox.shrink();
                          return Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Padding(
                              padding: const EdgeInsets.only(top: topGap),
                              child: Text(
                                program.summary!,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: KText.callout.copyWith(fontSize: 22, color: KColors.textTertiary, height: 1.3),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Row(
                children: [
                  KTvFocusable(
                    focusNode: watchNode,
                    scrollIntoView: false,
                    borderRadius: BorderRadius.circular(32),
                    onSelect: onWatch,
                    onKeyEvent: (_, event) => onKey(event, isRecord: false),
                    child: _Pill(
                      icon: Symbols.play_arrow_rounded,
                      label: t.liveTv.watchLive,
                      background: const Color(0xFFFFFFFF),
                      foreground: const Color(0xFF000000),
                      filled: true,
                    ),
                  ),
                  if (canRecord) ...[
                    const SizedBox(width: 16),
                    KTvFocusable(
                      focusNode: recordNode,
                      scrollIntoView: false,
                      borderRadius: BorderRadius.circular(32),
                      onSelect: onRecord,
                      onKeyEvent: (_, event) => onKey(event, isRecord: true),
                      child: _Pill(
                        icon: Symbols.fiber_manual_record_rounded,
                        label: recording ? t.liveTv.manageRecording : t.liveTv.record,
                        background: const Color(0xD93C3C42),
                        foreground: KColors.text,
                        filled: false,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.filled,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(32)),
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: filled ? 40 : 34),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 30, fill: 1, color: filled ? foreground : KColors.live),
              const SizedBox(width: 12),
              Text(
                label,
                style: KText.button.copyWith(
                  fontSize: filled ? 24 : 22,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
