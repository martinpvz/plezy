import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/profile_menu_sheet.dart';
import 'package:plezy/kinora/sheet_menu.dart';
import 'package:plezy/widgets/app_menu.dart';
import 'package:plezy/widgets/media_action_sheet.dart';

MediaSheetAction _a(String v, {bool destructive = false}) =>
    MediaSheetAction(value: v, icon: Symbols.info_rounded, label: 'L-$v', destructive: destructive);

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF1C1C1F),
        body: Align(alignment: Alignment.bottomCenter, child: child),
      ),
    ),
  );
}

Widget _sheet(List<MediaSheetAction> actions, {ValueChanged<String>? onSelected}) => MediaActionSheet(
  title: 'Fjord',
  subtitle: 'Movie · 2025 · 1h 52m',
  actions: actions,
  versionValue: '4K',
  onSelected: onSelected ?? (_) {},
  onClose: () {},
);

void main() {
  group('MediaActionSheet', () {
    testWidgets('partly watched item shows ONE watched toggle; the other stays reachable', (tester) async {
      await _pump(
        tester,
        _sheet([_a('play_from_beginning'), _a('watch'), _a('unwatch'), _a('play_version'), _a('rate')]),
      );
      expect(find.byKey(const ValueKey('kmenu-tile-watch')), findsOneWidget);
      expect(find.byKey(const ValueKey('kmenu-tile-unwatch')), findsNothing);
      // Nothing disappears: unwatch is a row of the main group.
      expect(find.byKey(const ValueKey('kmenu-row-unwatch')), findsOneWidget);
    });

    testWidgets('watched item offers only "mark unwatched" as a tile', (tester) async {
      await _pump(tester, _sheet([_a('unwatch'), _a('rate')]));
      expect(find.byKey(const ValueKey('kmenu-tile-unwatch')), findsOneWidget);
      expect(find.byKey(const ValueKey('kmenu-tile-watch')), findsNothing);
      expect(find.byKey(const ValueKey('kmenu-row-unwatch')), findsNothing);
    });

    testWidgets('quick row shows fewer tiles when actions are missing; version row shows its value', (tester) async {
      await _pump(tester, _sheet([_a('watch'), _a('play_version'), _a('fileinfo')]));
      expect(find.byType(KQuickActionTile), findsOneWidget);
      expect(find.text('4K'), findsOneWidget);
      expect(find.byKey(const ValueKey('kmenu-tile-download')), findsNothing);
      expect(find.byKey(const ValueKey('kmenu-tile-play_trailer')), findsNothing);
    });

    testWidgets('admin group is hidden for a non-admin menu', (tester) async {
      await _pump(tester, _sheet([_a('watch'), _a('fileinfo'), _a('rate'), _a('show_link')]));
      expect(find.byKey(const ValueKey('kmenu-admin-group')), findsNothing);
    });

    testWidgets('admin group lists the admin actions with unmatch (destructive) last', (tester) async {
      await _pump(tester, _sheet([_a('watch'), _a('unmatch'), _a('match'), _a('quick_tag'), _a('edit_metadata')]));
      final group = find.byKey(const ValueKey('kmenu-admin-group'));
      expect(group, findsOneWidget);
      final rows = tester.widgetList<KSheetRow>(find.descendant(of: group, matching: find.byType(KSheetRow))).toList();
      expect(rows.map((r) => r.label), ['L-edit_metadata', 'L-quick_tag', 'L-match', 'L-unmatch']);
      expect(rows.last.destructive, isTrue);
      expect(rows.take(3).any((r) => r.destructive), isFalse);
    });

    testWidgets('server deletion is its own trailing group, below everything', (tester) async {
      await _pump(tester, _sheet([_a('rate'), _a('delete_media', destructive: true), _a('edit_metadata')]));
      final admin = tester.getTopLeft(find.byKey(const ValueKey('kmenu-admin-group'))).dy;
      final del = tester.getTopLeft(find.byKey(const ValueKey('kmenu-destructive-group'))).dy;
      expect(del, greaterThan(admin));
    });

    testWidgets('tapping a tile and a row reports the entry value', (tester) async {
      final picked = <String>[];
      await _pump(tester, _sheet([_a('watch'), _a('fileinfo')], onSelected: picked.add));
      await tester.tap(find.byKey(const ValueKey('kmenu-tile-watch')));
      await tester.tap(find.byKey(const ValueKey('kmenu-row-fileinfo')));
      expect(picked, ['watch', 'fileinfo']);
    });

    testWidgets('scrolls instead of overflowing when taller than its constraints', (tester) async {
      await _pump(
        tester,
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: _sheet([_a('watch'), for (var i = 0; i < 14; i++) _a('x$i')]),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      final last = find.byKey(const ValueKey('kmenu-row-x13'));
      await tester.ensureVisible(last);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the sheet close button is a labelled button', (tester) async {
    await _pump(tester, KSheetCloseButton(onTap: () {}));
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
  });

  group('KProfileMenuSheet', () {
    Widget avatar() => const SizedBox(width: 64, height: 64);

    testWidgets('lists every profile and marks only the active one', (tester) async {
      final picked = <String>[];
      await _pump(
        tester,
        KProfileMenuSheet(
          profiles: [
            KProfileChoice(id: 'a', name: 'Ana', avatar: avatar(), active: true),
            KProfileChoice(id: 'b', name: 'Beto', avatar: avatar()),
            KProfileChoice(id: 'c', name: 'Cleo', avatar: avatar()),
          ],
          shellEntries: const [
            AppMenuItem<String>(
              value: 'kinora_shell:libraries',
              icon: Symbols.video_library_rounded,
              label: 'Libraries',
            ),
          ],
          onSelected: picked.add,
        ),
      );
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('Beto'), findsOneWidget);
      expect(find.text('Cleo'), findsOneWidget);
      expect(find.byKey(const ValueKey('kprofile-active-ring')), findsOneWidget);
      expect(find.byKey(const ValueKey('kprofile-ring-a')), findsNothing);
      expect(find.byKey(const ValueKey('kprofile-ring-b')), findsOneWidget);

      await tester.tap(find.text('Beto'));
      await tester.tap(find.text('Ana'));
      await tester.tap(find.byKey(const ValueKey('kprofile-manage')));
      await tester.tap(find.byKey(const ValueKey('kprofile-row-kinora_shell:libraries')));
      await tester.ensureVisible(find.byKey(const ValueKey('kprofile-row-logout')));
      await tester.tap(find.byKey(const ValueKey('kprofile-row-logout')));
      expect(picked, ['profile:b', 'profile:a', 'manage_profiles', 'kinora_shell:libraries', 'logout']);
    });

    testWidgets('a 1.5x system font does not overflow the profile strip', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844), textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: KProfileMenuSheet(
                  profiles: [KProfileChoice(id: 'a', name: 'Ana Maria', avatar: avatar(), active: true)],
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Ana Maria'), findsOneWidget);
    });

    testWidgets('sign out is a separate centred destructive row', (tester) async {
      await _pump(
        tester,
        KProfileMenuSheet(
          profiles: [KProfileChoice(id: 'a', name: 'Ana', avatar: avatar(), active: true)],
          onSelected: (_) {},
        ),
      );
      final row = tester.widget<KSheetRow>(find.byKey(const ValueKey('kprofile-row-logout')));
      expect(row.destructive, isTrue);
      expect(row.centered, isTrue);
      expect(find.byKey(const ValueKey('kprofile-logout-group')), findsOneWidget);
    });
  });
}
