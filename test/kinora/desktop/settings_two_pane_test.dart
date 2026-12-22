import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/tv_settings.dart';

List<KTvSettingsSection> _sections() => [
  KTvSettingsSection(
    id: 'a',
    label: 'General',
    icon: Symbols.settings_rounded,
    subtitle: 'Language',
    builder: (c) => Builder(
      builder: (c) => Center(
        child: TextButton(
          onPressed: () =>
              Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('deeper page')))),
          child: const Text('Open deeper'),
        ),
      ),
    ),
  ),
  KTvSettingsSection(
    id: 'b',
    label: 'Playback',
    icon: Symbols.play_circle_rounded,
    builder: (_) => const Text('playback rows'),
  ),
  KTvSettingsSection(
    id: 'c',
    label: 'About',
    icon: Symbols.info_rounded,
    group: 3,
    builder: (c) => Text('hosted: ${KTvSettingsPaneScope.isHosted(c) ? 'yes' : 'no'}'),
  ),
];

Widget _app() => MaterialApp(
  home: Scaffold(
    body: KinoraDesktopShell(
      sidebarBuilder: (_, _, _) => const SizedBox(width: 236),
      body: KinoraDesktopSettings(title: 'Settings', sections: _sections()),
    ),
  ),
);

void main() {
  setUp(() => debugKinoraDesktopOverride = true);
  tearDown(() => debugKinoraDesktopOverride = null);

  testWidgets('lists the categories left of the selected page, clear of the sidebar', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());

    expect(find.text('Settings'), findsOneWidget);
    for (final label in ['General', 'Playback', 'About']) {
      expect(find.text(label), findsWidgets);
    }
    // First category on show: its label also heads the pane.
    expect(find.text('General'), findsNWidgets(2));
    expect(find.text('Language'), findsOneWidget);
    // List starts after the sidebar footprint (256), pane to the right of it.
    final listLeft = tester.getTopLeft(find.text('Playback')).dx;
    expect(listLeft, greaterThan(KDesktop.footprint(collapsed: false)));
    expect(tester.getTopLeft(find.text('Open deeper')).dx, greaterThan(listLeft + 300));
  });

  testWidgets('selecting a category swaps the right pane in place, hosted without a route', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());

    await tester.tap(find.text('Playback').first);
    await tester.pumpAndSettle();
    expect(find.text('playback rows'), findsOneWidget);
    expect(find.text('Open deeper'), findsNothing);

    await tester.tap(find.text('About').first);
    await tester.pumpAndSettle();
    expect(find.text('hosted: yes'), findsOneWidget);
  });

  testWidgets('a deeper page opens inside the pane and leaves the list in place', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());

    await tester.tap(find.text('Open deeper'));
    await tester.pumpAndSettle();
    expect(find.text('deeper page'), findsOneWidget);
    // The categories are still there, and the page sits in the right pane.
    expect(find.text('Playback'), findsOneWidget);
    expect(tester.getTopLeft(find.text('deeper page')).dx, greaterThan(500));
  });

  testWidgets('a narrow window shows one column: the list, then the page with a back button', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    expect(tester.takeException(), isNull);
    // The list only; no page squeezed beside it.
    expect(find.text('Playback'), findsOneWidget);
    expect(find.text('Open deeper'), findsNothing);
    expect(KinoraDesktopSettings.canPopPane, isFalse);

    await tester.tap(find.text('Playback'));
    await tester.pumpAndSettle();
    expect(find.text('playback rows'), findsOneWidget);
    expect(find.text('About'), findsNothing, reason: 'the list is behind the page');
    expect(tester.takeException(), isNull);
    // Pages lay out on the pane's real, positive width.
    final paneWidth = MediaQuery.sizeOf(tester.element(find.text('playback rows'))).width;
    expect(paneWidth, greaterThan(300));
    expect(paneWidth, lessThanOrEqualTo(600));
    expect(KinoraDesktopSettings.canPopPane, isTrue);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('About'), findsOneWidget);
    expect(find.text('playback rows'), findsNothing);
  });

  testWidgets('a tiny window never gets a negative pane size', (tester) async {
    tester.view.physicalSize = const Size(380, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(MediaQuery.sizeOf(tester.element(find.text('Open deeper'))).width, greaterThan(0));
  });

  testWidgets('back closes a page open in the pane first, via the profile navigator back', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigatorKey = GlobalKey<NavigatorState>();
    final registry = ProfileNavigationRegistry()..attachNavigator(navigatorKey);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Scaffold(
          body: KinoraDesktopShell(
            sidebarBuilder: (_, _, _) => const SizedBox(width: 236),
            body: KinoraDesktopSettings(title: 'Settings', sections: _sections()),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open deeper'));
    await tester.pumpAndSettle();
    expect(find.text('deeper page'), findsOneWidget);
    expect(KinoraDesktopSettings.canPopPane, isTrue);

    expect(await registry.maybePopProfileRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('deeper page'), findsNothing);
    expect(find.text('Open deeper'), findsOneWidget);
    expect(KinoraDesktopSettings.canPopPane, isFalse);
    // Nothing left in the pane: the profile navigator is next (a single page).
    expect(await registry.maybePopProfileRoute(), isFalse);
  });

  testWidgets('Tab reaches the category list, the focused row wears the ring and Enter opens it', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    await tester.pumpWidget(_app());

    bool ringed(String label) {
      final hover = find.ancestor(of: find.text(label).first, matching: find.byType(KDesktopHover));
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: hover.first,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox && w.position == DecorationPosition.foreground && w.decoration is ShapeDecoration,
              ),
            )
            .first,
      );
      return (box.decoration as ShapeDecoration).shape.dimensions != EdgeInsets.zero;
    }

    expect(ringed('Playback'), isFalse);
    var presses = 0;
    // Tab until the "Playback" row takes the focus (the pane has controls too).
    while (!ringed('Playback') && presses++ < 12) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(ringed('Playback'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('playback rows'), findsOneWidget);
  });
}
