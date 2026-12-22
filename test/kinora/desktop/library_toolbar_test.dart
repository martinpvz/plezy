import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/kinora/phone_layout.dart';

void main() {
  setUp(() => debugKinoraDesktopOverride = true);
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('shows the title, tabs and actions on the sidebar-clear inset and reports taps', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KinoraDesktopShell(
            sidebarBuilder: (_, _, _) => const SizedBox(width: 236),
            body: Align(
              alignment: Alignment.topCenter,
              child: KDesktopLibraryToolbar(
                title: const Text('Movies'),
                tabs: const ['All', 'Browse', 'Genres'],
                selectedTab: 0,
                onSelectTab: (i) => log.add('tab:$i'),
                actions: [
                  KToolbarButton(icon: Symbols.tune_rounded, tooltip: 'Options', onPressed: () => log.add('options')),
                  KToolbarButton(
                    icon: Symbols.refresh_rounded,
                    tooltip: 'Refresh',
                    onPressed: () => log.add('refresh'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.getTopLeft(find.text('Movies')).dx, greaterThanOrEqualTo(KDesktop.footprint(collapsed: false)));
    await tester.tap(find.text('Browse'));
    await tester.tap(find.byIcon(Symbols.tune_rounded));
    await tester.tap(find.byIcon(Symbols.refresh_rounded));
    expect(log, ['tab:1', 'options', 'refresh']);
    expect(find.bySemanticsLabel('Options'), findsOneWidget);
  });

  testWidgets('segments and icons take the pointer cursor and a hover highlight', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A desktop window highlights hover; the test host would answer as a touch device.
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: KDesktopSegmented(labels: const ['One', 'Two'], selected: 0, onSelect: (_) {}),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 600));
    await tester.pump();
    Color? fillOf(String label) =>
        ((tester
                    .widget<AnimatedContainer>(
                      find.ancestor(of: find.text(label), matching: find.byType(AnimatedContainer)).first,
                    )
                    .decoration!
                as BoxDecoration)
            .color);
    final before = fillOf('Two');
    await mouse.moveTo(tester.getCenter(find.text('Two')));
    await tester.pumpAndSettle();
    expect(fillOf('Two'), isNot(before));
    expect(
      tester
          .widgetList<MouseRegion>(find.ancestor(of: find.text('Two'), matching: find.byType(MouseRegion)))
          .any((r) => r.cursor == SystemMouseCursors.click),
      isTrue,
    );
    await mouse.removePointer();
  });

  for (final width in [960.0, 1000.0, 760.0]) {
    testWidgets('long Spanish labels at ${width.toInt()} px with the sidebar open do not overflow', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var tab = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => KinoraDesktopShell(
                sidebarBuilder: (_, _, _) => const SizedBox(width: 236),
                body: Align(
                  alignment: Alignment.topCenter,
                  child: KDesktopLibraryToolbar(
                    title: const Text('Películas y documentales'),
                    tabs: const ['Recomendados', 'Explorar', 'Categorías', 'Colecciones', 'Listas de reproducción'],
                    selectedTab: tab,
                    onSelectTab: (i) => setState(() => tab = i),
                    actions: [
                      for (final icon in [Symbols.tune_rounded, Symbols.refresh_rounded, Symbols.sort_rounded])
                        KToolbarButton(icon: icon, tooltip: 'Acción', onPressed: () {}),
                    ],
                    extraActions: const [SizedBox(width: 36, height: 36)],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // The title keeps room and the tabs reach the last one by scrolling.
      expect(tester.getSize(find.text('Películas y documentales')).width, greaterThan(40));
      await tester.tap(find.text('Recomendados'));
      await tester.drag(find.byType(SingleChildScrollView), const Offset(-400, 0));
      await tester.pump();
      await tester.tap(find.text('Listas de reproducción'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Tab reaches the tabs and the icons; Enter presses; the focused one wears the ring', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: KDesktopLibraryToolbar(
              title: const Text('Movies'),
              tabs: const ['All', 'Browse'],
              selectedTab: 0,
              onSelectTab: (i) => log.add('tab:$i'),
              actions: [KToolbarButton(icon: Symbols.tune_rounded, tooltip: 'Options', onPressed: () => log.add('o'))],
            ),
          ),
        ),
      ),
    );
    Finder ring(Finder of) => find.descendant(
      of: find.ancestor(of: of, matching: find.byType(KDesktopHover)),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.position == DecorationPosition.foreground && w.decoration is ShapeDecoration,
      ),
    );
    bool ringed(Finder of) {
      final box = tester.widget<DecoratedBox>(ring(of).first);
      return (box.decoration as ShapeDecoration).shape.dimensions != EdgeInsets.zero;
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ringed(find.text('All')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ringed(find.text('All')), isFalse);
    expect(ringed(find.text('Browse')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ringed(find.byIcon(Symbols.tune_rounded)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['tab:1', 'o']);
  });
}
