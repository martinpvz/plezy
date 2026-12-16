import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/desktop.dart';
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
}
