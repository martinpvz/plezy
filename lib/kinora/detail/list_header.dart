import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../models/download_models.dart';
import '../../providers/download_provider.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import '../../widgets/collapsible_text.dart';
import '../../widgets/loading_indicator_box.dart';
import '../glass.dart';
import '../phone_layout.dart';
import '../reveal_alpha.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';
import 'detail_controls.dart';

/// One row of the "…" menu of a [KListHeader].
class KListMenuEntry {
  const KListMenuEntry({required this.icon, required this.label, required this.onTap, this.destructive = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Red, and always the last group of the menu.
  final bool destructive;
}

/// Opens the "…" menu of a list page: a [KSheet] over the page on phone and
/// tablet, the glass menu at the button ([anchor]) on desktop. The destructive
/// entries sit in a group of their own at the end. A tap closes the menu first
/// and then runs the entry, so an entry that asks for confirmation does it over
/// the page and not over the menu.
Future<void> showKListMenu(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<KListMenuEntry> entries,
  Rect? anchor,
}) async {
  if (entries.isEmpty) return;
  final normal = [
    for (final e in entries)
      if (!e.destructive) e,
  ];
  final destructive = [
    for (final e in entries)
      if (e.destructive) e,
  ];

  if (kinoraDesktop(context) && anchor != null) {
    final ordered = [...normal, ...destructive];
    final picked = await showAppMenu<int>(
      context,
      anchorRect: anchor,
      entries: [
        for (var i = 0; i < ordered.length; i++) ...[
          if (i > 0 && ordered[i].destructive && !ordered[i - 1].destructive) const AppMenuDivider<int>(),
          AppMenuItem<int>(
            value: i,
            label: ordered[i].label,
            icon: ordered[i].icon,
            destructive: ordered[i].destructive,
          ),
        ],
      ],
    );
    if (picked != null && context.mounted) ordered[picked].onTap();
    return;
  }

  final height = MediaQuery.sizeOf(context).height;
  final picked = await showKSheet<KListMenuEntry>(
    context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: kinoraTablet(context) ? KTablet.sheetMaxWidth : double.infinity,
      maxHeight: height * 0.9,
    ),
    builder: (sheetContext) {
      void pick(KListMenuEntry entry) => Navigator.of(sheetContext).pop(entry);
      Widget row(KListMenuEntry e) =>
          KSheetRow(icon: e.icon, label: e.label, destructive: e.destructive, onTap: () => pick(e));
      return KSheetMenuBody(
        children: [
          KSheetMenuHeader(title: title, subtitle: subtitle, onClose: () => Navigator.of(sheetContext).pop()),
          if (normal.isNotEmpty) KSheetGroup(children: [for (final e in normal) row(e)]),
          if (destructive.isNotEmpty) KSheetGroup(children: [for (final e in destructive) row(e)]),
        ],
      );
    },
  );
  if (picked != null && context.mounted) picked.onTap();
}

/// The grey line under the title: [parts] joined by " · ". Only the first part
/// may break inside (a long artist or list name); the others keep their words
/// together, so a narrow line wraps between parts, never inside "9 canciones".
String klistMeta(List<String> parts) {
  final clean = [
    for (final part in parts)
      if (part.isNotEmpty) part,
  ];
  return [for (var i = 0; i < clean.length; i++) i == 0 ? clean[i] : clean[i].replaceAll(' ', '\u00A0')].join(' · ');
}

/// A header button that takes the header's focus node for it, so the header
/// can order the keyboard focus (Play, shuffle, download, "…").
typedef KListButtonBuilder = Widget Function(FocusNode focusNode, VoidCallback? onNavigateDown);

/// Header of a collection, playlist, album or artist page, laid out like the
/// title page: artwork, title, one grey line, then the white "Reproducir"
/// capsule followed by glass circles (shuffle, download) and "…". Everything
/// else a page can do (delete, sync rules, Instant Mix…) is in the "…" menu.
///
/// Phone and portrait tablet stack the pieces at the page margin; landscape
/// tablet and desktop put the artwork at the left and the text and buttons
/// beside it. The page's grid or list follows under it.
///
/// Keyboard order: Play, shuffle, download, "…", then the first item
/// ([onNavigateDown]). [KListHeaderState.requestFocusOnFirst] enters it from
/// the first item.
class KListHeader extends StatefulWidget {
  const KListHeader({
    super.key,
    required this.title,
    required this.artwork,
    this.artworkAspect = 1,
    this.titleKey,
    this.subtitle,
    this.summary,
    this.summaryFocusNode,
    this.onPlay,
    this.onShuffle,
    this.download,
    this.downloadEntry,
    this.menuEntries = const [],
    this.deleteEntry,
    this.moreTap,
    this.wrapMore,
    this.onNavigateDown,
  });

  final String title;

  /// Anchor of the title, for [ScrollRevealTitle.anchor] in the bar.
  final GlobalKey? titleKey;

  /// The grey line under the title ("12 títulos · 22 h 3 min").
  final String? subtitle;

  /// A longer text (collection summary, artist bio) under the buttons.
  final String? summary;
  final FocusNode? summaryFocusNode;

  /// Draws the artwork in a box of this size. Round artwork clips itself.
  final Widget Function(Size size) artwork;

  /// Width over height of the artwork box: 2/3 for a poster, 1 for a cover.
  final double artworkAspect;

  /// No Play capsule (and no shuffle) when null: nothing to play.
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  /// The glass download circle. Hidden when null.
  final KListButtonBuilder? download;

  /// What the download circle does, as a "…" entry: shown there only when the
  /// row is too narrow for the circle.
  final KListMenuEntry? downloadEntry;

  /// Entries of the "…" menu, before [deleteEntry].
  final List<KListMenuEntry> menuEntries;

  /// The red last entry, still confirming in its own handler.
  final KListMenuEntry? deleteEntry;

  /// Replaces the built-in menu: the page opens its own (the context menu of
  /// an album). [context] is the button's, [anchor] its rectangle on screen.
  final void Function(BuildContext context, Rect anchor)? moreTap;

  /// Wraps the "…" button, for a page whose menu widget has to sit above it.
  final Widget Function(Widget button)? wrapMore;

  final VoidCallback? onNavigateDown;

  @override
  State<KListHeader> createState() => KListHeaderState();
}

class KListHeaderState extends State<KListHeader> {
  final FocusNode _play = FocusNode(debugLabel: 'list_header_play');
  final FocusNode _shuffle = FocusNode(debugLabel: 'list_header_shuffle');
  final FocusNode _download = FocusNode(debugLabel: 'list_header_download');
  final FocusNode _more = FocusNode(debugLabel: 'list_header_more');

  static const double _slot = 60;
  static const TextStyle _titleStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    height: 1.12,
    color: KColors.text,
  );
  static const TextStyle _subtitleStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.3,
    color: Color(0x99FFFFFF),
  );

  @override
  void dispose() {
    _play.dispose();
    _shuffle.dispose();
    _download.dispose();
    _more.dispose();
    super.dispose();
  }

  bool get _hasMore => widget.moreTap != null || _menuEntries(shedShuffle: true, shedDownload: true).isNotEmpty;

  /// Moves the focus to the first button of the row that can take it.
  void requestFocusOnFirst() {
    final w = widget;
    final FocusNode? node = w.onPlay != null
        ? _play
        : w.onShuffle != null
        ? _shuffle
        : w.download != null
        ? _download
        : _hasMore
        ? _more
        : null;
    node?.requestFocus();
  }

  List<KListMenuEntry> _menuEntries({required bool shedShuffle, required bool shedDownload}) {
    final w = widget;
    return [
      if (shedShuffle && w.onShuffle != null)
        KListMenuEntry(icon: Symbols.shuffle_rounded, label: t.common.shuffle, onTap: w.onShuffle!),
      if (shedDownload && w.downloadEntry != null) w.downloadEntry!,
      ...w.menuEntries,
      ?w.deleteEntry,
    ];
  }

  Widget _buttons(BuildContext context) {
    final w = widget;
    final playLabel = t.common.play;
    final onDown = w.onNavigateDown;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: KTablet.actionRowMaxWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var showShuffle = w.onPlay != null && w.onShuffle != null;
          var showDownload = w.download != null;
          // Download, then shuffle, give way when the row is tight; both stay
          // one tap away in the "…" menu.
          bool fits() =>
              w.onPlay == null ||
              KPlayPill.preferredWidth(context, playLabel) +
                      ((showShuffle ? 1 : 0) + (showDownload ? 1 : 0) + 1) * _slot <=
                  constraints.maxWidth;
          if (!fits() && showDownload) showDownload = false;
          if (!fits() && showShuffle) showShuffle = false;
          final entries = _menuEntries(
            shedShuffle: w.onShuffle != null && !showShuffle,
            shedDownload: w.downloadEntry != null && !showDownload,
          );
          final showMore = w.moreTap != null || entries.isNotEmpty;

          Widget more() => Builder(
            builder: (buttonContext) {
              Widget button = KGlassIconButton(
                icon: Symbols.more_horiz_rounded,
                tooltip: t.common.options,
                focusNode: _more,
                onNavigateDown: onDown,
                onTap: () {
                  final box = buttonContext.findRenderObject() as RenderBox?;
                  final anchor = box != null && box.attached ? box.localToGlobal(Offset.zero) & box.size : null;
                  final custom = w.moreTap;
                  if (custom != null) {
                    custom(buttonContext, anchor ?? Rect.zero);
                    return;
                  }
                  showKListMenu(buttonContext, title: w.title, subtitle: w.subtitle, entries: entries, anchor: anchor);
                },
              );
              final wrap = w.wrapMore;
              if (wrap != null) button = wrap(button);
              return button;
            },
          );

          final children = <Widget>[];
          void add(Widget child, {bool expand = false}) {
            if (children.isNotEmpty) children.add(const SizedBox(width: 12));
            children.add(expand ? Expanded(child: child) : child);
          }

          if (w.onPlay != null) {
            add(KPlayPill(label: playLabel, focusNode: _play, onTap: w.onPlay, onNavigateDown: onDown), expand: true);
          }
          if (showShuffle) {
            add(
              KGlassIconButton(
                icon: Symbols.shuffle_rounded,
                tooltip: t.common.shuffle,
                focusNode: _shuffle,
                onTap: w.onShuffle,
                onNavigateDown: onDown,
              ),
            );
          }
          if (showDownload) add(w.download!(_download, onDown));
          if (showMore) add(more());
          if (children.isEmpty) return const SizedBox.shrink();
          return FlatGlassScope(
            child: Row(mainAxisSize: w.onPlay == null ? MainAxisSize.min : MainAxisSize.max, children: children),
          );
        },
      ),
    );
  }

  Widget _text(BuildContext context) {
    final w = widget;
    final summary = w.summary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(w.title, key: w.titleKey, style: _titleStyle, maxLines: 6, overflow: TextOverflow.ellipsis),
        ),
        if (w.subtitle != null && w.subtitle!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(w.subtitle!, style: _subtitleStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
        const SizedBox(height: 18),
        _buttons(context),
        if (summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 18),
          CollapsibleText(
            text: summary,
            maxLines: 3,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 15, height: 1.38, color: Color(0xC7FFFFFF)),
            focusNode: w.summaryFocusNode,
            skipTraversal: false,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final wide = kinoraTabletLandscape(context) || kinoraDesktop(context);
    final tablet = kinoraTablet(context);
    final poster = w.artworkAspect < 1;
    // Artwork box: its long side is the height.
    final double height = wide
        ? (poster ? 264 : 240)
        : tablet
        ? (poster ? 280 : 220)
        : (poster ? 232 : 176);
    final artSize = Size(height * w.artworkAspect, height);
    final art = RepaintBoundary(child: w.artwork(artSize));
    final text = Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _text(context)),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.screenH, 8, KSpace.screenH, 14),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                art,
                const SizedBox(width: 24),
                Expanded(child: text),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [art, const SizedBox(height: 20), text]),
    );
  }
}

/// The glass download circle of a list page, in the title page's states: a
/// spinner while the queue is built, a clock while it waits, a progress ring
/// while it downloads, "done" when it is on the device, the sync arrows with a
/// sync rule. While it waits or downloads the circle does nothing.
class KListDownloadButton extends StatelessWidget {
  const KListDownloadButton({
    super.key,
    required this.globalKey,
    required this.hasRule,
    required this.onTap,
    required this.focusNode,
    this.onNavigateDown,
    this.doneTooltip,
  });

  /// Tooltip once everything is on the device (a tap offers to delete it).
  final String? doneTooltip;

  final String globalKey;
  final bool hasRule;
  final VoidCallback onTap;
  final FocusNode focusNode;
  final VoidCallback? onNavigateDown;

  @override
  Widget build(BuildContext context) {
    return Consumer<DownloadProvider>(
      builder: (context, provider, _) {
        final progress = provider.getProgress(globalKey);
        final status = progress?.status;
        final Widget glyph;
        var interactive = true;
        var tooltip = hasRule ? t.downloads.manageSyncRule : t.downloads.downloadNow;
        final white = Colors.white.faded(KRevealAlpha.of(context));
        if (provider.isQueueing(globalKey)) {
          glyph = const LoadingIndicatorBox(size: 22);
          tooltip = t.downloads.downloadingTooltip;
          interactive = false;
        } else if (status == DownloadStatus.queued) {
          glyph = AppIcon(Symbols.schedule_rounded, fill: 1, size: 22, color: white);
          tooltip = t.downloads.queuedTooltip;
          interactive = false;
        } else if (status == DownloadStatus.downloading) {
          glyph = _ProgressRing(value: progress?.progressPercent, color: white);
          tooltip = t.downloads.downloadingTooltip;
          interactive = false;
        } else if (hasRule) {
          glyph = AppIcon(Symbols.sync_rounded, fill: 1, size: 22, color: white);
        } else if (status == DownloadStatus.completed || provider.isDownloaded(globalKey)) {
          glyph = AppIcon(Symbols.download_done_rounded, fill: 1, size: 22, color: white);
          tooltip = doneTooltip ?? tooltip;
        } else if (status == DownloadStatus.partial) {
          glyph = AppIcon(Symbols.downloading_rounded, fill: 1, size: 22, color: white);
        } else if (status == DownloadStatus.failed) {
          glyph = AppIcon(Symbols.error_outline_rounded, fill: 1, size: 22, color: white);
          tooltip = t.downloads.retryDownload;
        } else {
          glyph = AppIcon(Symbols.download_rounded, fill: 1, size: 22, color: white);
        }
        return KGlassIconButton(
          icon: Symbols.download_rounded,
          tooltip: tooltip,
          focusNode: focusNode,
          onNavigateDown: onNavigateDown,
          onTap: interactive ? onTap : null,
          child: glyph,
        );
      },
    );
  }
}

/// White ring of a running download: a faint full circle under the arc of the
/// progress (an endless spinner while the first percent has not come in).
class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.value, required this.color});
  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final known = v != null && v > 0;
    return SizedBox.square(
      dimension: 22,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (known)
            CircularProgressIndicator(
              value: 1,
              strokeWidth: 2.4,
              valueColor: AlwaysStoppedAnimation<Color>(color.withValues(alpha: 0.25)),
            ),
          CircularProgressIndicator(
            value: known ? v : null,
            strokeWidth: 2.4,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ],
      ),
    );
  }
}
