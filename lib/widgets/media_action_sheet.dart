import 'package:flutter/material.dart';

import '../i18n/strings.g.dart';
import '../kinora/sheet_menu.dart';

/// One entry of the phone title-action sheet. [value] is the same token the
/// popup menu returns, so both presentations share one dispatcher.
class MediaSheetAction {
  const MediaSheetAction({required this.value, required this.icon, required this.label, this.destructive = false});

  final String value;
  final IconData icon;
  final String label;
  final bool destructive;
}

/// Kinora phone presentation of a title's action menu (mockup "Acciones del
/// título"): header, quick-action tiles, the main group, an optional
/// "Administrar" group and a trailing group of destructive actions.
///
/// It only regroups [actions]; availability stays decided by the caller, so
/// nothing offered by the popup menu disappears here.
class MediaActionSheet extends StatelessWidget {
  const MediaActionSheet({
    super.key,
    required this.title,
    required this.actions,
    required this.onSelected,
    this.subtitle,
    this.poster,
    this.versionValue,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final Widget? poster;
  final List<MediaSheetAction> actions;

  /// Current version ("4K"), shown as the value of the version row.
  final String? versionValue;
  final ValueChanged<String> onSelected;
  final VoidCallback? onClose;

  static const _adminValues = ['edit_metadata', 'quick_tag', 'match', 'unmatch'];
  static const _mainFirst = ['play_version', 'fileinfo', 'play_external', 'rate', 'show_link'];
  static const _chevronValues = {'play_version', 'add_to'};

  /// Which entries become quick tiles, in tile order. The watched toggle is
  /// ONE tile: "mark watched", or "mark unwatched" only when that is the sole
  /// watched action (a partly watched item offers both; its second action
  /// stays in the main group).
  static List<String> quickValues(List<MediaSheetAction> actions) {
    final has = {for (final a in actions) a.value};
    return [
      if (has.contains('play_from_beginning')) 'play_from_beginning',
      if (has.contains('play_trailer')) 'play_trailer',
      if (has.contains('watch')) 'watch' else if (has.contains('unwatch')) 'unwatch',
      if (has.contains('download')) 'download',
    ];
  }

  String _tileLabel(MediaSheetAction a) => switch (a.value) {
    'play_from_beginning' => t.kinoraMenu.fromStart,
    'play_trailer' => t.kinoraMenu.trailer,
    'watch' => t.kinoraMenu.markWatched,
    'unwatch' => t.kinoraMenu.markUnwatched,
    'download' => t.kinoraMenu.download,
    _ => a.label,
  };

  String _rowLabel(MediaSheetAction a) => a.value == 'play_version' ? t.kinoraMenu.version : a.label;

  Widget _row(MediaSheetAction a, {bool autofocus = false}) => KSheetRow(
    key: ValueKey('kmenu-row-${a.value}'),
    autofocus: autofocus,
    icon: a.icon,
    label: _rowLabel(a),
    value: a.value == 'play_version' ? versionValue : null,
    chevron: _chevronValues.contains(a.value),
    destructive: a.destructive || a.value == 'unmatch',
    onTap: () => onSelected(a.value),
  );

  @override
  Widget build(BuildContext context) {
    final quick = quickValues(actions);
    final admin = <MediaSheetAction>[];
    final trailing = <MediaSheetAction>[];
    final main = <MediaSheetAction>[];
    for (final a in actions) {
      if (quick.contains(a.value)) continue;
      if (_adminValues.contains(a.value)) {
        admin.add(a);
      } else if (a.destructive) {
        trailing.add(a);
      } else {
        main.add(a);
      }
    }
    admin.sort((a, b) => _adminValues.indexOf(a.value).compareTo(_adminValues.indexOf(b.value)));
    // Stable: ranked entries first, the rest in the order the menu built them.
    final ranked = [for (final v in _mainFirst) ...main.where((a) => a.value == v)];
    final rest = main.where((a) => !_mainFirst.contains(a.value));
    // TV: the D-pad starts on the first tile (else on the first row).
    final firstQuick = quick.isEmpty ? null : quick.first;
    final firstRow = quick.isEmpty && main.isNotEmpty ? [...ranked, ...rest].first : null;

    return KSheetMenuBody(
      children: [
        KSheetMenuHeader(title: title, subtitle: subtitle, poster: poster, onClose: onClose),
        if (quick.isNotEmpty)
          KQuickActionRow(
            tiles: [
              for (final v in quick)
                for (final a in actions.where((a) => a.value == v).take(1))
                  KQuickActionTile(
                    key: ValueKey('kmenu-tile-${a.value}'),
                    autofocus: a.value == firstQuick,
                    icon: a.icon,
                    label: _tileLabel(a),
                    onTap: () => onSelected(a.value),
                  ),
            ],
          ),
        if (main.isNotEmpty)
          KSheetGroup(
            key: const ValueKey('kmenu-main-group'),
            children: [
              for (final a in [...ranked, ...rest]) _row(a, autofocus: identical(a, firstRow)),
            ],
          ),
        if (admin.isNotEmpty)
          KSheetGroup(
            key: const ValueKey('kmenu-admin-group'),
            label: t.kinoraMenu.manage,
            children: [for (final a in admin) _row(a)],
          ),
        if (trailing.isNotEmpty)
          KSheetGroup(key: const ValueKey('kmenu-destructive-group'), children: [for (final a in trailing) _row(a)]),
      ],
    );
  }
}
