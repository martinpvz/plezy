import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/services/sleep_timer_service.dart';
import 'package:plezy/widgets/video_controls/widgets/sleep_timer_active_status.dart';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    SleepTimerService().cancelTimer();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SleepTimerActiveStatus(sleepTimer: SleepTimerService(), remainingTime: const Duration(minutes: 5)),
      ),
    ),
  );

  testWidgets('Kinora layout: grey box, white title, destructive cancel, no amber or red block', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    await pump(tester);

    final title = tester.widget<Text>(find.text(t.videoControls.timerActive));
    expect(title.style!.color, const Color(0xFFFFFFFF));
    expect(find.byType(FilledButton), findsNothing);
    final cancel = tester.widget<TextButton>(find.byType(TextButton));
    expect(cancel.style!.foregroundColor!.resolve({}), KSettings.destructive);
    final box = tester.widget<Container>(find.byType(Container).first);
    expect((box.decoration! as BoxDecoration).color ?? KSettings.sheetGroupFill, KSettings.sheetGroupFill);
  });

  testWidgets('Plezy layout keeps the amber banner and red button', (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    await pump(tester);

    expect(tester.widget<Text>(find.text(t.videoControls.timerActive)).style!.color, Colors.amber);
    expect(find.byType(FilledButton), findsOneWidget);
  });
}
