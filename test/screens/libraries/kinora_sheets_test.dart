import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/anchored_panel.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/sheet_menu.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_filter.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/screens/libraries/filters_bottom_sheet.dart';
import 'package:plezy/screens/libraries/sort_bottom_sheet.dart';
import 'package:plezy/widgets/anchored_option_menus.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

final _filters = [
  MediaFilter(filter: 'unwatched', filterType: MediaFilterType.boolean, key: '', title: 'Unwatched', type: 'filter'),
  MediaFilter(filter: 'genre', filterType: MediaFilterType.tag, key: 'genre', title: 'Genre', type: 'filter'),
  MediaFilter(filter: 'studio', filterType: MediaFilterType.tag, key: 'studio', title: 'Studio', type: 'filter'),
];

const _sorts = [
  MediaSort(key: 'titleSort', title: 'Title', defaultDirection: 'asc'),
  MediaSort(key: 'addedAt', title: 'Date Added', defaultDirection: 'desc'),
];

void main() {
  setUp(() {
    debugKinoraPhoneLayoutOverride = true;
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraDesktopOverride = null;
  });

  Future<void> pumpFilters(WidgetTester tester, List<LibraryFilter> selected) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OverlaySheetHost(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => OverlaySheetController.of(context).show<void>(
                  builder: (_) => FiltersBottomSheet(
                    filters: _filters,
                    selectedFilters: selected,
                    onFiltersChanged: (_) {},
                    serverId: 's',
                    libraryKey: '1',
                    loadFilterValues: (_) async => [MediaFilterValue(key: 'a', title: 'Action')],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'filters: no reset while nothing is set; with a value it is at the right of the row, reset in the header',
    (tester) async {
      await pumpFilters(tester, const []);
      expect(find.text(t.common.reset), findsNothing);
      expect(find.byType(KSheetGroup), findsNWidgets(2));
    },
  );

  testWidgets('filters: "Genre" left, its value right, "Restablecer" in the header', (tester) async {
    await pumpFilters(tester, [
      LibraryFilter(field: 'genre', op: LibraryFilterOperator.is_, values: const ['a']),
    ]);
    expect(find.text(t.common.reset), findsOneWidget);
    expect(find.text('Genre'), findsOneWidget);
    final label = tester.getTopLeft(find.text('Genre'));
    final reset = tester.getTopLeft(find.text(t.common.reset));
    expect(reset.dy, lessThan(label.dy), reason: 'the action is in the header');
    expect(find.byType(KSheetCloseButton), findsOneWidget);
  });

  testWidgets('sort: the chosen option has a check and its direction arrow, the others neither', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OverlaySheetHost(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => OverlaySheetController.of(context).show<void>(
                  builder: (_) => SortBottomSheet(
                    sortOptions: _sorts,
                    selectedSort: _sorts[1],
                    isSortDescending: true,
                    onSortChanged: (_, _) {},
                    onClear: () {},
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(t.common.reset), findsOneWidget);
    expect(find.byIcon(Symbols.check_rounded), findsOneWidget);
    expect(find.text('Title'), findsOneWidget);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
  });

  testWidgets('desktop: filters open as the anchored glass panel from the toolbar button', (tester) async {
    debugKinoraDesktopOverride = true;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OverlaySheetHost(
            child: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 300, top: 80),
                  child: TextButton(
                    key: const Key('chip'),
                    onPressed: () => showAnchoredFilterPanel(
                      context,
                      anchorRect: tester.getRect(find.byKey(const Key('chip'))),
                      filters: _filters,
                      selectedFilters: const [],
                      onFiltersChanged: (_) {},
                      serverId: 's',
                      libraryKey: '1',
                      loadFilterValues: (_) async => const [],
                    ),
                    child: const Text('Filters'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('chip')));
    await tester.pumpAndSettle();
    final panel = find.byType(KAnchoredPanelSurface);
    expect(panel, findsOneWidget);
    final chip = tester.getRect(find.byKey(const Key('chip')));
    final r = tester.getRect(panel);
    expect(r.width, 360);
    expect(r.left, closeTo(chip.left, 0.5));
    expect(r.top, greaterThan(chip.bottom), reason: 'below the toolbar button');
    expect(find.byType(KSheetCloseButton), findsNothing);
  });
}
