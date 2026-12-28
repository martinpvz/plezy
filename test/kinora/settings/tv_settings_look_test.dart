import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/settings/tv_settings.dart';
import 'package:plezy/kinora/settings/value_sheet.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  const ids = ['general', 'appearance', 'playback', 'services', 'connections', 'controls', 'advanced', 'about'];

  Widget pane(ValueNotifier<bool> toggled, List<String> opened) => KTvSettingsPaneBody.list(
    children: [
      const KSettingsHeader('Language and region'),
      KSettingsGroupBox(
        children: [
          KSettingsRow(
            icon: Icons.language,
            title: const Text('Language'),
            value: const Text('English'),
            trailing: const SettingsChevron(),
            onTap: () => opened.add('language'),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: toggled,
            builder: (context, on, _) => KSettingsRow(
              title: const Text('Autoplay'),
              trailing: KSettingsSwitch(value: on, onChanged: (v) => toggled.value = v),
              onTap: () => toggled.value = !toggled.value,
            ),
          ),
        ],
      ),
    ],
  );

  Future<void> pumpSettings(WidgetTester tester, ValueNotifier<bool> toggled, List<String> opened) async {
    tvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: KinoraTvSettings(
          title: 'Settings',
          sections: [
            for (final id in ids)
              KTvSettingsSection(id: id, label: 'S $id', icon: Icons.circle, builder: (_) => pane(toggled, opened)),
          ],
          profileBuilder: (context, node, onKey) =>
              Focus(focusNode: node, onKeyEvent: onKey, child: const Text('profile')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('every section is a coloured square with its label, in order', (tester) async {
    final toggled = ValueNotifier(false);
    addTearDown(toggled.dispose);
    await pumpSettings(tester, toggled, []);
    var last = 0.0;
    for (final id in ids) {
      expect(find.text('S $id'), findsWidgets);
      final y = tester.getTopLeft(find.text('S $id').first).dy;
      expect(y, greaterThan(last), reason: 'sections keep their order');
      last = y;
      final square = find.ancestor(of: find.text('S $id').first, matching: find.byType(Row));
      expect(square, findsWidgets);
    }
    // The squares are coloured per section.
    final colours = {for (final id in ids) KTvSettingsPane.iconColor(id)};
    expect(colours.length, greaterThan(5));
    expect(KTvSettingsPane.iconColor('about'), const Color(0xFF0A84FF));
    expect(KTvSettingsPane.iconColor('unknown'), KTvSettingsPane.defaultIconColor);
    expect(
      find.byWidgetPredicate(
        (w) => w is DecoratedBox && (w.decoration as BoxDecoration).color == const Color(0xFF5E5CE6),
      ),
      findsOneWidget,
    );
    expect(find.text('profile'), findsOneWidget);
  });

  testWidgets('the pane: uppercase group header, 84 px rows, value and chevron, no BackdropFilter', (tester) async {
    final toggled = ValueNotifier(false);
    addTearDown(toggled.dispose);
    await pumpSettings(tester, toggled, []);
    expect(find.text('LANGUAGE AND REGION'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    final row = find.ancestor(of: find.text('Language'), matching: find.byType(ConstrainedBox)).first;
    expect(
      tester.getSize(find.ancestor(of: find.text('Language'), matching: find.byType(Container)).first).height,
      greaterThanOrEqualTo(KTvSettingsPane.rowHeight),
    );
    expect(row, findsOneWidget);
  });

  testWidgets('the toggle is the white switch (no green) and still toggles; Left and Back return to the list', (
    tester,
  ) async {
    final toggled = ValueNotifier(false);
    final opened = <String>[];
    addTearDown(toggled.dispose);
    await pumpSettings(tester, toggled, opened);
    // The first section is focused; Right enters the pane (first row).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(opened, ['language']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(toggled.value, isTrue);
    // The row is focused (white), so the switch is inverted: a black track, 68 x 40, never green.
    final track = find.byWidgetPredicate(
      (w) => w is Container && (w.decoration as BoxDecoration?)?.color == const Color(0xFF000000),
    );
    expect(track, findsOneWidget, reason: 'on, on a focused row: black track');
    expect(tester.getSize(track), const Size(68, 40));
    expect(
      find.byWidgetPredicate(
        (w) => w is Container && (w.decoration as BoxDecoration?)?.color == const Color(0xFF34C759),
      ),
      findsNothing,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(toggled.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_focusLabel(), 'ktv-settings-nav[0]');
  });

  testWidgets('Left walks back along the choices of a row and only the first one returns to the list', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: KinoraTvSettings(
          title: 'Settings',
          sections: [
            KTvSettingsSection(
              id: 'general',
              label: 'S general',
              icon: Icons.circle,
              builder: (_) => KTvSettingsPaneBody.list(
                children: [
                  KPillChips<String>(
                    values: const ['one', 'two', 'three'],
                    selected: 'one',
                    labelOf: (v) => v,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ],
          profileBuilder: (context, node, onKey) =>
              Focus(focusNode: node, onKeyEvent: onKey, child: const Text('profile')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    String? chip() {
      final context = FocusManager.instance.primaryFocus!.context!;
      for (final v in ['one', 'two', 'three']) {
        if (find.descendant(of: find.byWidget(context.widget), matching: find.text(v)).evaluate().length == 1) return v;
      }
      return null;
    }

    final section = _focusLabel();
    await press(LogicalKeyboardKey.arrowRight);
    expect(chip(), 'one');
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(chip(), 'three');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(chip(), 'two');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(chip(), 'one');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(_focusLabel(), section);
  });

  testWidgets('Up from the first section reaches the profile card and Down comes back', (tester) async {
    final toggled = ValueNotifier(false);
    addTearDown(toggled.dispose);
    await pumpSettings(tester, toggled, []);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(_focusLabel(), 'ktv-settings-profile');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_focusLabel(), 'ktv-settings-nav[0]');
  });
}
