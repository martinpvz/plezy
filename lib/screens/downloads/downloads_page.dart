import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_action_bar.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../kinora/large_title.dart';
import '../../kinora/phone_layout.dart';
import '../../kinora/sheet.dart';
import '../../kinora/sheet_menu.dart';
import '../../kinora/tokens.dart';
import '../../kinora/desktop/geometry.dart';
import '../../media/ids.dart';
import '../../models/download_models.dart';
import '../../models/download_summary.dart';
import '../../providers/download_provider.dart';
import '../../providers/offline_mode_provider.dart';
import '../../services/download_free_space.dart';
import '../../services/download_storage_service.dart';
import '../../services/settings_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/download_eta.dart';
import '../../utils/download_format.dart';
import '../../utils/sort_key.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import '../../widgets/background_download_warning_banner.dart';
import '../../widgets/optimized_media_image.dart';
import '../libraries/state_messages.dart';

/// What the Downloads page asks its host to do. The host owns navigation and
/// the server lookups (`Resume` and `Retry` need the download's live client).
class DownloadsActions {
  const DownloadsActions({
    required this.view,
    required this.play,
    required this.pause,
    required this.resume,
    required this.retry,
    required this.delete,
    required this.openSyncRules,
  });

  /// Opens the title (movie or show page, an album plays).
  final void Function(DownloadGroup group) view;

  /// Plays what is already on the device.
  final void Function(DownloadGroup group) play;
  final void Function(String globalKey) pause;
  final void Function(String globalKey) resume;
  final void Function(List<String> globalKeys) retry;

  /// Deletes the whole row ([DownloadGroup.key] is the movie, show or album).
  final void Function(DownloadGroup group) delete;
  final VoidCallback openSyncRules;
}

enum _Filter { all, series, movies, music }

/// Downloads on phone, tablet and desktop: a large title with the space used
/// and free under it, chips for what is stored, and one list with artwork.
/// "Descargando" comes first; every row says its state at the right.
///
/// Opens offline: nothing here waits for a server. The list rebuilds only when
/// a notification can change which rows exist ([DownloadProvider.structureVersion]);
/// each row follows its own progress.
class KDownloadsPage extends StatefulWidget {
  const KDownloadsPage({super.key, required this.actions, this.freeBytes});

  final DownloadsActions actions;

  /// Test hook: free bytes of the downloads volume. Defaults to asking `df`.
  final Future<int?> Function()? freeBytes;

  /// Width from which the rows go in two columns.
  static const double twoColumnWidth = 880;

  @override
  State<KDownloadsPage> createState() => KDownloadsPageState();
}

class KDownloadsPageState extends State<KDownloadsPage> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey<FocusableActionBarState> _barKey = GlobalKey<FocusableActionBarState>();
  final GlobalKey _barAnchor = GlobalKey();
  final FocusNode _firstChipNode = FocusNode(debugLabel: 'downloads_first_chip');
  _Filter _filter = _Filter.all;
  int? _freeBytes;

  /// [DownloadProvider.structureVersion] the free space was read at.
  int? _freeFor;
  Timer? _freeTimer;

  /// Reads the free space on the first build and again after downloads start,
  /// finish or go, at most every few seconds: a series queues its episodes one
  /// by one.
  void _syncFree(int version) {
    if (_freeFor == version || _freeTimer != null) return;
    if (_freeFor == null) {
      _freeFor = version;
      unawaited(_loadFree());
      return;
    }
    _freeTimer = Timer(const Duration(seconds: 3), () {
      _freeTimer = null;
      if (!mounted) return;
      _freeFor = context.read<DownloadProvider>().structureVersion;
      unawaited(_loadFree());
    });
  }

  Future<void> _loadFree() async {
    int? free;
    try {
      free = widget.freeBytes != null
          ? await widget.freeBytes!()
          : await freeBytesAt((await DownloadStorageService.instance.getDownloadsDirectory()).path);
    } on Object {
      free = null;
    }
    if (mounted && free != _freeBytes) setState(() => _freeBytes = free);
  }

  @override
  void dispose() {
    _freeTimer?.cancel();
    _scroll.dispose();
    _firstChipNode.dispose();
    super.dispose();
  }

  /// Gives the keyboard / D-pad the page: the first chip.
  bool focusInitial() {
    if (_firstChipNode.context == null) return false;
    _firstChipNode.requestFocus();
    return true;
  }

  static bool _isFailed(DownloadSummary s) => s.state == DownloadGroupState.failed;

  List<DownloadGroup> _visible(List<DownloadGroup> groups) {
    return [
      for (final g in groups)
        if (switch (_filter) {
          _Filter.all => true,
          _Filter.series => g.kind == DownloadGroupKind.series,
          _Filter.movies => g.kind == DownloadGroupKind.movie,
          _Filter.music => g.kind == DownloadGroupKind.album,
        })
          g,
    ];
  }

  @override
  Widget build(BuildContext context) {
    // The list is rebuilt when the rows can change, not on every progress event.
    _syncFree(context.select<DownloadProvider, int>((p) => p.structureVersion));
    final provider = context.read<DownloadProvider>();
    final groups = provider.downloadGroups;

    final summaries = {for (final g in groups) g.key: provider.summaryFor(g)};
    final has = {for (final g in groups) g.kind};
    if (_filter != _Filter.all && !has.contains(_kindOf(_filter))) _filter = _Filter.all;

    final visible = _visible(groups);
    final active = <DownloadGroup>[];
    final stored = <DownloadGroup>[];
    for (final g in visible) {
      (summaries[g.key]!.state == DownloadGroupState.completed ? stored : active).add(g);
    }
    int byTitle(DownloadGroup a, DownloadGroup b) => foldedSortKey(a.title).compareTo(foldedSortKey(b.title));
    int urgency(DownloadGroup g) => switch (summaries[g.key]!.state) {
      DownloadGroupState.downloading => 0,
      DownloadGroupState.queued => 1,
      DownloadGroupState.paused => 2,
      DownloadGroupState.failed => 3,
      DownloadGroupState.completed => 4,
    };
    active.sort((a, b) => urgency(a) != urgency(b) ? urgency(a).compareTo(urgency(b)) : byTitle(a, b));
    stored.sort(byTitle);

    final anyActive = groups.any((g) => summaries[g.key]!.isActive);
    final anyFailed = groups.any((g) => _isFailed(summaries[g.key]!));
    final failedKeys = [
      for (final g in groups)
        for (final key in g.leafKeys)
          if (provider.progressFor(key)?.status == DownloadStatus.failed) key,
    ];
    final desktop = kinoraDesktop(context);
    final width = MediaQuery.sizeOf(context).width - kinoraSidebarInset(context);
    final twoColumns = width >= KDownloadsPage.twoColumnWidth;

    final listenable = context.read<OfflineModeProvider?>() ?? const _NeverChanges();

    final body = ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final held = downloadsHeldForNetwork(context.read<OfflineModeProvider?>());
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: _Header(
                barKey: _barKey,
                barAnchor: _barAnchor,
                chips: [
                  if (groups.isNotEmpty) (_Filter.all, t.downloads.filterAll),
                  if (has.contains(DownloadGroupKind.series)) (_Filter.series, t.downloads.filterSeries),
                  if (has.contains(DownloadGroupKind.movie)) (_Filter.movies, t.downloads.movies),
                  if (has.contains(DownloadGroupKind.album)) (_Filter.music, t.downloads.music),
                ],
                selected: _filter,
                firstChipNode: _firstChipNode,
                onSelect: (f) => setState(() => _filter = f),
                freeBytes: _freeBytes,
                onMore: () => _showPageMenu(context, anyFailed: anyFailed, failedKeys: failedKeys),
              ),
            ),
            SliverToBoxAdapter(child: BackgroundDownloadWarningBanner(hasPendingDownloads: anyActive)),
            if (groups.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
                  child: StateMessageWidget(
                    icon: Symbols.download_rounded,
                    message: t.downloads.noDownloads,
                    subtitle: t.downloads.noDownloadsDescription,
                  ),
                ),
              )
            else ...[
              if (active.isNotEmpty) ...[
                _SectionLabel(t.downloads.sectionActive),
                _rows(active, held: held, twoColumns: twoColumns),
              ],
              if (stored.isNotEmpty) ...[
                // The label only helps when there is a section above it.
                if (active.isNotEmpty) _SectionLabel(t.downloads.sectionStored),
                _rows(stored, held: held, twoColumns: twoColumns),
              ],
              SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
            ],
          ],
        );
      },
    );

    return Scaffold(
      backgroundColor: KColors.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: body,
            ),
          ),
          if (!desktop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: KCollapsedTitleBar(controller: _scroll, title: t.downloads.title),
            ),
        ],
      ),
    );
  }

  static DownloadGroupKind _kindOf(_Filter f) => switch (f) {
    _Filter.series => DownloadGroupKind.series,
    _Filter.movies => DownloadGroupKind.movie,
    _Filter.music => DownloadGroupKind.album,
    _Filter.all => DownloadGroupKind.movie,
  };

  Widget _rows(List<DownloadGroup> groups, {required bool held, required bool twoColumns}) {
    final inset = _rowInset(context);
    if (!twoColumns) {
      return SliverPadding(
        padding: inset,
        sliver: SliverList.builder(
          itemCount: groups.length,
          findChildIndexCallback: (key) {
            final index = groups.indexWhere((g) => key == ValueKey('download-row-${g.key}'));
            return index < 0 ? null : index;
          },
          itemBuilder: (context, i) => DownloadRow(
            key: ValueKey('download-row-${groups[i].key}'),
            group: groups[i],
            held: held,
            actions: widget.actions,
            onMenu: _showRowMenu,
          ),
        ),
      );
    }
    final pairs = (groups.length + 1) ~/ 2;
    return SliverPadding(
      padding: inset,
      sliver: SliverList.builder(
        itemCount: pairs,
        itemBuilder: (context, i) {
          Widget cell(int index) => index < groups.length
              ? DownloadRow(
                  key: ValueKey('download-row-${groups[index].key}'),
                  group: groups[index],
                  held: held,
                  actions: widget.actions,
                  onMenu: _showRowMenu,
                )
              : const SizedBox.shrink();
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cell(i * 2)),
              const SizedBox(width: 28),
              Expanded(child: cell(i * 2 + 1)),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Menus: a sheet on phone and tablet, a glass menu next to the button on
  // the desktop.
  // ---------------------------------------------------------------------

  Future<T?> _showMenu<T>({
    required BuildContext context,
    required Rect? anchor,
    required String title,
    String? subtitle,
    Widget? poster,
    required List<_MenuItem<T>> items,
  }) {
    if (kinoraDesktop(context) && anchor != null) {
      return showAppMenu<T>(
        context,
        anchorRect: anchor,
        anchorAlignment: AppMenuAnchorAlignment.end,
        focusFirstItem: true,
        entries: [
          for (final item in items)
            AppMenuItem<T>(value: item.value, label: item.label, icon: item.icon, destructive: item.destructive),
        ],
      );
    }
    final height = MediaQuery.sizeOf(context).height;
    return showKSheet<T>(
      context,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : double.infinity,
        maxHeight: height * 0.9,
      ),
      builder: (sheetContext) {
        void close(T value) {
          if (ModalRoute.isCurrentOf(sheetContext) ?? false) Navigator.of(sheetContext).pop<T>(value);
        }

        final normal = items.where((i) => !i.destructive).toList();
        final destructive = items.where((i) => i.destructive).toList();
        Widget row(_MenuItem<T> i) => KSheetRow(
          key: ValueKey('downloads-menu-${i.value}'),
          icon: i.icon,
          label: i.label,
          destructive: i.destructive,
          onTap: () => close(i.value),
        );
        return KSheetMenuBody(
          children: [
            KSheetMenuHeader(
              title: title,
              subtitle: subtitle,
              poster: poster,
              onClose: () {
                if (ModalRoute.isCurrentOf(sheetContext) ?? false) Navigator.of(sheetContext).pop();
              },
            ),
            if (normal.isNotEmpty) KSheetGroup(children: [for (final i in normal) row(i)]),
            if (destructive.isNotEmpty) KSheetGroup(children: [for (final i in destructive) row(i)]),
          ],
        );
      },
    );
  }

  Future<void> _showPageMenu(BuildContext context, {required bool anyFailed, required List<String> failedKeys}) async {
    final choice = await _showMenu<String>(
      context: context,
      anchor: _anchorOf(_barAnchor),
      title: t.downloads.title,
      items: [
        _MenuItem('sync', Symbols.rule_settings_rounded, t.downloads.activeSyncRules),
        if (anyFailed) _MenuItem('retry', Symbols.refresh_rounded, t.downloads.retryFailed),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'sync':
        widget.actions.openSyncRules();
      case 'retry':
        widget.actions.retry(failedKeys);
    }
  }

  static Rect? _anchorOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final topLeft = box.localToGlobal(Offset.zero);
    return topLeft & box.size;
  }

  Future<void> _showRowMenu(BuildContext context, DownloadGroup group, Rect? anchor) async {
    final provider = context.read<DownloadProvider>();
    final summary = provider.summaryFor(group);
    final actions = widget.actions;
    final statuses = [for (final k in group.leafKeys) ?provider.progressFor(k)?.status];
    final hasReady = summary.itemsDone > 0;
    final running = statuses.any((s) => s == DownloadStatus.downloading || s == DownloadStatus.queued);
    final paused = statuses.any((s) => s == DownloadStatus.paused || s == DownloadStatus.partial);
    final failed = statuses.any((s) => s == DownloadStatus.failed);

    final choice = await _showMenu<String>(
      context: context,
      anchor: anchor,
      title: group.title,
      subtitle: downloadDetailLine(group, summary),
      poster: _poster(context, group, KSheetMenuHeader.posterWidth, KSheetMenuHeader.posterHeight),
      items: [
        if (hasReady) _MenuItem('play', Symbols.play_arrow_rounded, t.common.play),
        if (running) _MenuItem('pause', Symbols.pause_rounded, t.common.pause),
        if (paused) _MenuItem('resume', Symbols.play_circle_rounded, t.common.resume),
        if (failed) _MenuItem('retry', Symbols.refresh_rounded, t.common.retry),
        // An album has no page offline: opening it is playing it.
        if (group.kind != DownloadGroupKind.album) _MenuItem('view', Symbols.info_rounded, t.downloads.viewTitle),
        _MenuItem('delete', Symbols.delete_rounded, t.downloads.deleteDownload, destructive: true),
      ],
    );
    if (!mounted || choice == null) return;
    List<String> keysIn(Set<DownloadStatus> in_) => [
      for (final k in group.leafKeys)
        if (in_.contains(provider.progressFor(k)?.status)) k,
    ];
    switch (choice) {
      case 'play':
        actions.play(group);
      case 'pause':
        keysIn({DownloadStatus.downloading, DownloadStatus.queued}).forEach(actions.pause);
      case 'resume':
        keysIn({DownloadStatus.paused, DownloadStatus.partial}).forEach(actions.resume);
      case 'retry':
        actions.retry(keysIn({DownloadStatus.failed}));
      case 'view':
        actions.view(group);
      case 'delete':
        final confirmed = await showDeleteConfirmation(
          this.context,
          title: t.downloads.deleteDownload,
          message: t.downloads.deleteConfirm(title: group.title),
        );
        if (confirmed && mounted) actions.delete(group);
    }
  }
}

class _MenuItem<T> {
  const _MenuItem(this.value, this.icon, this.label, {this.destructive = false});
  final T value;
  final IconData icon;
  final String label;
  final bool destructive;
}

/// Whether running downloads are waiting for a connection: offline mode, no
/// network, or Wi-Fi only on mobile data. Null provider (no server, no
/// network stack yet) means nothing is held.
bool downloadsHeldForNetwork(OfflineModeProvider? offline) {
  if (offline == null) return false;
  final wifiOnly = SettingsService.instanceOrNull?.read(SettingsService.downloadOnWifiOnly) ?? false;
  return offline.isOffline || !offline.hasNetworkConnection || (wifiOnly && offline.isCellularOnly);
}

/// A [Listenable] that never fires: the page works without an offline-mode
/// provider (tests, or before the shell has one).
class _NeverChanges implements Listenable {
  const _NeverChanges();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

// -----------------------------------------------------------------------
// Header
// -----------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({
    required this.barKey,
    required this.barAnchor,
    required this.chips,
    required this.selected,
    required this.firstChipNode,
    required this.onSelect,
    required this.freeBytes,
    required this.onMore,
  });

  final GlobalKey<FocusableActionBarState> barKey;
  final GlobalKey barAnchor;
  final List<(_Filter, String)> chips;
  final _Filter selected;
  final FocusNode firstChipNode;
  final ValueChanged<_Filter> onSelect;
  final int? freeBytes;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final start = KSpace.screenH + kinoraSidebarInset(context);
    return KLargeTitleHeader(
      title: Text(t.downloads.title),
      trailing: KeyedSubtree(
        key: barAnchor,
        child: FocusableActionBar(
          key: barKey,
          actions: [
            FocusableAction(
              icon: Symbols.more_horiz_rounded,
              tooltip: t.downloads.moreActions,
              debugLabel: 'downloads_more',
              onPressed: onMore,
            ),
          ],
        ),
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: start, end: KSpace.screenH),
            child: _SpaceLine(freeBytes: freeBytes),
          ),
          if (chips.length > 1) ...[
            const SizedBox(height: 10),
            KLargeTitleChipTheme(
              // The desktop sidebar is already in [start]; elsewhere the
              // SafeArea clears a landscape notch.
              child: SafeArea(
                top: false,
                bottom: false,
                left: !kinoraDesktop(context),
                right: !kinoraDesktop(context),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: start, end: KSpace.screenH),
                  // Wraps rather than scrolls: at large text sizes every
                  // chip stays visible.
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < chips.length; i++)
                        _FilterChip(
                          key: ValueKey('downloads-chip-${chips[i].$1.name}'),
                          label: chips[i].$2,
                          selected: chips[i].$1 == selected,
                          focusNode: i == 0 ? firstChipNode : null,
                          onTap: () => onSelect(chips[i].$1),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "12,4 GB usados · 48 GB libres". The used part follows the downloads while
/// they run, but the line only rebuilds when its text changes.
class _SpaceLine extends StatelessWidget {
  const _SpaceLine({required this.freeBytes});

  final int? freeBytes;

  @override
  Widget build(BuildContext context) {
    final used = context.select<DownloadProvider, String>((p) => formatDownloadBytes(p.bytesOnDisk));
    final free = freeBytes;
    return Text(
      free == null
          ? t.downloads.spaceUsed(used: used)
          : t.downloads.spaceUsedFree(used: used, free: formatDownloadBytes(free)),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: KColors.textTertiary, height: 1.3),
    );
  }
}

/// Pill chip: white when selected, a faint fill otherwise. 36 px to the eye,
/// 44 px to the finger.
class _FilterChip extends StatelessWidget {
  const _FilterChip({super.key, required this.label, required this.selected, required this.onTap, this.focusNode});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Center(
        widthFactor: 1,
        child: _FocusTap(
          focusNode: focusNode,
          onSelect: onTap,
          borderRadius: 18,
          semanticLabel: label,
          useBackgroundFocus: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFFFFFFF) : const Color(0x12FFFFFF),
              borderRadius: const BorderRadius.all(Radius.circular(18)),
              border: Border.all(color: selected ? const Color(0xFFFFFFFF) : KColors.glassBorder),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? const Color(0xFF000000) : KColors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Side margins of the rows and their labels: they clear the desktop sidebar,
/// and the notch of a phone in landscape.
EdgeInsets _rowInset(BuildContext context) =>
    MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0) + const EdgeInsets.symmetric(horizontal: KSpace.screenH);

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: _rowInset(context).copyWith(top: 22, bottom: 4),
        child: Semantics(
          header: true,
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: KText.section),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------
// Rows
// -----------------------------------------------------------------------

/// The line under a title: "6 de 10 episodios · 3,1 GB" for a series,
/// "1 h 51 min · 1,87 GB" for a movie, "9 canciones · 81 MB" for an album.
String downloadDetailLine(DownloadGroup group, DownloadSummary summary) {
  final parts = <String>[];
  switch (group.kind) {
    case DownloadGroupKind.series:
      parts.add(t.tvDetail.episodeProgress(done: summary.itemsDone, total: summary.itemsTotal));
      if (summary.bytesOnDisk > 0) parts.add(formatDownloadBytes(summary.bytesOnDisk));
    case DownloadGroupKind.movie:
      final ms = group.item?.durationMs;
      if (ms != null && ms > 0) parts.add(formatDownloadRuntime(Duration(milliseconds: ms)));
      final size = summary.bytesTotal > 0 ? summary.bytesTotal : summary.bytesOnDisk;
      if (size > 0) parts.add(formatDownloadBytes(size));
    case DownloadGroupKind.album:
      parts.add(t.music.trackCount(n: summary.itemsTotal));
      if (summary.bytesOnDisk > 0) parts.add(formatDownloadBytes(summary.bytesOnDisk));
  }
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// Poster for [group] from the artwork stored on the device; a quiet
/// placeholder when there is none.
Widget _poster(BuildContext context, DownloadGroup group, double width, double height) {
  final first = group.leaves.isEmpty ? null : group.leaves.first;
  final String? thumb = switch (group.kind) {
    DownloadGroupKind.movie => group.item?.thumbPath,
    DownloadGroupKind.series => group.item?.thumbPath ?? first?.grandparentThumbPath,
    DownloadGroupKind.album => group.item?.thumbPath ?? first?.parentThumbPath ?? first?.thumbPath,
  };
  final serverId = group.item?.serverId ?? first?.serverId;
  final local = serverId == null
      ? null
      : context.read<DownloadProvider>().getArtworkLocalPath(ServerId(serverId), thumb);
  final square = group.kind == DownloadGroupKind.album;
  return OptimizedMediaImage.poster(
    client: null,
    imagePath: thumb,
    localFilePath: local,
    width: width,
    height: square ? width : height,
    fit: BoxFit.cover,
    fallbackIcon: switch (group.kind) {
      DownloadGroupKind.album => Symbols.music_note_rounded,
      DownloadGroupKind.series => Symbols.tv_rounded,
      DownloadGroupKind.movie => Symbols.movie_rounded,
    },
  );
}

/// One row of the list. It follows its own progress (the page behind it does
/// not rebuild), so its text, bar and time left change while the rest stays.
class DownloadRow extends StatefulWidget {
  const DownloadRow({super.key, required this.group, required this.held, required this.actions, required this.onMenu});

  final DownloadGroup group;

  /// Offline, or on mobile data with "Wi-Fi only": what is queued or running
  /// waits for a connection.
  final bool held;
  final DownloadsActions actions;
  final Future<void> Function(BuildContext context, DownloadGroup group, Rect? anchor) onMenu;

  static const double posterWidth = 56;
  static const double posterHeight = 84;

  @override
  State<DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends State<DownloadRow> {
  /// Lives with the row: a key made in [build] would rebuild the button, and
  /// drop its focus, on every progress event.
  final GlobalKey _moreKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final DownloadRow(:group, :held, :actions, :onMenu) = widget;
    const posterWidth = DownloadRow.posterWidth;
    const posterHeight = DownloadRow.posterHeight;
    final summary = context.select<DownloadProvider, DownloadSummary>((p) => p.summaryFor(group));
    final ready = summary.state == DownloadGroupState.completed;

    Rect? anchor() => KDownloadsPageState._anchorOf(_moreKey);
    void menu() => unawaited(onMenu(context, group, anchor()));

    final posterH = group.kind == DownloadGroupKind.album ? posterWidth : posterHeight;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FocusTap(
          onSelect: ready ? () => actions.view(group) : menu,
          onLongPress: menu,
          enableLongPress: true,
          borderRadius: 14,
          useBackgroundFocus: true,
          semanticLabel: group.title,
          excludeChildSemantics: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(KRadii.poster)),
                    child: SizedBox(
                      width: posterWidth,
                      height: posterH,
                      child: _poster(context, group, posterWidth, posterHeight),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _RowText(group: group, summary: summary, held: held, actions: actions),
                  ),
                  const SizedBox(width: 4),
                  KeyedSubtree(
                    key: _moreKey,
                    child: _FocusTap(
                      onSelect: menu,
                      borderRadius: 22,
                      semanticLabel: t.downloads.moreActions,
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: AppIcon(Symbols.more_horiz_rounded, size: 24, color: KColors.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: KColors.hairline),
      ],
    );
  }
}

class _RowText extends StatelessWidget {
  const _RowText({required this.group, required this.summary, required this.held, required this.actions});

  final DownloadGroup group;
  final DownloadSummary summary;
  final bool held;
  final DownloadsActions actions;

  static const TextStyle _title = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: KColors.text,
    height: 1.25,
  );
  static const TextStyle grey = TextStyle(fontFamily: 'Inter', fontSize: 13, color: KColors.textTertiary, height: 1.3);

  @override
  Widget build(BuildContext context) {
    final detail = downloadDetailLine(group, summary);
    final state = summary.state;
    final waiting = held && summary.isActive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(group.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _title),
        if (detail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: grey),
          ),
        if (state != DownloadGroupState.completed) ...[
          const SizedBox(height: 8),
          if (state == DownloadGroupState.failed)
            _FailedLine(group: group, actions: actions)
          else ...[
            // A queued title has nothing to measure yet.
            if (state != DownloadGroupState.queued) ...[
              _ThinBar(value: summary.fraction, dim: state != DownloadGroupState.downloading || waiting),
              const SizedBox(height: 6),
            ],
            _StateText(summary: summary, waiting: waiting),
          ],
        ],
      ],
    );
  }
}

/// The state under the bar: what a person needs to know, in grey.
class _StateText extends StatefulWidget {
  const _StateText({required this.summary, required this.waiting});

  final DownloadSummary summary;
  final bool waiting;

  @override
  State<_StateText> createState() => _StateTextState();
}

class _StateTextState extends State<_StateText> {
  final TimeLeftStabilizer _stabilizer = TimeLeftStabilizer();

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final (IconData icon, String text) = widget.waiting
        ? (Symbols.wifi_off_rounded, t.downloads.stateWaiting)
        : switch (s.state) {
            DownloadGroupState.paused => (Symbols.pause_circle_rounded, t.downloads.pausedTooltip),
            DownloadGroupState.queued => (Symbols.schedule_rounded, t.downloads.queuedTooltip),
            _ => () {
              final left = _stabilizer.update(s.timeLeft);
              return (
                Symbols.arrow_downward_rounded,
                left != null ? formatDownloadTimeLeft(left) : t.downloads.percent(n: (s.fraction * 100).round()),
              );
            }(),
          };
    if (widget.waiting || s.state != DownloadGroupState.downloading) _stabilizer.reset();
    return Row(
      children: [
        AppIcon(icon, size: 15, color: KColors.textSecondary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _RowText.grey.copyWith(color: KColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// "No se pudo descargar" and a white capsule to try again. The capsule is 32 px
/// high with a 44 px touch area.
class _FailedLine extends StatelessWidget {
  const _FailedLine({required this.group, required this.actions});

  final DownloadGroup group;
  final DownloadsActions actions;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<DownloadProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const AppIcon(Symbols.error_outline_rounded, size: 15, color: KColors.textSecondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                t.downloads.stateFailed,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _RowText.grey.copyWith(color: KColors.textSecondary),
              ),
            ),
          ],
        ),
        Row(
          children: [
            _FocusTap(
              borderRadius: 16,
              semanticLabel: t.common.retry,
              onSelect: () => actions.retry([
                for (final k in group.leafKeys)
                  if (provider.progressFor(k)?.status == DownloadStatus.failed) k,
              ]),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Center(
                  widthFactor: 1,
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                    ),
                    child: Text(
                      t.common.retry,
                      maxLines: 1,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF000000),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A 3 px bar: white on a faint track, dimmer while paused or waiting.
class _ThinBar extends StatelessWidget {
  const _ThinBar({required this.value, required this.dim});

  final double value;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(2)),
      child: SizedBox(
        height: 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: KColors.progressTrack),
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: dim ? const Color(0x99FFFFFF) : KColors.progressFill),
            ),
          ],
        ),
      ),
    );
  }
}

/// A [FocusableWrapper] that also answers a finger or a mouse: the wrapper
/// itself only handles keys and the D-pad.
class _FocusTap extends StatelessWidget {
  const _FocusTap({
    this.focusNode,
    this.onSelect,
    this.onLongPress,
    this.enableLongPress = false,
    required this.borderRadius,
    this.useBackgroundFocus = false,
    this.semanticLabel,
    this.excludeChildSemantics = true,
    required this.child,
  });

  final FocusNode? focusNode;
  final VoidCallback? onSelect;
  final VoidCallback? onLongPress;
  final bool enableLongPress;
  final double borderRadius;
  final bool useBackgroundFocus;
  final String? semanticLabel;
  final bool excludeChildSemantics;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSelect,
      onLongPress: onLongPress,
      child: FocusableWrapper(
        focusNode: focusNode,
        onSelect: onSelect,
        onLongPress: onLongPress,
        enableLongPress: enableLongPress,
        borderRadius: borderRadius,
        useBackgroundFocus: useBackgroundFocus,
        semanticLabel: semanticLabel,
        excludeChildSemantics: excludeChildSemantics,
        child: child,
      ),
    );
  }
}
