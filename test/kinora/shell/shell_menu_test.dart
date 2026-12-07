import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/shell/kinora_shell.dart';
import 'package:plezy/widgets/app_menu.dart';

void main() {
  testWidgets('menu entries list the destinations that left the bar and open them', (tester) async {
    final opened = <String>[];
    late BuildContext inside;
    late BuildContext outside;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          outside = context;
          return KinoraShellMenu(
            destinations: const [
              KinoraShellDestination(id: 'libraries', icon: Symbols.video_library_rounded, label: 'Bibliotecas'),
              KinoraShellDestination(id: 'downloads', icon: Symbols.download_rounded, label: 'Descargas'),
            ],
            onOpen: opened.add,
            child: Builder(
              builder: (context) {
                inside = context;
                return const SizedBox.shrink();
              },
            ),
          );
        },
      ),
    );

    final entries = kinoraShellMenuEntries(inside);
    expect(entries, hasLength(3));
    expect(entries.last, isA<AppMenuDivider<String>>());
    final items = entries.whereType<AppMenuItem<String>>().toList();
    expect(items.map((item) => item.label), ['Bibliotecas', 'Descargas']);

    expect(openKinoraShellMenuEntry(inside, items.last.value), isTrue);
    expect(opened, ['downloads']);
    // Values that are not shell destinations are left to the menu's owner.
    expect(openKinoraShellMenuEntry(inside, 'settings'), isFalse);
    expect(opened, ['downloads']);

    // Outside the phone shell (TV, desktop, tablet) the menu has no entries.
    expect(kinoraShellMenuEntries(outside), isEmpty);
  });
}
