import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/settings/choice_sheets.dart';
import 'package:plezy/kinora/settings/tv_settings.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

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

  testWidgets('KFormSheetBody: requesting the save focus node focuses Guardar', (tester) async {
    tvScreen(tester);
    FocusNode? save;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: KFormSheetBody(
              title: 'Form',
              onSave: () async {},
              contentBuilder: (context, setState, saveFocus) {
                save = saveFocus;
                return const TextField(autofocus: true);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(save!.hasFocus, isFalse);
    save!.requestFocus();
    await tester.pump();
    expect(save!.hasFocus, isTrue);
    expect(FocusManager.instance.primaryFocus, same(save));
    expect(
      find.descendant(of: find.byKey(const ValueKey('kform-save')), matching: find.text(t.common.save)),
      findsOneWidget,
    );
  });

  List<KTvSettingsSection> sections(int n, {WidgetBuilder? builder}) => [
    for (var i = 0; i < n; i++)
      KTvSettingsSection(
        id: 's$i',
        label: 'Section $i',
        icon: Icons.circle,
        builder: builder ?? (_) => Focus(debugLabel: 'row$i', child: Text('page $i')),
      ),
  ];

  Widget host(Widget child) => MaterialApp(home: child);

  group('KinoraTvSettings', () {
    testWidgets('shrinking the sections clamps the selection and drops a pending commit', (tester) async {
      tvScreen(tester);
      await tester.pumpWidget(host(KinoraTvSettings(title: 'Ajustes', sections: sections(4))));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      // The rest timer for section 3 is pending; the list shrinks under it.
      await tester.pumpWidget(host(KinoraTvSettings(title: 'Ajustes', sections: sections(2))));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('page 1'), findsOneWidget);
    });

    testWidgets('empty sections do not crash, and recover when sections return', (tester) async {
      tvScreen(tester);
      await tester.pumpWidget(host(KinoraTvSettings(title: 'Ajustes', sections: sections(2))));
      await tester.pump();
      await tester.pumpWidget(host(KinoraTvSettings(title: 'Ajustes', sections: const [])));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('Ajustes'), findsOneWidget);
      await tester.pumpWidget(host(KinoraTvSettings(title: 'Ajustes', sections: sections(2))));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('page 0'), findsOneWidget);
    });

    testWidgets('entering the pane waits for a page that loads its rows late', (tester) async {
      tvScreen(tester);
      final ready = ValueNotifier(false);
      addTearDown(ready.dispose);
      await tester.pumpWidget(
        host(
          KinoraTvSettings(
            title: 'Ajustes',
            sections: sections(
              1,
              builder: (_) => ValueListenableBuilder<bool>(
                valueListenable: ready,
                builder: (_, on, _) => on ? Focus(debugLabel: 'late-row', child: const Text('row')) : const SizedBox(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      // ~0.5 s of frames pass with nothing focusable in the pane yet.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('late-row'));
      ready.value = true;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'late-row');
    });
  });
}
