import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/desktop/settings_two_pane.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/tv_settings.dart';

List<KTvSettingsSection> _sections() => [
  KTvSettingsSection(
    id: 'a',
    label: 'General',
    icon: Symbols.settings_rounded,
    builder: (c) => Center(
      child: TextButton(
        onPressed: () =>
            Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('deeper page')))),
        child: const Text('Open deeper'),
      ),
    ),
  ),
  KTvSettingsSection(
    id: 'b',
    label: 'Playback',
    icon: Symbols.play_circle_rounded,
    builder: (_) => const Text('rows b'),
  ),
];

Widget _app({KinoraSettingsController? controller, ValueChanged<String>? onOpened}) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => KinoraDesktopSettings(
              tablet: true,
              title: 'Settings',
              sections: _sections(),
              controller: controller,
              onOpened: onOpened,
            ),
          ),
        ),
        child: const Text('launch'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester, Widget app, {Size size = const Size(1194, 834)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.tap(find.text('launch'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => debugKinoraPhoneLayoutOverride = true);
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('list at the left, first page selected, touch-sized rows, page in a readable column', (tester) async {
    await _open(tester, _app());
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Open deeper'), findsOneWidget); // first page on show
    final general = tester.getRect(
      find.ancestor(of: find.text('General').first, matching: find.byType(AnimatedContainer)),
    );
    final playback = tester.getRect(find.ancestor(of: find.text('Playback'), matching: find.byType(AnimatedContainer)));
    expect(general.height, greaterThanOrEqualTo(44));
    expect(playback.height, greaterThanOrEqualTo(44));
    expect(general.right, lessThan(400));
    final page = tester.getRect(find.byType(TextButton).last);
    expect(page.left, greaterThan(general.right));
  });

  testWidgets('page content stays in the reading column on a big iPad', (tester) async {
    await _open(tester, _app(), size: const Size(1366, 1024));
    expect(
      tester.getSize(find.byType(Navigator).last).width,
      lessThanOrEqualTo(KinoraDesktopSettings.tabletPageMaxWidth + 32),
    );
  });

  testWidgets('Back closes the page open in the pane first, then leaves Settings', (tester) async {
    final opened = <String>[];
    await _open(tester, _app(onOpened: opened.add));
    await tester.tap(find.text('Open deeper'));
    await tester.pumpAndSettle();
    expect(find.text('deeper page'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('deeper page'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Playback'));
    await tester.pumpAndSettle();
    expect(find.text('rows b'), findsOneWidget);
    expect(opened, ['b']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsNothing);
    expect(find.text('launch'), findsOneWidget);
  });

  testWidgets('the controller picks the category from outside (a page that was open when the tablet turned)', (
    tester,
  ) async {
    final controller = KinoraSettingsController();
    await _open(tester, _app(controller: controller));
    controller.select('b');
    await tester.pumpAndSettle();
    expect(find.text('rows b'), findsOneWidget);
  });

  testWidgets('two columns only for a landscape tablet wide enough', (tester) async {
    late bool two;
    Widget probe() => MaterialApp(
      home: Builder(
        builder: (c) {
          two = KinoraDesktopSettings.tabletTwoPane(c);
          return const SizedBox();
        },
      ),
    );
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (size, expected) in [
      (const Size(1194, 834), true),
      (const Size(1366, 1024), true),
      (const Size(834, 1194), false), // portrait
      (const Size(700, 640), false), // split screen / Stage Manager
      (const Size(412, 915), false), // phone
      (const Size(915, 412), false), // phone landscape
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(probe());
      expect(two, expected, reason: '$size');
    }
  });
}
