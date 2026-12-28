import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/focus/focusable_slider.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/screens/settings/appearance_settings_screen.dart';
import 'package:plezy/services/settings_service.dart' hide ThemeMode;
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    await LocaleSettings.setLocale(AppLocale.es);
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  Future<void> pump(WidgetTester tester, Size size, MonoPalette palette) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: monoTheme(palette), home: const AppearanceSettingsScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('phone: density uses the pill slider, the poster style has short labels', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    await pump(tester, const Size(390, 3000), MonoPalette.kinora);
    expect(find.byType(FocusableSlider), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
    for (final label in ['Serie', 'Temporada', 'Miniatura']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Póster de la temporada'), findsNothing);
  });

  testWidgets(
    'TV: labels over the choices are as large as the row titles, the density row is the TV slider row with 23 px ends',
    (tester) async {
      debugKinoraPhoneLayoutOverride = false;
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
      await pump(tester, const Size(1920, 4000), MonoPalette.kinora);
      double size(String text) => tester.widget<Text>(find.text(text)).style!.fontSize!;
      expect(size(t.settings.libraryDensity), 26);
      expect(size(t.settings.viewMode), 26);
      expect(size(t.settings.compact), 23);
      expect(size(t.settings.comfortable), 23);
      expect(find.byType(KTvSettingsSliderRow), findsOneWidget);
      expect(find.byType(FocusableSlider), findsNothing);
    },
  );
}
