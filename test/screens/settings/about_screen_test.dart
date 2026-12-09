import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/splash/kinora_logo.dart';
import 'package:plezy/screens/settings/about_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    PlatformDetector.debugSetIsDesktopOSOverride(true);
  });
  tearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: monoTheme(MonoPalette.dark), home: const AboutScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final size in [const Size(390, 1600), const Size(1000, 1600)]) {
    testWidgets('shows the Kinora logo, name and description at ${size.width.toInt()} dp', (tester) async {
      await pump(tester, size);
      expect(find.byType(KinoraLogo), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Image && w.image is AssetImage), findsNothing);
      expect(find.text('Kinora'), findsWidgets);
      expect(find.text(t.about.appDescription), findsOneWidget);
      expect(find.text(t.about.openSourceLicenses), findsOneWidget);
      expect(find.text(t.about.basedOn), findsOneWidget);
      expect(find.textContaining('Flutter'), findsNothing);
    });
  }
}
