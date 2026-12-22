import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_sort.dart';
import '../../data/k_library_browse_controller.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';

/// Opens the sort menu of a TV library: the orders the server offers (the
/// phone's sort sheet names) and ascending / descending, the current ones
/// checked. Resolves to the order picked; null when closed. The list follows
/// [controller] (the server's orders may arrive after it opens).
Future<KLibrarySort?> showKTvSortPanel(BuildContext context, KLibraryBrowseController controller) {
  controller.ensureSortOptions();
  return showKTvSidePanel<KLibrarySort>(
    context,
    builder: (panelContext) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _SortPanel(
        current: controller.sort,
        choices: controller.sortChoices,
        onPick: (sort) => Navigator.of(panelContext).pop(sort),
        onClose: () => Navigator.of(panelContext).maybePop(),
      ),
    ),
  );
}

class _SortPanel extends StatelessWidget {
  const _SortPanel({required this.current, required this.choices, required this.onPick, required this.onClose});

  final KLibrarySort current;
  final List<MediaSort> choices;
  final ValueChanged<KLibrarySort> onPick;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final anyChecked = choices.any((o) => o.key == current.key);
    return KTvPanelScaffold(
      title: t.libraries.sortBy,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KTvListGroup(
            children: [
              for (final (i, option) in choices.indexed)
                KTvListRow(
                  key: ValueKey('ktv-sort-${option.key}'),
                  label: option.title,
                  selected: option.key == current.key,
                  autofocus: option.key == current.key || (!anyChecked && i == 0),
                  // Another order opens in its own direction; the current one keeps its.
                  onSelect: () => onPick(
                    KLibrarySort.of(option, descending: option.key == current.key ? current.descending : null),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          KTvListGroup(
            children: [
              KTvListRow(
                key: const ValueKey('ktv-sort-asc'),
                label: t.libraries.sortAscending,
                selected: !current.descending,
                onSelect: () => onPick(current.withDirection(descending: false)),
              ),
              KTvListRow(
                key: const ValueKey('ktv-sort-desc'),
                label: t.libraries.sortDescending,
                selected: current.descending,
                onSelect: () => onPick(current.withDirection(descending: true)),
              ),
            ],
          ),
        ],
      ),
      footer: KTvPanelButton(label: t.common.close, primary: false, onSelect: onClose),
    );
  }
}

/// [label] cut with an ellipsis to fit [maxWidth] in the sort chip, so a long
/// server name never grows the chip row past its space.
String fitKTvChipLabel(String label, {double maxWidth = 320}) {
  const style = TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w600, height: 1);
  final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: 1);
  try {
    for (var n = label.length; n > 0; n--) {
      final text = n == label.length ? label : '${label.substring(0, n).trimRight()}…';
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      if (painter.width <= maxWidth) return text;
    }
    return '…';
  } finally {
    painter.dispose();
  }
}
