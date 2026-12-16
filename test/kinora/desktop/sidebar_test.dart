import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/theme/kinora_look.dart';

Widget _sidebar({
  bool collapsed = false,
  String selected = 'discover',
  List<String>? log,
  List<KinoraSidebarLibrary> libs = const [],
}) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.centerLeft,
        child: KinoraSidebar(
          collapsed: collapsed,
          onToggleCollapsed: () => log?.add('toggle'),
          items: const [
            KinoraSidebarItem(id: 'discover', icon: Symbols.home_rounded, label: 'Inicio'),
            KinoraSidebarItem(id: 'movies', icon: Symbols.movie_rounded, label: 'Peliculas'),
          ],
          selectedItemId: selected,
          onSelectItem: (id) => log?.add('item:$id'),
          libraries: libs,
          onSelectLibrary: (id) => log?.add('lib:$id'),
          onSearch: () => log?.add('search'),
          onSettings: () => log?.add('settings'),
          avatar: const SizedBox.shrink(),
          profileName: 'Ana',
          searchLabel: 'Buscar',
          librariesLabel: 'Bibliotecas',
          settingsLabel: 'Ajustes',
          collapseLabel: 'Ocultar',
          expandLabel: 'Mostrar',
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('expanded sidebar lists nav items and libraries and reports taps', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = <String>[];
    await tester.pumpWidget(
      _sidebar(
        log: log,
        libs: const [KinoraSidebarLibrary(id: 'l1', title: 'Cine 4K', icon: Symbols.movie_rounded)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Bibliotecas'), findsOneWidget);
    expect(find.text('Cine 4K'), findsOneWidget);
    await tester.tap(find.text('Peliculas'));
    await tester.tap(find.text('Cine 4K'));
    await tester.tap(find.text('Buscar'));
    expect(log, ['item:movies', 'lib:l1', 'search']);
  });

  testWidgets('selected nav item is exposed as selected', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_sidebar(selected: 'movies'));
    await tester.pumpAndSettle();
    // ignore: deprecated_member_use
    expect(tester.getSemantics(find.text('Peliculas')).hasFlag(SemanticsFlag.isSelected), isTrue);
    // ignore: deprecated_member_use
    expect(tester.getSemantics(find.text('Inicio')).hasFlag(SemanticsFlag.isSelected), isFalse);
    handle.dispose();
  });

  testWidgets('collapsed sidebar folds to the 68px rail', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_sidebar());
    await tester.pumpAndSettle();
    final open = tester.getSize(find.byType(KinoraSidebar)).width;
    await tester.pumpWidget(_sidebar(collapsed: true));
    await tester.pumpAndSettle();
    final rail = tester.getSize(find.byType(KinoraSidebar)).width;
    expect(open, KDesktop.width);
    expect(rail, KDesktop.railWidth);
  });

  testWidgets('gate: desktop override enables the Kinora layout, off keeps it unchanged', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    debugKinoraDesktopOverride = true;
    expect(kinoraDesktop(ctx), isTrue);
    expect(kinoraPhoneLayout(ctx), isTrue);
    expect(kinoraTablet(ctx), isTrue);
    expect(isKinoraPhoneLook, isTrue);
    debugKinoraDesktopOverride = false;
    expect(kinoraDesktop(ctx), isFalse);
    expect(kinoraSidebarInset(ctx), 0);
  });

  testWidgets('desktop shell insets content by the sidebar footprint, rail when narrow', (tester) async {
    debugKinoraDesktopOverride = true;
    double? left;
    Widget app() => MaterialApp(
      home: KinoraDesktopShell(
        body: Builder(
          builder: (c) {
            left = MediaQuery.paddingOf(c).left;
            return const SizedBox.expand();
          },
        ),
        sidebarBuilder: (c, rail, toggle) => KinoraSidebar(
          collapsed: rail,
          onToggleCollapsed: toggle,
          items: const [KinoraSidebarItem(id: 'discover', icon: Symbols.home_rounded, label: 'Inicio')],
          onSelectItem: (_) {},
          onSearch: () {},
          onSettings: () {},
          avatar: const SizedBox.shrink(),
          profileName: 'Ana',
          searchLabel: 'Buscar',
          librariesLabel: 'Bibliotecas',
          settingsLabel: 'Ajustes',
          collapseLabel: 'Ocultar',
          expandLabel: 'Mostrar',
        ),
      ),
    );
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(left, KDesktop.footprint(collapsed: false));
    tester.view.physicalSize = const Size(900, 700);
    await tester.pumpAndSettle();
    expect(left, KDesktop.footprint(collapsed: true));
  });
}
