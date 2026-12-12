import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/screens/settings/settings_utils.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/widgets/app_icon.dart';

Future<BuildContext> _pumpHost(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext context;
  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, platform: TargetPlatform.android),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    ),
  );
  return context;
}

Finder get _check => find.byWidgetPredicate((w) => w is AppIcon && w.icon == Symbols.check_rounded);

const _options = [
  DialogOption(value: 'a', title: 'Auto', subtitle: 'Let the app decide'),
  DialogOption(value: 'b', title: 'Full'),
  DialogOption(value: 'c', title: 'Reduced'),
];

void main() {
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('on a tablet the selection sheet keeps the 700 px cap, on a phone it spans the width', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final context = await _pumpHost(tester);
    unawaited(showSelectionDialog<String>(context: context, title: 'Effects', options: _options, currentValue: 'b'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('kchoice-1'))).width, closeTo(390, 40));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1180, 820);
    await tester.pump();
    unawaited(showSelectionDialog<String>(context: context, title: 'Effects', options: _options, currentValue: 'b'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('kchoice-1'))).width, lessThanOrEqualTo(KTablet.sheetMaxWidth));
  });

  testWidgets('selection sheet marks the current option with a check, no radios', (tester) async {
    final context = await _pumpHost(tester);
    unawaited(
      showSelectionDialog<String>(context: context, title: 'Visual Effects', options: _options, currentValue: 'b'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Visual Effects'), findsOneWidget);
    expect(find.text('Let the app decide'), findsOneWidget);
    expect(_check, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('kchoice-1')), matching: _check), findsOneWidget);
    expect(find.byIcon(Symbols.radio_button_checked_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping an option returns it and closes the sheet', (tester) async {
    final context = await _pumpHost(tester);
    final result = showSelectionDialog<String>(
      context: context,
      title: 'Visual Effects',
      options: _options,
      currentValue: 'a',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reduced'));
    await tester.pumpAndSettle();

    final option = await result;
    expect(option?.value, 'c');
    expect(find.text('Visual Effects'), findsNothing);
  });

  testWidgets('dismissing the selection sheet returns null', (tester) async {
    final context = await _pumpHost(tester);
    final result = showSelectionDialog<String>(
      context: context,
      title: 'Visual Effects',
      options: _options,
      currentValue: 'a',
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();

    expect(await result, isNull);
    expect(find.text('Visual Effects'), findsNothing);
  });

  testWidgets('a long list is lazy and opens with the selected row in view', (tester) async {
    final context = await _pumpHost(tester);
    final many = [for (var i = 0; i < 60; i++) DialogOption(value: i, title: 'Item $i')];
    final result = showSelectionDialog<int>(context: context, title: 'Language', options: many, currentValue: 45);
    await tester.pumpAndSettle();

    expect(find.text('Item 45'), findsOneWidget);
    expect(find.text('Item 0'), findsNothing);
    expect(find.text('Item 5'), findsNothing);
    await tester.tap(find.text('Item 45'));
    await tester.pumpAndSettle();
    expect((await result)?.value, 45);
  });

  testWidgets('checklist toggles, dims locked rows and saves in option order', (tester) async {
    final context = await _pumpHost(tester);
    List<String>? saved;
    showChecklistDialog<String>(
      context: context,
      title: 'Codecs',
      options: const [
        DialogOption(value: 'av1', title: 'AV1'),
        DialogOption(value: 'hevc', title: 'HEVC'),
        DialogOption(value: 'h264', title: 'H.264'),
      ],
      checked: {'av1'},
      locked: {'h264'},
      onSave: (v) async => saved = v,
    );
    await tester.pumpAndSettle();
    expect(_check, findsNWidgets(2)); // av1 + locked h264

    await tester.tap(find.text('HEVC'));
    await tester.tap(find.text('H.264')); // locked: ignored
    await tester.pump();
    expect(_check, findsNWidgets(3));

    await tester.tap(find.byKey(const ValueKey('kchoice-save')));
    await tester.pumpAndSettle();
    expect(saved, ['av1', 'hevc', 'h264']);
    expect(find.text('Codecs'), findsNothing);
  });

  testWidgets('confirm sheet returns true on confirm and false on cancel', (tester) async {
    final context = await _pumpHost(tester);
    var result = showConfirmDialog(context, title: 'Clear?', message: 'Gone for good', confirmText: 'Clear');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Gone for good'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);

    result = showDeleteConfirmation(context, title: 'Delete?', message: 'Sure?');
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    expect(await result, isFalse);

    result = showConfirmDialog(context, title: 'Clear?', message: 'Gone', confirmText: 'Clear');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  testWidgets('confirm-with-switch returns the switch value, null on cancel', (tester) async {
    final context = await _pumpHost(tester);
    var result = showConfirmWithSwitchDialog(
      context,
      title: 'Remove',
      message: 'Remove it?',
      confirmText: 'Remove',
      switchTitle: 'Also delete files',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Also delete files'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kconfirm-confirm')));
    await tester.pumpAndSettle();
    expect(await result, isTrue);

    result = showConfirmWithSwitchDialog(
      context,
      title: 'Remove',
      message: 'Remove it?',
      confirmText: 'Remove',
      switchTitle: 'Also delete files',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });

  testWidgets('text input sheet autofocuses, validates and returns the text', (tester) async {
    final context = await _pumpHost(tester);
    final result = showTextInputDialog(
      context,
      title: 'Name',
      labelText: 'Name',
      validator: (v) => v.length < 3 ? 'Too short' : null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).autofocus, isTrue);

    await tester.enterText(field, 'ab');
    await tester.tap(find.byKey(const ValueKey('kform-save')));
    await tester.pump();
    expect(find.text('Too short'), findsOneWidget);

    await tester.enterText(field, 'New name');
    await tester.tap(find.byKey(const ValueKey('kform-save')));
    await tester.pumpAndSettle();
    expect(await result, 'New name');
  });

  testWidgets('text input sheet rises above the keyboard', (tester) async {
    final context = await _pumpHost(tester);
    unawaited(showTextInputDialog(context, title: 'Name', labelText: 'Name'));
    await tester.pumpAndSettle();
    final before = tester.getBottomLeft(find.byKey(const ValueKey('kform-save'))).dy;

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(const ValueKey('kform-save'))).dy, lessThan(before));
  });

  testWidgets('settings save failure keeps the regex sheet open', (tester) async {
    final context = await _pumpHost(tester);
    showRegexInputDialog(
      context: context,
      title: 'Regex',
      currentValue: 'abc',
      defaultValue: '.*',
      onSave: (_) async => throw PlatformException(code: 'write_failed'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kform-save')));
    await tester.pump();
    expect(find.text('Regex'), findsOneWidget);
    expect(find.text(t.settings.saveFailed), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('option picker sheet returns the picked value', (tester) async {
    final context = await _pumpHost(tester);
    final result = showOptionPickerDialog<String>(
      context,
      title: 'Download',
      options: [
        (icon: Symbols.download_rounded, label: 'All Episodes', value: 'all'),
        (icon: null, label: 'Unwatched Only', value: 'unwatched'),
      ],
    );
    await tester.pumpAndSettle();
    expect(_check, findsNothing);
    await tester.tap(find.text('Unwatched Only'));
    await tester.pumpAndSettle();
    expect(await result, 'unwatched');
  });

  testWidgets('desktop keeps the dialog presentation', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    unawaited(showConfirmDialog(context, title: 'T', message: 'M', confirmText: 'Go'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
