import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_library.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../utils/content_utils.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/library_management_sheet.dart' show ContextMenuItem;
import 'tv_list.dart';
import 'tv_side_panel.dart';

/// "Manage Libraries" on Kinora TV: the side panel lists the libraries; a
/// library opens its actions (hide or show, move up / down, and the server's
/// admin actions) in a second panel over it.
class KTvLibraryManagePanel extends StatefulWidget {
  const KTvLibraryManagePanel({
    super.key,
    required this.librariesProvider,
    required this.onReorder,
    required this.onToggleVisibility,
    required this.menuItems,
    required this.onMenuAction,
  });

  final LibrariesProvider librariesProvider;
  final void Function(List<MediaLibrary> order) onReorder;
  final void Function(MediaLibrary library) onToggleVisibility;
  final List<ContextMenuItem> Function(MediaLibrary library) menuItems;
  final void Function(String action, MediaLibrary library) onMenuAction;

  @override
  State<KTvLibraryManagePanel> createState() => _KTvLibraryManagePanelState();
}

class _KTvLibraryManagePanelState extends State<KTvLibraryManagePanel> {
  /// One node per library, so a moved row keeps the D-pad.
  final Map<String, FocusNode> _nodes = {};

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _open(MediaLibrary library) {
    unawaited(
      showKTvSidePanel<void>(
        context,
        builder: (_) => _LibraryActions(owner: widget, libraryKey: library.globalKey),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hidden = context.watch<HiddenLibrariesProvider>().hiddenLibraryKeys;
    return ListenableBuilder(
      listenable: widget.librariesProvider,
      builder: (context, _) {
        final libraries = widget.librariesProvider.libraries;
        final servers = {for (final library in libraries) ?library.serverId};
        return KTvPanelScaffold(
          title: t.libraries.manageLibraries,
          body: KTvListGroup(
            children: [
              for (var i = 0; i < libraries.length; i++)
                KTvListRow(
                  key: ValueKey(libraries[i].globalKey),
                  focusNode: _nodes.putIfAbsent(libraries[i].globalKey, FocusNode.new),
                  autofocus: i == 0,
                  icon: ContentTypeHelper.getLibraryIcon(libraries[i].kind.id),
                  label: libraries[i].title,
                  subtitle: servers.length > 1 ? libraries[i].serverName : null,
                  trailing: hidden.contains(libraries[i].globalKey)
                      ? AppIcon(Symbols.visibility_off_rounded, size: 30, semanticLabel: t.libraries.showLibrary)
                      : null,
                  chevron: true,
                  onSelect: () => _open(libraries[i]),
                ),
            ],
          ),
          footer: KTvPanelButton(label: t.common.close, onSelect: () => Navigator.of(context).pop()),
        );
      },
    );
  }
}

class _LibraryActions extends StatelessWidget {
  const _LibraryActions({required this.owner, required this.libraryKey});

  final KTvLibraryManagePanel owner;
  final String libraryKey;

  void _move(int from, int delta) {
    final order = [...owner.librariesProvider.libraries];
    final to = from + delta;
    if (to < 0 || to >= order.length) return;
    order.insert(to, order.removeAt(from));
    owner.onReorder(order);
  }

  @override
  Widget build(BuildContext context) {
    final isHidden = context.watch<HiddenLibrariesProvider>().hiddenLibraryKeys.contains(libraryKey);
    return ListenableBuilder(
      listenable: owner.librariesProvider,
      builder: (context, _) {
        final libraries = owner.librariesProvider.libraries;
        final index = libraries.indexWhere((library) => library.globalKey == libraryKey);
        // Gone while the panel was open (its server dropped).
        if (index < 0) {
          return KTvPanelScaffold(
            title: t.libraries.manageLibraries,
            body: const SizedBox.shrink(),
            footer: KTvPanelButton(label: t.common.close, autofocus: true, onSelect: () => Navigator.of(context).pop()),
          );
        }
        final library = libraries[index];
        return KTvPanelScaffold(
          title: library.title,
          body: KTvListGroup(
            children: [
              KTvListRow(
                autofocus: true,
                icon: isHidden ? Symbols.visibility_rounded : Symbols.visibility_off_rounded,
                label: isHidden ? t.libraries.showLibrary : t.libraries.hideLibrary,
                onSelect: () => owner.onToggleVisibility(library),
              ),
              KTvListRow(
                icon: Symbols.arrow_upward_rounded,
                label: t.libraries.moveUp,
                enabled: index > 0,
                onSelect: () => _move(index, -1),
              ),
              KTvListRow(
                icon: Symbols.arrow_downward_rounded,
                label: t.libraries.moveDown,
                enabled: index < libraries.length - 1,
                onSelect: () => _move(index, 1),
              ),
              for (final item in owner.menuItems(library))
                KTvListRow(
                  icon: item.icon,
                  label: item.label,
                  destructive: item.isDestructive,
                  onSelect: () {
                    Navigator.of(context).pop();
                    owner.onMenuAction(item.value, library);
                  },
                ),
            ],
          ),
          footer: KTvPanelButton(label: t.common.close, onSelect: () => Navigator.of(context).pop()),
        );
      },
    );
  }
}
