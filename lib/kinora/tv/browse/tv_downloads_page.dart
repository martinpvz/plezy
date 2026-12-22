import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../models/download_models.dart';
import '../../../widgets/app_icon.dart';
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
    required this.onCancel,
    required this.onDelete,
    required this.onSyncRules,
    this.onRetryAllFailed,
    required this.onFocusTopBar,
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
  final void Function(String globalKey) onCancel;
  final void Function(String globalKey) onDelete;
  final VoidCallback onSyncRules;
  final VoidCallback? onRetryAllFailed;
  final VoidCallback onFocusTopBar;

  @override
  State<KTvDownloadsPage> createState() => KTvDownloadsPageState();
}

class KTvDownloadsPageState extends State<KTvDownloadsPage> {
  final List<FocusNode> _chipNodes = [];
  final List<FocusNode> _manageNodes = [];
  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey<KTvFocusGridState>();

  late KTvDownloadsTab _tab = widget.initialTab;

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

  List<MapEntry<String, DownloadProgress>> _sortedDownloads() {
    int rank(DownloadStatus status) => switch (status) {
      DownloadStatus.downloading => 0,
      DownloadStatus.queued => 1,
      DownloadStatus.paused => 2,
      DownloadStatus.failed => 3,
      DownloadStatus.cancelled => 4,
      DownloadStatus.partial => 5,
      DownloadStatus.completed => 6,
    };
    final list = widget.downloads.entries.toList()
      ..sort((a, b) => rank(a.value.status).compareTo(rank(b.value.status)));
    return list;
  }

  Future<void> _openManageMenu(String key, DownloadProgress progress) async {
    final item = widget.metadata[key];
    final entries = <KTvMenuEntry<String>>[];
    switch (progress.status) {
      case DownloadStatus.downloading || DownloadStatus.queued:
        entries.add(KTvMenuEntry(value: 'pause', label: t.common.pause, icon: Symbols.pause_rounded));
        entries.add(KTvMenuEntry(value: 'cancel', label: t.common.cancel, icon: Symbols.cancel_rounded));
      case DownloadStatus.paused:
        entries.add(KTvMenuEntry(value: 'resume', label: t.common.resume, icon: Symbols.play_arrow_rounded));
        entries.add(KTvMenuEntry(value: 'cancel', label: t.common.cancel, icon: Symbols.cancel_rounded));
      case DownloadStatus.failed || DownloadStatus.cancelled:
        entries.add(KTvMenuEntry(value: 'retry', label: t.downloads.retryDownload, icon: Symbols.refresh_rounded));
        entries.add(KTvMenuEntry(value: 'delete', label: t.downloads.deleteDownload, icon: Symbols.delete_rounded));
      case DownloadStatus.completed || DownloadStatus.partial:
        if (item != null) {
          entries.add(KTvMenuEntry(value: 'open', label: t.common.play, icon: Symbols.play_arrow_rounded));
        }
        entries.add(KTvMenuEntry(value: 'delete', label: t.downloads.deleteDownload, icon: Symbols.delete_rounded));
    }
    if (entries.isEmpty) return;

    final action = await showKTvMenu<String>(context, title: item?.displayTitle ?? key, entries: entries);
    if (!mounted) return;
    _ensureManageFocusAfterFrame();
    if (action == null) return;
    switch (action) {
      case 'pause':
        widget.onPause(key);
      case 'resume':
        widget.onResume(key);
      case 'retry':
        widget.onRetry(key);
      case 'cancel':
        widget.onCancel(key);
      case 'delete':
        widget.onDelete(key);
      case 'open':
        if (item != null) widget.onOpenItem(item);
    }
  }

  @override
  void didUpdateWidget(KTvDownloadsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A row can leave the Manage list (a deleted or cancelled download) while
    // it holds focus; without this the D-pad would be left on nothing.
    if (_tab == KTvDownloadsTab.manage && _manageNodes.any((n) => n.hasFocus)) _ensureManageFocusAfterFrame();
  }

  void _ensureManageFocusAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _tab != KTvDownloadsTab.manage) return;
      if (_manageNodes.any((n) => n.hasFocus) || _chipNodes.any((n) => n.hasFocus)) return;
      final count = _sortedDownloads().length;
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

  String _statusSubtitle(DownloadProgress progress, MediaItem? item) {
    switch (progress.status) {
      case DownloadStatus.queued:
        return t.downloads.queuedTooltip;
      // The percentage is the row's value at the right edge: say it once.
      case DownloadStatus.downloading:
        return progress.speed > 0
            ? '${t.downloads.downloadingTooltip} · ${progress.speedFormatted}'
            : t.downloads.downloadingTooltip;
      case DownloadStatus.paused:
        return t.downloads.pausedTooltip;
      case DownloadStatus.failed:
        return progress.errorMessage ?? t.common.error;
      case DownloadStatus.cancelled:
        return t.downloads.cancelledDownload;
      case DownloadStatus.partial:
        return t.downloads.partialTooltip;
      case DownloadStatus.completed:
        return item?.year?.toString() ?? '100%';
    }
  }

  IconData _statusIcon(DownloadStatus status) => switch (status) {
    DownloadStatus.queued => Symbols.schedule_rounded,
    DownloadStatus.downloading => Symbols.downloading_rounded,
    DownloadStatus.paused => Symbols.pause_circle_rounded,
    DownloadStatus.failed => Symbols.error_rounded,
    DownloadStatus.cancelled => Symbols.cancel_rounded,
    DownloadStatus.partial => Symbols.incomplete_circle_rounded,
    DownloadStatus.completed => Symbols.download_done_rounded,
  };

  Widget _manageList() {
    final entries = _sortedDownloads();
    if (entries.isEmpty) return _emptyState(Symbols.download_rounded);

    return ListView(
      padding: const EdgeInsets.fromLTRB(KTv.padH, 16, KTv.padH, KTv.padV * 2),
      children: [
        KTvListGroup(
          color: KTvList.pageGroup,
          children: [for (var i = 0; i < entries.length; i++) _buildManageRow(entries[i].key, entries[i].value, i)],
        ),
      ],
    );
  }

  Widget _buildManageRow(String key, DownloadProgress progress, int index) {
    final item = widget.metadata[key];
    return KTvListRow(
      key: ValueKey('ktv-download-row-$key'),
      focusNode: _manageNode(index),
      icon: _statusIcon(progress.status),
      label: item?.displayTitle ?? key,
      subtitle: _statusSubtitle(progress, item),
      // One percentage, at the right edge; a finished, failed or cancelled download has none to show.
      value: switch (progress.status) {
        DownloadStatus.completed || DownloadStatus.failed || DownloadStatus.cancelled => null,
        _ => '${progress.progress}%',
      },
      chevron: true,
      onKeyEvent: index == 0
          ? (_, event) {
              if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                _focusChips();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            }
          : null,
      onSelect: () => unawaited(_openManageMenu(key, progress)),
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
