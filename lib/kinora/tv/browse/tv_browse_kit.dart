import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../motion.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_perf.dart';
import '../tv_tokens.dart';

/// The top of a browse page's title, clear of the top bar.
const double kTvPageTitleTop = 150;

/// Where the content of a browse page starts, under the title and the chips: the same line on every page.
const double kTvBrowseContentTop = 334;

/// The height of [KTvPageHeader]: the content under it brings its own [KTv.focusBleed] down to
/// [kTvBrowseContentTop].
const double kTvPageHeaderHeight = kTvBrowseContentTop - KTv.focusBleed;

/// The header of a browse tab: the page's name and, on its own line under it, [chips].
class KTvPageHeader extends StatelessWidget {
  const KTvPageHeader({super.key, required this.title, this.chips});

  final String title;
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final chips = this.chips;
    return SizedBox(
      height: kTvPageHeaderHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KTv.padH, kTvPageTitleTop, KTv.padH, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: KTvPageTitle(title)),
            if (chips != null) ...[const SizedBox(height: 22), chips],
          ],
        ),
      ),
    );
  }
}

/// The empty and error states of a browse page: the message, an optional second line and a Reintentar, at the same
/// height on every page.
class KTvPageMessage extends StatelessWidget {
  const KTvPageMessage(
    this.text, {
    super.key,
    this.subtitle,
    this.onRetry,
    this.retryNode,
    this.onRetryKey,
    this.top = defaultTop,
  });

  /// Under a [KTvPageHeader].
  static const double defaultTop = 176;

  final String text;
  final String? subtitle;
  final VoidCallback? onRetry;
  final FocusNode? retryNode;
  final FocusOnKeyEventCallback? onRetryKey;

  /// Down from the top of the area it is given.
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(KTv.padH, top, KTv.padH, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: KText.title.copyWith(fontSize: 30, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  subtitle!,
                  style: KText.callout.copyWith(fontSize: KTv.textBody, color: KColors.textSecondary),
                  textAlign: TextAlign.center,
                ),
              ),
            if (onRetry != null) ...[
              const SizedBox(height: KTv.buttonGap),
              KTvButton(
                label: t.common.retry,
                icon: Symbols.refresh_rounded,
                focusNode: retryNode,
                onSelect: onRetry!,
                onKeyEvent: onRetryKey,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One chip of a [KTvChipRow].
class KTvChipSpec {
  const KTvChipSpec({required this.label, this.selected = false, this.icon, this.trailing = false, this.onSelect});

  final String label;

  /// The chip of the open view: a translucent white fill with white text (only focus is solid white).
  final bool selected;

  /// A chip with an icon is a button (Buscar, Ordenar) and always has its grey glass; one without is an option of the
  /// group, bare text until it is chosen.
  final IconData? icon;

  /// From the first trailing chip on, the chips sit at the row's right edge.
  final bool trailing;
  final VoidCallback? onSelect;
}

/// The chips under a TV browse page's title ("Recomendado", "Explorar",
/// "Colecciones", the guide's categories ...): pills with the TV focus.
///
/// Left / Right walk the chips (the ends trap the key), Down is [onDown],
/// Up is [onUp]; Select runs the chip's [KTvChipSpec.onSelect]. [nodes] are
/// owned by the page, so it can focus a chip (back from the content).
class KTvChipRow extends StatelessWidget {
  const KTvChipRow({
    super.key,
    required this.chips,
    required this.nodes,
    required this.onUp,
    required this.onDown,
    this.height = KTv.pillHeight,
    this.leading,
  });

  final List<KTvChipSpec> chips;
  final List<FocusNode> nodes;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final double height;

  /// Before the first chip (the compact header's title).
  final Widget? leading;

  KeyEventResult _onKey(int index, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index > 0) nodes[index - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index < chips.length - 1) nodes[index + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      onUp();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      onDown();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[?leading];
    var spaced = false;
    for (var i = 0; i < chips.length; i++) {
      final chip = chips[i];
      if (chip.trailing && !spaced) {
        spaced = true;
        children.add(const Spacer());
      } else if (i > 0) {
        children.add(const SizedBox(width: KTv.chipGap));
      }
      children.add(_Chip(spec: chip, node: nodes[i], height: height, onKey: (event) => _onKey(i, event)));
    }
    return SizedBox(
      height: height,
      child: Row(children: children),
    );
  }
}

class _Chip extends StatefulWidget {
  const _Chip({required this.spec, required this.node, required this.height, required this.onKey});

  final KTvChipSpec spec;
  final FocusNode node;
  final double height;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  late bool _focused = widget.node.hasFocus;

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final height = widget.height;
    // One rule: only focus is solid white. The open view's chip is a translucent white fill, a button grey glass, the
    // other options of the group bare text.
    final button = spec.icon != null || spec.trailing;
    final fg = _focused ? KTv.onFocus : (spec.selected || button ? KColors.text : const Color(0xCCFFFFFF));
    final fill = _focused
        ? KTv.focusFill
        : (spec.selected ? KTv.selectedFill : (button ? KTv.glass : const Color(0x00000000)));
    return KTvFocusable(
      focusNode: widget.node,
      ring: false,
      shadow: false,
      scale: KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: BorderRadius.circular(height / 2),
      semanticLabel: spec.label,
      onSelect: spec.onSelect,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      onKeyEvent: (_, event) => widget.onKey(event),
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(height / 2)),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (spec.icon != null) ...[Icon(spec.icon, size: 24, color: fg), const SizedBox(width: 10)],
                Text(
                  spec.label,
                  maxLines: 1,
                  style: KText.button.copyWith(fontSize: 24, fontWeight: FontWeight.w600, color: fg, height: 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a page (Películas, Biblioteca, Ajustes): one size on every page.
class KTvPageTitle extends StatelessWidget {
  const KTvPageTitle(this.text, {super.key, this.fontSize = KTv.pageTitle, this.letterSpacing = -1.6});

  final String text;
  final double fontSize;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: KText.largeTitle.copyWith(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: letterSpacing,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Under a grid that stopped on a failed page: the message and a focusable
/// Reintentar. Pass the same [node] to [KTvFocusGrid.footerNode] so Down from
/// the last row reaches it; Up goes back to the cell the grid rested on
/// ([onUp]). Select hands focus back first ([onRetry] makes this footer go
/// away), so the D-pad is never left on a widget that just left the tree.
class KTvRetryFooter extends StatelessWidget {
  const KTvRetryFooter({super.key, required this.node, required this.message, required this.onRetry, this.onUp});

  final FocusNode node;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onUp;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            style: KText.callout.copyWith(fontSize: KTv.textBody),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: KTv.buttonGap),
          KTvButton(
            label: t.common.retry,
            icon: Symbols.refresh_rounded,
            focusNode: node,
            onFocusChange: (focused) {
              if (focused) {
                unawaited(
                  Scrollable.ensureVisible(
                    node.context!,
                    alignment: 0.5,
                    duration: KMotion.d(context, KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll)),
                    curve: KTvKeyRepeat.curve,
                  ),
                );
              }
            },
            onSelect: () {
              onUp?.call();
              onRetry();
            },
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp && onUp != null) {
                onUp!();
                return KeyEventResult.handled;
              }
              // Nothing lies beside or under it.
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowDown ||
                  key == LogicalKeyboardKey.arrowLeft ||
                  key == LogicalKeyboardKey.arrowRight) {
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
          ),
        ],
      ),
    );
  }
}

/// A lazily built grid of cards for the D-pad: Left / Right / Up / Down move
/// along the cells, the ends trap the key, Up from the first row calls
/// [onTopBoundary] (back to the chips), and focus scrolls the cell into view.
///
/// The grid owns one [FocusNode] per cell and hands it to [itemBuilder];
/// [onNearEnd] asks for the next page when the last cells are built.
class KTvFocusGrid extends StatefulWidget {
  const KTvFocusGrid({
    super.key,
    required this.itemCount,
    required this.columns,
    required this.cellHeight,
    required this.itemBuilder,
    required this.onTopBoundary,
    this.crossSpacing = KTv.cardGap,
    this.mainSpacing = KTv.cardGap,
    this.onNearEnd,
    this.padding = const EdgeInsets.fromLTRB(KTv.padH, KTv.focusBleed, KTv.padH, KTv.padV),
    this.footer,
    this.header,
    this.headerExtent = 0,
    this.footerNode,
  });

  /// A focusable in the [footer] (a Retry): Down from the last row goes to it.
  final FocusNode? footerNode;

  /// Scrolls with the cells, above the first row (a [headerExtent] tall).
  final Widget? header;
  final double headerExtent;

  final int itemCount;
  final int columns;

  /// Height of one cell, spacing excluded.
  final double cellHeight;
  final Widget Function(BuildContext context, int index, FocusNode node) itemBuilder;
  final VoidCallback onTopBoundary;
  final double crossSpacing;
  final double mainSpacing;
  final VoidCallback? onNearEnd;
  final EdgeInsets padding;

  /// Under the last row (a spinner while the next page loads).
  final Widget? footer;

  @override
  State<KTvFocusGrid> createState() => KTvFocusGridState();
}

class KTvFocusGridState extends State<KTvFocusGrid> with StagedReveal<KTvFocusGrid> {
  final ScrollController _scroll = ScrollController();
  final Map<int, FocusNode> _nodes = {};
  int _last = 0;
  bool _nearEndScheduled = false;

  FocusNode _node(int index) => _nodes.putIfAbsent(index, () => FocusNode(debugLabel: 'ktv-grid[$index]'));

  /// Whether a cell of the grid has focus.
  bool get hasFocus => _nodes.values.any((node) => node.hasFocus);

  /// The cell focus rested on last.
  int get lastIndex => _last;

  /// Focuses the cell focus rested on last (the first on the first visit).
  bool focusInitial() {
    if (widget.itemCount == 0) return false;
    return _focus(_last.clamp(0, widget.itemCount - 1));
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  double _rowOffset(int row) =>
      widget.headerExtent + widget.padding.top + row * (widget.cellHeight + widget.mainSpacing);

  /// Focuses cell [index], scrolling its row in first when the sliver has not
  /// built it. True when focus moved (now or in the next frames).
  bool _focus(int index, {int tries = 0}) {
    if (index < 0 || index >= widget.itemCount) return false;
    final node = _node(index);
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
      return true;
    }
    // A cell the staged reveal has not built yet: build up to its row now.
    final needed = (index ~/ widget.columns + 1) * widget.columns;
    if (needed > _shown) {
      revealAtLeast(needed);
      setState(() {});
    }
    if (tries >= 4 || !_scroll.hasClients) return false;
    final row = index ~/ widget.columns;
    final position = _scroll.position;
    final target = (_rowOffset(row) - position.viewportDimension * 0.3).clamp(0.0, position.maxScrollExtent);
    _scroll.jumpTo(target);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _focus(index, tries: tries + 1);
      })
      ..scheduleFrame();
    return true;
  }

  KeyEventResult _onKey(int index, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final columns = widget.columns;
    final count = widget.itemCount;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index % columns > 0) _focus(index - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index % columns < columns - 1 && index + 1 < count) _focus(index + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (index < columns) {
        widget.onTopBoundary();
      } else {
        _focus(index - columns);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (index + columns < count) {
        _focus(index + columns);
      } else if (index ~/ columns < (count - 1) ~/ columns) {
        // A shorter last row: land on its last cell.
        _focus(count - 1);
      } else {
        final footer = widget.footerNode;
        if (footer != null && footer.context != null && footer.canRequestFocus) footer.requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onCellFocus(int index, bool focused, BuildContext cellContext) {
    if (!focused) return;
    _last = index;
    final position = Scrollable.maybeOf(cellContext)?.position;
    if (position == null || !position.hasViewportDimension) return;
    final box = cellContext.findRenderObject();
    if (box == null) return;
    final duration = KMotion.d(context, KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll));
    // The first row goes with the top of the grid when both fit: what is over it is not cut in half.
    if (index < widget.columns && _rowOffset(0) + widget.cellHeight <= position.viewportDimension) {
      if (position.pixels > 0) {
        unawaited(KMotion.scrollTo(_scroll, 0, duration: duration, curve: KTvKeyRepeat.curve));
      }
      return;
    }
    unawaited(position.ensureVisible(box, alignment: 0.3, duration: duration, curve: KTvKeyRepeat.curve));
  }

  int _shown = 0;

  @override
  Widget build(BuildContext context) {
    final count = widget.itemCount;
    // First load of a big grid: rows are built over the next frames, not all
    // the ones the cache extent reaches in one (reduced tier only).
    final shown = _shown = revealCount(
      count,
      initial: widget.columns * 2,
      perFrame: widget.columns,
      enabled: KTvPerf.tight,
    );
    return CustomScrollView(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      scrollCacheExtent: KTvPerf.gridCacheExtent(widget.cellHeight),
      slivers: [
        if (widget.header != null) SliverToBoxAdapter(child: widget.header),
        SliverPadding(
          padding: widget.padding,
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: widget.columns,
              crossAxisSpacing: widget.crossSpacing,
              mainAxisSpacing: widget.mainSpacing,
              mainAxisExtent: widget.cellHeight,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (widget.onNearEnd != null && index >= count - widget.columns * 2 && !_nearEndScheduled) {
                  // Once per frame, however many cells of the last rows built.
                  _nearEndScheduled = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _nearEndScheduled = false;
                    if (mounted) widget.onNearEnd?.call();
                  });
                }
                // The cell's own context: the builder's `context` is the whole
                // sliver's, and revealing that scrolled the grid by a row (and
                // took the focused first row off the top) on every focus.
                return Builder(
                  builder: (cellContext) => Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, event) => _onKey(index, event),
                    onFocusChange: (focused) => _onCellFocus(index, focused, cellContext),
                    child: widget.itemBuilder(context, index, _node(index)),
                  ),
                );
              },
              childCount: shown,
              // Cards are their own repaint boundary (see KTvFocusable).
              addRepaintBoundaries: !KTvPerf.tight,
              addAutomaticKeepAlives: false,
              addSemanticIndexes: false,
            ),
          ),
        ),
        if (widget.footer != null) SliverToBoxAdapter(child: widget.footer),
      ],
    );
  }
}

/// A vertical list of rows (the Explore and Recommended views) that builds
/// them lazily and, on the reduced tier, adds the rows of a freshly loaded
/// list a few per frame ([KTvPerf.initialRows] first) instead of every row the
/// first layout reaches.
class KTvStagedList extends StatefulWidget {
  const KTvStagedList({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.itemBuilder,
    this.padding,
  });

  final ScrollController controller;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry? padding;

  @override
  State<KTvStagedList> createState() => _KTvStagedListState();
}

class _KTvStagedListState extends State<KTvStagedList> with StagedReveal<KTvStagedList> {
  @override
  Widget build(BuildContext context) {
    final shown = revealCount(
      widget.itemCount,
      initial: KTvPerf.initialRows,
      perFrame: KTvPerf.rowsPerFrame,
      enabled: KTvPerf.tight,
    );
    return ListView.builder(
      controller: widget.controller,
      clipBehavior: Clip.hardEdge,
      padding: widget.padding,
      addAutomaticKeepAlives: false,
      scrollCacheExtent: KTvPerf.pageCacheExtent(),
      itemCount: shown,
      itemBuilder: widget.itemBuilder,
    );
  }
}
