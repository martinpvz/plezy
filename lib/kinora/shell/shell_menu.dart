import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../widgets/app_menu.dart';

/// A destination that is not in the Kinora phone tab bar but opens from
/// Home's profile menu (Libraries, Explore, Downloads).
@immutable
class KinoraShellDestination {
  const KinoraShellDestination({required this.id, required this.icon, required this.label});

  /// Opaque id handed back to [KinoraShellMenu.onOpen].
  final String id;
  final IconData icon;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is KinoraShellDestination && other.id == id && other.icon == icon && other.label == label;

  @override
  int get hashCode => Object.hash(id, icon, label);
}

/// Provided by the phone shell's owner (MainScreen) above the tab content:
/// the destinations that left the tab bar, and how to open one. Read it with
/// [kinoraShellMenuEntries] / [openKinoraShellMenuEntry] from a menu.
class KinoraShellMenu extends InheritedWidget {
  const KinoraShellMenu({super.key, required this.destinations, required this.onOpen, required super.child});

  final List<KinoraShellDestination> destinations;
  final ValueChanged<String> onOpen;

  /// Looked up without a dependency: menus read it when they open.
  static KinoraShellMenu? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<KinoraShellMenu>();

  @override
  bool updateShouldNotify(KinoraShellMenu oldWidget) => !listEquals(oldWidget.destinations, destinations);
}

const _menuValuePrefix = 'kinora_shell:';

/// Menu items for the [KinoraShellMenu] above [context], followed by a
/// divider; empty outside the phone shell.
List<AppMenuEntry<String>> kinoraShellMenuEntries(BuildContext context) {
  final destinations = KinoraShellMenu.maybeOf(context)?.destinations ?? const [];
  if (destinations.isEmpty) return const [];
  return [
    for (final destination in destinations)
      AppMenuItem<String>(
        value: '$_menuValuePrefix${destination.id}',
        icon: destination.icon,
        label: destination.label,
      ),
    const AppMenuDivider(),
  ];
}

/// Opens the destination behind a value from [kinoraShellMenuEntries].
/// Returns false for any other menu value.
bool openKinoraShellMenuEntry(BuildContext context, String value) {
  if (!value.startsWith(_menuValuePrefix)) return false;
  KinoraShellMenu.maybeOf(context)?.onOpen(value.substring(_menuValuePrefix.length));
  return true;
}
