import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../models/download_models.dart';
import '../../../models/download_summary.dart';
import '../../../screens/downloads/downloads_page.dart' show downloadDetailLine;
import '../../../utils/download_eta.dart';
import '../../../utils/download_format.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_list.dart';
import '../tv_menu.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';

/// Tabs of [KTvDownloadsPage].
enum KTvDownloadsTab { movies, shows, music, manage }

/// Kinora TV Downloads page: 10-foot chip bar (`Movies`, `TV Shows`, `Music`,
/// `Manage`, plus Sync Rules and optional Retry Failed), flat 6-column poster
/// grids for offline playback, and a TV list group for managing downloads.
class KTvDownloadsPage extends StatefulWidget {
  const KTvDownloadsPage({
    super.key,
    this.initialTab = KTvDownloadsTab.movies,
    required this.movies,
    required this.shows,
    required this.musicAlbums,
    required this.downloads,
    required this.metadata,
    required this.localArtworkFor,
    required this.onOpenItem,
    required this.onOpenAlbum,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onDelete,
    required this.onSyncRules,
    this.onRetryAllFailed,
    required this.onFocusTopBar,
    this.onPlayGroup,
    this.groups,
    this.summaryOf,
    this.heldForNetwork = false,
  });

  final KTvDownloadsTab initialTab;
  final List<MediaItem> movies;
  final List<MediaItem> shows;
  final List<MediaItem> musicAlbums;
  final Map<String, DownloadProgress> downloads;
  final Map<String, MediaItem> metadata;
  final String? Function(MediaItem item) localArtworkFor;
  final void Function(MediaItem item) onOpenItem;
  final void Function(MediaItem album) onOpenAlbum;
  final void Function(String globalKey) onPause;
  final void Function(String globalKey) onResume;
  final void Function(String globalKey) onRetry;

  /// Asks and deletes the whole row: a movie, a series or an album.
  final void Function(DownloadGroup group) onDelete;
  final VoidCallback onSyncRules;
  final VoidCallback? onRetryAllFailed;
  final VoidCallback onFocusTopBar;

  /// Plays what is on the device of a row. Null: opens its page.
  final void Function(DownloadGroup group)? onPlayGroup;

  /// Movies, series and albums of the Manage tab. Null: grouped here from
  /// [downloads] and [metadata].
  final List<DownloadGroup>? groups;

  /// Counts, bytes and progress of a group. Null: computed from [downloads].
  /// The host passes the provider's, which smooths the speed.
  final DownloadSummary Function(DownloadGroup group)? summaryOf;

  /// Running downloads wait for a connection (offline, or Wi-Fi only).
  final bool heldForNetwork;

  @override
  State<KTvDownloadsPage> createState() => KTvDownloadsPageState();
}

class KTvDownloadsPageState extends State<KTvDownloadsPage> {
  final List<FocusNode> _chipNodes = [];
  final List<FocusNode> _manageNodes = [];
  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey<KTvFocusGridState>();

  late KTvDownloadsTab _tab = widget.initialTab;

  /// Ticks once a second while a download runs on the Manage tab. Rows follow
  /// it, not the provider: the Fire TV redraws the whole window on any
  /// change, so the progress repaints at most once a second.
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  Timer? _timer;
  List<DownloadGroup>? _groupsCache;
  Object? _groupsFor;

  List<DownloadGroup> get _groups {
    final given = widget.groups;
    if (given != null) return given;
    if (_groupsCache == null || !identical(_groupsFor, widget.downloads)) {
      _groupsFor = widget.downloads;
      _groupsCache = groupDownloads(downloads: widget.downloads, metadata: widget.metadata);
    }
    return _groupsCache!;
  }

  DownloadSummary _summary(DownloadGroup group) =>
      widget.summaryOf?.call(group) ?? summarizeGroup(group, widget.downloads);

  /// Stops with the page out of sight (another tab, a film on top): each tick
  /// would redraw the window under it.
  void _syncTimer() {
    final need =
        (_tickers?.value.enabled ?? true) && _tab == KTvDownloadsTab.manage && _groups.any((g) => _summary(g).isActive);
    if (need && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick.value++);
    } else if (!need && _timer != null) {
      _timer!.cancel();
      _timer = null;
    }
  }

  ValueListenable<TickerModeData>? _tickers;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Listened to rather than depended on: a film on top must not rebuild the page.
    final tickers = TickerMode.getValuesNotifier(context);
    if (!identical(tickers, _tickers)) {
      _tickers?.removeListener(_syncTimer);
      _tickers = tickers..addListener(_syncTimer);
    }
    _syncTimer();
  }

  FocusNode _chipNode(int index) {
    while (_chipNodes.length <= index) {
      _chipNodes.add(FocusNode(debugLabel: 'ktv-downloads-chip-${_chipNodes.length}'));
    }
    return _chipNodes[index];
  }

  FocusNode _manageNode(int index) {
    while (_manageNodes.length <= index) {
      _manageNodes.add(FocusNode(debugLabel: 'ktv-downloads-manage-${_manageNodes.length}'));
    }
    return _manageNodes[index];
  }

  @override
  void dispose() {
    _tickers?.removeListener(_syncTimer);
    _timer?.cancel();
    _tick.dispose();
    for (final node in _chipNodes) {
      node.dispose();
    }
    for (final node in _manageNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _selectTab(KTvDownloadsTab tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
    _syncTimer();
  }

  void _focusChips() => _chipNode(_tab.index).requestFocus();

  /// Focuses the active tab chip so Up reaches the TV top bar and Down enters
  /// the grid or manage list.
  bool focusInitial() {
    final node = _chipNode(_tab.index);
    if (node.context == null) return false;
    node.requestFocus();
    return true;
  }

  void _focusContent() {
    if (_tab == KTvDownloadsTab.manage) {
      if (_manageNodes.isNotEmpty && _manageNodes.first.context != null) {
        _manageNodes.first.requestFocus();
      }
      return;
    }
    _gridKey.currentState?.focusInitial();
  }

  /// Running first, then waiting, stopped, failed, and what is stored last.
  List<DownloadGroup> _sortedGroups() {
    int rank(DownloadGroupState state) => switch (state) {
      DownloadGroupState.downloading => 0,
      DownloadGroupState.queued => 1,
      DownloadGroupState.paused => 2,
      DownloadGroupState.failed => 3,
      DownloadGroupState.completed => 4,
    };
    final list = [..._groups];
    final ranks = {for (final g in list) g.key: rank(_summary(g).state)};
    list.sort((a, b) {
      final r = ranks[a.key]!.compareTo(ranks[b.key]!);
      return r != 0 ? r : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return list;
  }

  List<String> _leavesIn(DownloadGroup group, Set<DownloadStatus> statuses) => [
    for (final k in group.leafKeys)
      if (statuses.contains(widget.downloads[k]?.status)) k,
  ];

  Future<void> _openManageMenu(DownloadGroup group) async {
    final summary = _summary(group);
    final running = _leavesIn(group, {DownloadStatus.downloading, DownloadStatus.queued}).isNotEmpty;
    final stopped = _leavesIn(group, {DownloadStatus.paused, DownloadStatus.partial}).isNotEmpty;
    final failed = _leavesIn(group, {DownloadStatus.failed}).isNotEmpty;
    final item = group.item;
    final canOpen = summary.itemsDone > 0 && (item != null || widget.onPlayGroup != null);
    final entries = <KTvMenuEntry<String>>[
      if (canOpen) KTvMenuEntry(value: 'open', label: t.common.play, icon: Symbols.play_arrow_rounded),
      if (running) KTvMenuEntry(value: 'pause', label: t.common.pause, icon: Symbols.pause_rounded),
      if (stopped) KTvMenuEntry(value: 'resume', label: t.common.resume, icon: Symbols.play_arrow_rounded),
      if (failed) KTvMenuEntry(value: 'retry', label: t.common.retry, icon: Symbols.refresh_rounded),
      if (item != null && group.kind != DownloadGroupKind.album)
        KTvMenuEntry(value: 'view', label: t.downloads.viewTitle, icon: Symbols.info_rounded),
      KTvMenuEntry(value: 'delete', label: t.downloads.deleteDownload, icon: Symbols.delete_rounded),
    ];
    final action = await showKTvMenu<String>(context, title: group.title, entries: entries);
    if (!mounted) return;
    _ensureManageFocusAfterFrame();
    if (action == null) return;
    switch (action) {
      case 'pause':
        _leavesIn(group, {DownloadStatus.downloading, DownloadStatus.queued}).forEach(widget.onPause);
      case 'resume':
        _leavesIn(group, {DownloadStatus.paused, DownloadStatus.partial}).forEach(widget.onResume);
      case 'retry':
        _leavesIn(group, {DownloadStatus.failed}).forEach(widget.onRetry);
      case 'delete':
        widget.onDelete(group);
      case 'open':
        if (widget.onPlayGroup != null) {
          widget.onPlayGroup!(group);
        } else if (group.kind == DownloadGroupKind.album) {
          widget.onOpenAlbum(item!);
        } else {
          widget.onOpenItem(item!);
        }
      case 'view':
        widget.onOpenItem(item!);
    }
  }

  @override
  void didUpdateWidget(KTvDownloadsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
    // A row can leave the Manage list (a deleted or cancelled download) while
    // it holds focus; without this the D-pad would be left on nothing.
    if (_tab == KTvDownloadsTab.manage && _manageNodes.any((n) => n.hasFocus)) _ensureManageFocusAfterFrame();
  }

  void _ensureManageFocusAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _tab != KTvDownloadsTab.manage) return;
      if (_manageNodes.any((n) => n.hasFocus) || _chipNodes.any((n) => n.hasFocus)) return;
      final count = _groups.length;
      for (var i = count - 1; i >= 0; i--) {
        final node = _manageNode(i);
        if (node.context != null) {
          node.requestFocus();
          return;
        }
      }
      _focusChips();
    });
  }

  Widget _header(BuildContext context) {
    final specs = <KTvChipSpec>[
      KTvChipSpec(
        label: t.downloads.movies,
        selected: _tab == KTvDownloadsTab.movies,
        onSelect: () => _selectTab(KTvDownloadsTab.movies),
      ),
      KTvChipSpec(
        label: t.downloads.tvShows,
        selected: _tab == KTvDownloadsTab.shows,
        onSelect: () => _selectTab(KTvDownloadsTab.shows),
      ),
      KTvChipSpec(
        label: t.downloads.music,
        selected: _tab == KTvDownloadsTab.music,
        onSelect: () => _selectTab(KTvDownloadsTab.music),
      ),
      KTvChipSpec(
        label: t.downloads.manage,
        selected: _tab == KTvDownloadsTab.manage,
        onSelect: () => _selectTab(KTvDownloadsTab.manage),
      ),
      if (widget.onRetryAllFailed != null)
        KTvChipSpec(
          icon: Symbols.refresh_rounded,
          label: t.downloads.retryFailed,
          trailing: true,
          onSelect: widget.onRetryAllFailed,
        ),
      KTvChipSpec(
        icon: Symbols.rule_settings_rounded,
        label: t.downloads.activeSyncRules,
        trailing: true,
        onSelect: widget.onSyncRules,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(KTv.padH, 150, KTv.padH, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          KTvPageTitle(t.downloads.title),
          const SizedBox(height: 22),
          KTvChipRow(
            chips: specs,
            nodes: [for (var i = 0; i < specs.length; i++) _chipNode(i)],
            onUp: widget.onFocusTopBar,
            onDown: _focusContent,
          ),
        ],
      ),
    );
  }

  Widget _emptyState(IconData icon) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 72, color: KColors.textTertiary),
            const SizedBox(height: 20),
            Text(t.downloads.noDownloads, style: KText.title.copyWith(fontSize: 30), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              t.downloads.noDownloadsDescription,
              style: KText.callout.copyWith(fontSize: 22, color: KColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, List<MediaItem> items, {required bool square}) {
    if (items.isEmpty) {
      return _emptyState(square ? Symbols.music_note_rounded : Symbols.download_rounded);
    }
    const columns = KTv.gridColumns;
    const gap = KTv.cardGap;
    const cellW = (KTv.designWidth - 2 * KTv.padH - (columns - 1) * gap) / columns;
    final artH = square ? cellW : cellW * 1.5;

    return KTvFocusGrid(
      key: _gridKey,
      itemCount: items.length,
      columns: columns,
      cellHeight: artH + KTv.captionHeight,
      crossSpacing: gap,
      mainSpacing: 36,
      onTopBoundary: _focusChips,
      itemBuilder: (context, index, node) {
        final item = items[index];
        return Align(
          alignment: Alignment.topLeft,
          child: KTvMediaCard(
            key: ValueKey('${item.globalKey}#$_tab'),
            item: item,
            client: null,
            localFilePath: widget.localArtworkFor(item),
            focusNode: node,
            width: cellW,
            height: artH,
            square: square,
            label: true,
            onSelect: () => square ? widget.onOpenAlbum(item) : widget.onOpenItem(item),
          ),
        );
      },
    );
  }

  Widget _manageList() {
    final groups = _sortedGroups();
    if (groups.isEmpty) return _emptyState(Symbols.download_rounded);

    return ListView(
      padding: const EdgeInsets.fromLTRB(KTv.padH, 16, KTv.padH, KTv.padV * 2),
      children: [
        KTvListGroup(
          color: KTvList.pageGroup,
          children: [for (var i = 0; i < groups.length; i++) _buildManageRow(groups[i], i)],
        ),
      ],
    );
  }

  Widget _buildManageRow(DownloadGroup group, int index) {
    final summary = _summary(group);
    final first = group.leaves.isEmpty ? null : group.leaves.first;
    final item = group.item;
    final thumb = switch (group.kind) {
      DownloadGroupKind.movie => item?.thumbPath,
      DownloadGroupKind.series => item?.thumbPath ?? first?.grandparentThumbPath,
      DownloadGroupKind.album => item?.thumbPath ?? first?.parentThumbPath ?? first?.thumbPath,
    };
    final art = item ?? first;
    final local = art == null ? null : widget.localArtworkFor(art);
    final square = group.kind == DownloadGroupKind.album;
    const thumbH = 84.0;
    final thumbW = square ? thumbH : 56.0;
    return KTvListRow(
      key: ValueKey('ktv-download-row-${group.key}'),
      focusNode: _manageNode(index),
      height: 108,
      semanticLabel: group.title,
      onKeyEvent: index == 0
          ? (_, event) {
              if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                _focusChips();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            }
          : null,
      onSelect: () => unawaited(_openManageMenu(group)),
      child: Row(
        children: [
          // One column for posters and square covers, so titles line up.
          SizedBox(
            width: thumbH,
            height: thumbH,
            child: Center(
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(6)),
                child: SizedBox(
                  width: thumbW,
                  height: thumbH,
                  child: OptimizedMediaImage.poster(
                    client: null,
                    imagePath: thumb,
                    localFilePath: local,
                    width: thumbW,
                    height: thumbH,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 27, fontWeight: FontWeight.w600, height: 1.2),
                ),
                const SizedBox(height: 4),
                Builder(
                  builder: (context) => Text(
                    downloadDetailLine(group, summary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      height: 1.3,
                      color: DefaultTextStyle.of(context).style.color?.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
          _TvStateCell(group: group, summaryOf: _summary, tick: _tick, held: widget.heldForNetwork, initial: summary),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    return switch (_tab) {
      KTvDownloadsTab.movies => _grid(context, widget.movies, square: false),
      KTvDownloadsTab.shows => _grid(context, widget.shows, square: false),
      KTvDownloadsTab.music => _grid(context, widget.musicAlbums, square: true),
      KTvDownloadsTab.manage => _manageList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: KColors.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          const SizedBox(height: 22),
          Expanded(child: _content(context)),
        ],
      ),
    );
  }
}

/// The right end of a Manage row: the state in words and a thin bar. It follows
/// the page's one-second tick instead of every progress event, inside its own
/// repaint boundary.
class _TvStateCell extends StatefulWidget {
  const _TvStateCell({
    required this.group,
    required this.summaryOf,
    required this.tick,
    required this.held,
    required this.initial,
  });

  final DownloadGroup group;
  final DownloadSummary Function(DownloadGroup group) summaryOf;
  final ValueListenable<int> tick;
  final bool held;
  final DownloadSummary initial;

  @override
  State<_TvStateCell> createState() => _TvStateCellState();
}

class _TvStateCellState extends State<_TvStateCell> {
  final TimeLeftStabilizer _stabilizer = TimeLeftStabilizer();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 260,
        child: ValueListenableBuilder<int>(
          valueListenable: widget.tick,
          builder: (context, _, _) {
            // The first build uses the row's own summary; ticks read fresh.
            final s = widget.summaryOf(widget.group);
            final state = s.state;
            final waiting = widget.held && s.isActive;
            final color = DefaultTextStyle.of(context).style.color ?? KColors.text;
            final grey = color.withValues(alpha: 0.6);
            if (state == DownloadGroupState.completed) {
              _stabilizer.reset();
              return const SizedBox.shrink();
            }
            final String text;
            final IconData icon;
            if (waiting) {
              _stabilizer.reset();
              (icon, text) = (Symbols.wifi_off_rounded, t.downloads.stateWaiting);
            } else {
              switch (state) {
                case DownloadGroupState.paused:
                  _stabilizer.reset();
                  (icon, text) = (Symbols.pause_circle_rounded, t.downloads.pausedTooltip);
                case DownloadGroupState.queued:
                  _stabilizer.reset();
                  (icon, text) = (Symbols.schedule_rounded, t.downloads.queuedTooltip);
                case DownloadGroupState.failed:
                  _stabilizer.reset();
                  (icon, text) = (Symbols.error_outline_rounded, t.downloads.stateFailed);
                default:
                  final left = _stabilizer.update(s.timeLeft);
                  icon = Symbols.arrow_downward_rounded;
                  text = left != null
                      ? formatDownloadTimeLeft(left)
                      : t.downloads.percent(n: (s.fraction * 100).round());
              }
            }
            final showBar = state != DownloadGroupState.queued && state != DownloadGroupState.failed;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppIcon(icon, size: 22, color: grey),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Inter', fontSize: 20, color: grey),
                      ),
                    ),
                  ],
                ),
                if (showBar) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(3)),
                    child: SizedBox(
                      height: 5,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: color.withValues(alpha: 0.22)),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: s.fraction.clamp(0.0, 1.0),
                            child: ColoredBox(color: waiting || state == DownloadGroupState.paused ? grey : color),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
