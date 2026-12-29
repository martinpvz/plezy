import 'package:flutter/material.dart';

import '../tv_list.dart';
import 'tv_form_page.dart';

class KTvConnectionOption {
  const KTvConnectionOption({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onSelect,
  });

  /// The brand mark; it takes the row's foreground colour.
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onSelect;
}

/// "Add connection" on TV: one row per way to add a server.
class KTvAddConnection extends StatefulWidget {
  const KTvAddConnection({super.key, required this.title, required this.options});

  final String title;
  final List<KTvConnectionOption> options;

  @override
  State<KTvAddConnection> createState() => _KTvAddConnectionState();
}

class _KTvAddConnectionState extends State<KTvAddConnection> {
  final _grid = KTvFormGrid();
  final _nodes = <FocusNode>[];

  @override
  void dispose() {
    _grid.dispose();
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    while (_nodes.length < options.length) {
      _nodes.add(FocusNode(debugLabel: 'KTvAddConnection.${_nodes.length}'));
    }
    _grid.rows = [
      for (var i = 0; i < options.length; i++) [_nodes[i]],
    ];
    return KTvFormPage(
      grid: _grid,
      title: widget.title,
      child: KTvListGroup(
        color: KTvList.pageGroup,
        radius: 28,
        children: [
          for (var i = 0; i < options.length; i++)
            KTvListRow(
              focusNode: _nodes[i],
              autofocus: i == 0,
              height: 128,
              horizontalPadding: 40,
              leading: options[i].leading,
              label: options[i].title,
              subtitle: options[i].subtitle,
              chevron: true,
              onSelect: options[i].onSelect,
            ),
        ],
      ),
    );
  }
}
