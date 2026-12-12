import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/search_dock_field.dart';
import 'package:plezy/kinora/settings/settings_style.dart';
import 'package:plezy/kinora/shell/geometry.dart';

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

Widget _settings() => MaterialApp(
  theme: ThemeData(platform: TargetPlatform.android, brightness: Brightness.dark),
  home: KinoraSettingsScaffold(
    title: const Text('Settings'),
    slivers: [
      SliverToBoxAdapter(
        child: KSettingsGroupBox(
          children: [
            for (var i = 0; i < 3; i++)
              KSettingsRow(key: ValueKey('row$i'), title: Text('Row $i'), value: const Text('Value'), onTap: () {}),
          ],
        ),
      ),
    ],
  ),
);

Widget _search(TextEditingController c, FocusNode f) => MaterialApp(
  theme: ThemeData(platform: TargetPlatform.android, brightness: Brightness.dark),
  home: Scaffold(
    body: Stack(
      children: [KSearchDockField(controller: c, focusNode: f, hintText: 'Search')],
    ),
  ),
);

void main() {
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  group('settings column', () {
    testWidgets('phone 412x915: rows keep the full width minus the 16 px margins', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      _size(tester, const Size(412, 915));
      await tester.pumpWidget(_settings());
      final row = tester.getRect(find.byKey(const ValueKey('row0')));
      expect(row.left, 16);
      expect(row.right, 412 - 16);
    });

    for (final size in const [Size(820, 1180), Size(1180, 820), Size(1280, 800)]) {
      testWidgets('tablet $size: rows in a centred 680 px column', (tester) async {
        debugKinoraPhoneLayoutOverride = true;
        _size(tester, size);
        await tester.pumpWidget(_settings());
        final row = tester.getRect(find.byKey(const ValueKey('row0')));
        // The column is 680 wide; the group keeps its 16 px margins inside it.
        expect(row.width, KTablet.contentMaxWidth - 32);
        expect(row.center.dx, closeTo(size.width / 2, 0.01));
        // The large title aligns with the group text, like on the phone.
        final title = tester.getRect(find.text('Settings').first);
        expect(title.left, closeTo((size.width - KTablet.contentMaxWidth) / 2 + 20, 0.01));
      });
    }
  });

  group('search dock', () {
    late TextEditingController controller;
    late FocusNode focus;
    setUp(() {
      controller = TextEditingController();
      focus = FocusNode();
    });
    tearDown(() {
      controller.dispose();
      focus.dispose();
    });

    testWidgets('phone 412x915: left-anchored at 82, 16 from the end (unchanged)', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      _size(tester, const Size(412, 915));
      await tester.pumpWidget(_search(controller, focus));
      await tester.pump(const Duration(seconds: 2));
      final rect = tester.getRect(find.byType(KSearchDockField));
      expect(rect.left, 82);
      expect(rect.right, 412 - 16);
      expect(KShellGeometry.searchDockInset(tester.element(find.byType(KSearchDockField)), 412), 16);
    });

    for (final size in const [Size(820, 1180), Size(1180, 820), Size(800, 1280), Size(1280, 800)]) {
      testWidgets('tablet $size: capped, Home circle + field pair centred like the tab bar', (tester) async {
        debugKinoraPhoneLayoutOverride = true;
        _size(tester, size);
        await tester.pumpWidget(_search(controller, focus));
        await tester.pump(const Duration(seconds: 2));
        final rect = tester.getRect(find.byType(KSearchDockField));
        expect(rect.width, lessThanOrEqualTo(KTablet.searchFieldMaxWidth));
        final pair = Rect.fromLTRB(rect.left - 66, rect.top, rect.right, rect.bottom);
        expect(pair.center.dx, closeTo(size.width / 2, 0.01));
        // Same pair as the tab capsule + Search circle: the morph lines up.
        final ctx = tester.element(find.byType(KSearchDockField));
        expect(
          KShellGeometry.searchDockInset(ctx, size.width),
          closeTo(KShellGeometry.barInset(ctx, size.width, showSearch: true), 0.01),
        );
      });
    }
  });
}
