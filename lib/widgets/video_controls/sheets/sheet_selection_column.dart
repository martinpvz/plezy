import 'dart:async';

import 'package:flutter/material.dart';

import '../../../kinora/phone_layout.dart';
import '../../../kinora/sheet_menu.dart';
import '../../../utils/scroll_utils.dart';
import '../../../widgets/overlay_sheet.dart';
import 'sheet_column_header.dart';

/// Per-row handle handed to [SheetSelectionColumn.itemBuilder].
abstract class SheetSelectionColumnScope {
  /// Key for the row at [index]. Only the first row is keyed, so the one-time
  /// initial scroll can measure a real item height.
  Key? keyFor(int index);

  /// Runs an async selection: re-entrant taps are ignored while one is in
  /// flight, a progress bar is shown meanwhile, and the sheet is closed once
  /// [action] completes.
  void runExclusive(Future<void> Function() action);
}

/// Shared scaffold for the selectable columns inside the video control sheets:
/// an optional header, a one-shot scroll to the selected row, the async
/// selection guard, the scrolling list, and an optional footer.
class SheetSelectionColumn extends StatefulWidget {
  /// Header text, or null to omit the header entirely.
  final String? headerLabel;
  final int itemCount;

  /// Row to scroll into view on first build; ignored when null or <= 0.
  final int? initialIndex;
  final Widget Function(BuildContext context, int index, SheetSelectionColumnScope scope) itemBuilder;
  final List<Widget> footer;

  const SheetSelectionColumn({
    super.key,
    this.headerLabel,
    required this.itemCount,
    required this.initialIndex,
    required this.itemBuilder,
    this.footer = const [],
  });

  @override
  State<SheetSelectionColumn> createState() => _SheetSelectionColumnState();
}

class _SheetSelectionColumnState extends State<SheetSelectionColumn> implements SheetSelectionColumnScope {
  final _initialScroll = InitialItemScrollController();
  final _chosenKey = GlobalKey();
  bool _selectionPending = false;
  bool _revealedChosen = false;

  @override
  void dispose() {
    _initialScroll.dispose();
    super.dispose();
  }

  @override
  Key? keyFor(int index) => index == 0 ? _initialScroll.firstItemKey : null;

  @override
  void runExclusive(Future<void> Function() action) => unawaited(_select(action));

  Future<void> _select(Future<void> Function() action) async {
    if (_selectionPending) return;
    setState(() => _selectionPending = true);
    try {
      await action();
      if (mounted) OverlaySheetController.of(context).close();
    } finally {
      if (mounted) setState(() => _selectionPending = false);
    }
  }

  /// Kinora: the rows are a group in the page's own scroll, so the chosen one is brought into view with its
  /// context once, after the first layout (the list controller of the Plezy path is not there).
  void _revealChosen() {
    final index = widget.initialIndex;
    if (_revealedChosen || index == null || index <= 2) return;
    _revealedChosen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _chosenKey.currentContext;
      if (!mounted || context == null) return;
      Scrollable.ensureVisible(context, alignment: 0.5);
    });
  }

  Widget _buildKinora(BuildContext context) {
    _revealChosen();
    final chosen = widget.initialIndex;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.headerLabel != null) KSheetSectionLabel(widget.headerLabel!),
        KSheetGroup(
          children: [
            for (var i = 0; i < widget.itemCount; i++)
              KeyedSubtree(key: i == chosen ? _chosenKey : null, child: widget.itemBuilder(context, i, this)),
          ],
        ),
        // A pick in flight: a thin bar under the group (the rows stay as they are).
        if (_selectionPending)
          const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2)),
        for (final footer in widget.footer) ...[const SizedBox(height: KSheetMenu.blockGap), footer],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraPhoneLayout(context)) return _buildKinora(context);
    _initialScroll.maybeScrollTo(widget.initialIndex);

    return Column(
      mainAxisSize: .min,
      children: [
        if (widget.headerLabel != null) SheetColumnHeader(label: widget.headerLabel!),
        // Reserve the bar's 2px unconditionally: growing the column mid-tap
        // would nudge a content-sized sheet, and the host eases that as a twitch.
        SizedBox(height: 2, child: _selectionPending ? const LinearProgressIndicator(minHeight: 2) : null),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            controller: _initialScroll.controller,
            itemCount: widget.itemCount,
            itemBuilder: (context, index) => widget.itemBuilder(context, index, this),
          ),
        ),
        ...widget.footer,
      ],
    );
  }
}
