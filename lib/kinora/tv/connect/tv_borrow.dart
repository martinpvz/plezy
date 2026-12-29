import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../widgets/app_icon.dart';
import '../../loader.dart';
import '../tv_button.dart';
import '../tv_list.dart';
import '../tv_tokens.dart';
import 'tv_form_page.dart';

class KTvBorrowOption {
  const KTvBorrowOption({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.locked,
    required this.onSelect,
  });

  final Widget leading;
  final String title;
  final String subtitle;

  /// The source profile has a PIN.
  final bool locked;
  final VoidCallback onSelect;
}

/// "Borrow from another profile" on TV.
class KTvBorrow extends StatefulWidget {
  const KTvBorrow({
    super.key,
    required this.title,
    required this.loading,
    required this.failed,
    required this.options,
    required this.onRetry,
  });

  final String title;
  final bool loading;
  final bool failed;
  final List<KTvBorrowOption> options;
  final VoidCallback onRetry;

  @override
  State<KTvBorrow> createState() => _KTvBorrowState();
}

class _KTvBorrowState extends State<KTvBorrow> {
  final _grid = KTvFormGrid();
  final _nodes = <FocusNode>[];
  final _retry = FocusNode(debugLabel: 'KTvBorrow.retry');

  @override
  void initState() {
    super.initState();
    _focusContent();
  }

  @override
  void didUpdateWidget(KTvBorrow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loading && !widget.loading) _focusContent();
  }

  /// The rows arrive after the load (and again after every borrow): the D-pad
  /// goes to the first one, unless it is already on one.
  void _focusContent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final focused = FocusManager.instance.primaryFocus;
      if (_nodes.contains(focused) && focused!.context != null) return;
      _grid.focusFirst();
    });
  }

  @override
  void dispose() {
    _grid.dispose();
    _retry.dispose();
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _message(String text, {String? subtitle, Widget? action}) {
    return KTvFormCard(
      children: [
        const Center(child: AppIcon(Symbols.share_rounded, size: 72, color: Color(0x99FFFFFF))),
        const SizedBox(height: 24),
        Text(text, textAlign: TextAlign.center, style: kTvFormLabel.copyWith(fontSize: 30)),
        if (subtitle != null) ...[
          const SizedBox(height: 12),
          Text(subtitle, textAlign: TextAlign.center, style: kTvFormNote),
        ],
        if (action != null) ...[const SizedBox(height: 32), action],
      ],
    );
  }

  Widget _content() {
    if (widget.loading) {
      return const KTvFormCard(
        children: [SizedBox(height: 200, child: Center(child: KLoader(size: 40)))],
      );
    }
    if (widget.failed) {
      return _message(
        t.profiles.borrowLoadFailed,
        action: KTvButton(
          focusNode: _retry,
          primary: true,
          expand: true,
          icon: Symbols.refresh_rounded,
          label: t.common.retry,
          onSelect: widget.onRetry,
        ),
      );
    }
    final options = widget.options;
    if (options.isEmpty) return _message(t.profiles.borrowEmpty, subtitle: t.profiles.borrowEmptySubtitle);
    return KTvListGroup(
      color: KTvList.pageGroup,
      radius: 28,
      children: [
        for (var i = 0; i < options.length; i++)
          KTvListRow(
            focusNode: _nodes[i],
            height: 128,
            horizontalPadding: 40,
            leading: options[i].leading,
            label: options[i].title,
            subtitle: options[i].subtitle,
            trailing: _Trailing(locked: options[i].locked),
            onSelect: options[i].onSelect,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.loading || widget.failed ? 0 : widget.options.length;
    while (_nodes.length < count) {
      _nodes.add(FocusNode(debugLabel: 'KTvBorrow.${_nodes.length}'));
    }
    _grid.rows = [
      if (widget.failed) [_retry],
      for (var i = 0; i < count; i++) [_nodes[i]],
    ];
    return KTvFormPage(grid: _grid, title: widget.title, subtitle: t.profiles.borrowExplain, child: _content());
  }
}

/// The lock of a PIN-protected source and the "+", in the row's colour.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    final color = KTvRowFocused.of(context) ? KTv.onFocus : const Color(0xFFFFFFFF);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (locked) ...[
          AppIcon(
            Symbols.lock_rounded,
            fill: 1,
            size: 26,
            color: color.withValues(alpha: 0.6),
            semanticLabel: t.profiles.pinProtectionLabel,
          ),
          const SizedBox(width: 20),
        ],
        AppIcon(Symbols.add_rounded, size: 34, weight: 600, color: color),
      ],
    );
  }
}
