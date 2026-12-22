import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/focusable_button.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tokens.dart';
import 'package:plezy/screens/libraries/state_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // These pin Plezy's layout (TV); the Kinora group below opts in.
    debugKinoraPhoneLayoutOverride = false;
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('StateMessageWidget forwards action focus behavior to FocusableButton', (tester) async {
    await _pump(
      tester,
      StateMessageWidget(
        message: 'Nothing here',
        actionLabel: 'Reload',
        onAction: () {},
        actionAutofocus: true,
        actionUseBackgroundFocus: true,
      ),
    );

    final button = tester.widget<FocusableButton>(find.byType(FocusableButton));
    expect(button.autofocus, isTrue);
    expect(button.useBackgroundFocus, isTrue);

    final focusedNode = FocusManager.instance.primaryFocus;
    expect(focusedNode, isNotNull);
    final focusedWidget = find.byWidgetPredicate((widget) => widget is Focus && widget.focusNode == focusedNode);
    expect(focusedWidget, findsOneWidget);
    expect(find.ancestor(of: focusedWidget, matching: find.byType(FocusableButton)), findsOneWidget);
  });

  testWidgets('ErrorStateWidget retry supports D-pad and pointer activation', (tester) async {
    var retries = 0;
    await _pump(
      tester,
      ErrorStateWidget(
        message: 'Could not load',
        retryLabel: 'Try again',
        onRetry: () => retries++,
        actionAutofocus: true,
        actionUseBackgroundFocus: true,
      ),
    );

    final button = tester.widget<FocusableButton>(find.byType(FocusableButton));
    expect(button.autofocus, isTrue);
    expect(button.useBackgroundFocus, isTrue);

    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    await tester.pump();
    expect(retries, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(retries, 2);
  });

  group('Kinora phone layout', () {
    setUp(() => debugKinoraPhoneLayoutOverride = true);

    testWidgets('error state is white and quiet, with a 44 px capsule that keeps focus and taps', (tester) async {
      var retries = 0;
      await _pump(
        tester,
        ErrorStateWidget(
          message: 'Could not load',
          retryLabel: 'Try again',
          onRetry: () => retries++,
          actionAutofocus: true,
          actionUseBackgroundFocus: true,
        ),
      );

      final title = tester.widget<Text>(find.text('Could not load'));
      expect(title.style!.color, KColors.text);
      expect(title.style!.fontSize, 20);
      final button = tester.widget<FocusableButton>(find.byType(FocusableButton));
      expect(button.autofocus, isTrue);
      expect(button.useBackgroundFocus, isTrue);
      expect(tester.getSize(find.byKey(const ValueKey('state-message-action'))).height, greaterThanOrEqualTo(44));
      expect(find.byType(FilledButton), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(retries, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(retries, 2);
    });

    testWidgets('empty state shows icon, title and subtitle without an action', (tester) async {
      await _pump(
        tester,
        const EmptyStateWidget(message: 'Nothing here', subtitle: 'Add something', icon: Icons.search),
      );
      expect(find.text('Nothing here'), findsOneWidget);
      expect(find.text('Add something'), findsOneWidget);
      expect(find.byType(FocusableButton), findsNothing);
    });
  });

  group('ErrorStateWidget localized defaults', () {
    setUp(() async {
      await LocaleSettings.setLocale(AppLocale.es);
    });

    testWidgets('uses the localized default retry label', (tester) async {
      await _pump(tester, ErrorStateWidget(message: 'No se pudo cargar', onRetry: () {}));

      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MaterialApp(home: Scaffold(body: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
