import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/screens/settings/appearance_settings_screen.dart';
import 'package:plezy/services/settings_service.dart' hide ThemeMode;
import 'package:plezy/services/settings_service.dart' as settings show ThemeMode;
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/settings_section.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    debugKinoraPhoneLayoutOverride = false;
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  test('TV always paints the Kinora palette, whatever theme was stored', () {
    for (final mode in settings.ThemeMode.values) {
      expect(ThemeProvider.paletteFor(mode, customPalette: MonoPalette.plum), MonoPalette.kinora, reason: '$mode');
    }
  });

  testWidgets('TV hides the theme and the options no Kinora TV page reads; no group is left empty', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 4000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: monoTheme(MonoPalette.kinora), home: const AppearanceSettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text(t.settings.theme), findsNothing);
    expect(find.text(t.settings.tvCornerSpotlightBackdrop), findsNothing);
    expect(find.text(t.settings.showServerNameOnHubs), findsNothing);
    expect(find.text(t.settings.alwaysKeepSidebarOpen), findsNothing);
    // Still read by pages that stay on TV (music pages, catalogue title page).
    expect(find.text(t.settings.tvFullCardLayout), findsOneWidget);
    expect(find.text(t.settings.focusGlow), findsOneWidget);
    // Every group that is drawn has rows.
    expect(find.byType(SettingsGroup), findsWidgets);
    for (final group in tester.widgetList<SettingsGroup>(find.byType(SettingsGroup))) {
      expect(group.children, isNotEmpty);
    }
  });

  testWidgets('a group with no rows draws no header', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.kinora),
        home: const Scaffold(
          body: SettingsGroup(title: 'Vacía', children: []),
        ),
      ),
    );
    expect(find.text('Vacía'), findsNothing);
    expect(find.text('VACÍA'), findsNothing);
  });
}
