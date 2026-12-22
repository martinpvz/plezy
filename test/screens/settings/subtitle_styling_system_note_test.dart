import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/settings/subtitle_styling_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/system_caption_style.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    await LocaleSettings.setLocale(AppLocale.es);
    addTearDown(() {
      LocaleSettings.setLocaleSync(AppLocale.en);
      SystemCaptionStyleService.debugSetInstance(SystemCaptionStyleService());
    });
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SubtitleStylingScreen()));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('says so while following the system and stops once a look setting changes', (tester) async {
    SystemCaptionStyleService.debugSetInstance(
      SystemCaptionStyleService(supported: true, fetch: () async => {'textScale': 1.5}),
    );
    await pumpPage(tester);
    expect(find.text('Siguiendo el estilo de subtítulos del sistema'), findsOneWidget);

    await SettingsService.instance.write(SettingsService.subtitleFontSize, 44);
    await tester.pump();
    expect(find.text('Siguiendo el estilo de subtítulos del sistema'), findsNothing);

    await SettingsService.instance.reset(SettingsService.subtitleFontSize);
    await tester.pump();
    expect(find.text('Siguiendo el estilo de subtítulos del sistema'), findsOneWidget);
  });

  testWidgets('shows nothing where the system has no style', (tester) async {
    SystemCaptionStyleService.debugSetInstance(SystemCaptionStyleService(supported: true, fetch: () async => null));
    await pumpPage(tester);
    expect(find.text('Siguiendo el estilo de subtítulos del sistema'), findsNothing);
  });
}
