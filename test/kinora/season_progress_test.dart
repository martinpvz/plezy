import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/detail/detail_season_menu.dart';
import 'package:plezy/kinora/detail/season_progress.dart';
import 'package:plezy/media/media_kind.dart';

import '../test_helpers/media_items.dart';

/// The mark beside a season's name: a check when all of it is watched, a
/// ring filled to the share while some is, nothing otherwise.
void main() {
  group('KSeasonProgress', () {
    test('needs a total and something watched', () {
      expect(KSeasonProgress.from(total: null, viewed: 3), isNull);
      expect(KSeasonProgress.from(total: 8, viewed: null), isNull);
      expect(KSeasonProgress.from(total: 0, viewed: 0), isNull);
      expect(KSeasonProgress.from(total: 8, viewed: 0), isNull);
    });

    test('partial, done and over-counted', () {
      final partial = KSeasonProgress.from(total: 8, viewed: 3)!;
      expect(partial.isPartial, isTrue);
      expect(partial.fraction, 3 / 8);
      expect(KSeasonProgress.from(total: 8, viewed: 8)!.isDone, isTrue);
      final over = KSeasonProgress.from(total: 8, viewed: 11)!;
      expect(over.isDone, isTrue);
      expect(over.viewed, 8);
    });

    test('reads a season row (leafCount, or childCount while the leaf total is missing)', () {
      season(int? leaf, int? viewed, {int? child}) =>
          testMediaItem(id: 's', kind: MediaKind.season, leafCount: leaf, viewedLeafCount: viewed, childCount: child);
      expect(KSeasonProgress.of(season(8, 3))!.isPartial, isTrue);
      expect(KSeasonProgress.of(season(8, 8))!.isDone, isTrue);
      expect(KSeasonProgress.of(season(8, 0)), isNull);
      expect(KSeasonProgress.of(season(8, null)), isNull, reason: 'the server sent no watched count');
      expect(KSeasonProgress.of(season(null, 3)), isNull, reason: 'no total');
      expect(KSeasonProgress.of(season(null, 2, child: 4))!.fraction, 0.5);
    });
  });

  group('KSeasonProgressMark', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );

    testWidgets('done is the white check circle, partial a ring, both with a screen-reader label', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        Column(
          children: [
            KSeasonProgressMark(progress: KSeasonProgress.from(total: 8, viewed: 8)!),
            KSeasonProgressMark(progress: KSeasonProgress.from(total: 8, viewed: 3)!),
          ],
        ),
      );
      expect(find.byIcon(Icons.check), findsNothing, reason: 'the symbol font draws the check, not Material icons');
      expect(find.bySemanticsLabel(t.kinoraDetail.seasonWatched), findsOneWidget);
      expect(find.bySemanticsLabel(t.kinoraDetail.seasonProgress(viewed: '3', total: '8')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the ring repaints only when its progress changes', (tester) async {
      Widget ring(int viewed) =>
          KSeasonProgressMark(progress: KSeasonProgress.from(total: 8, viewed: viewed)!, size: 28);
      await pump(tester, ring(3));
      final first = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(KSeasonProgressMark), matching: find.byType(CustomPaint)),
      );
      await pump(tester, ring(3));
      final same = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(KSeasonProgressMark), matching: find.byType(CustomPaint)),
      );
      expect(same.painter!.shouldRepaint(first.painter!), isFalse);
      await pump(tester, ring(4));
      final next = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(KSeasonProgressMark), matching: find.byType(CustomPaint)),
      );
      expect(next.painter!.shouldRepaint(first.painter!), isTrue);
    });
  });

  group('phone season selector', () {
    testWidgets('the header carries the mark, none when there is no progress', (tester) async {
      Widget header(KSeasonProgress? progress) => TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: KSeasonHeader(label: 'Temporada 2', count: '8 episodios', progress: progress, onTap: () {}),
          ),
        ),
      );
      await tester.pumpWidget(header(null));
      expect(find.byType(KSeasonProgressMark), findsNothing);
      await tester.pumpWidget(header(KSeasonProgress.from(total: 8, viewed: 3)));
      expect(find.byType(KSeasonProgressMark), findsOneWidget);
    });

    testWidgets('the header still fits at text scale 1.3 with a long name', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), textScaler: TextScaler.linear(1.3)),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(20),
                  child: KSeasonHeader(
                    label: 'Temporada especial de invierno',
                    count: '12 episodios',
                    progress: KSeasonProgress.from(total: 12, viewed: 5),
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byType(KSeasonHeader));
      expect(box.right, lessThanOrEqualTo(390 - 20 + 0.5));
    });

    testWidgets('the menu marks each season by its own progress', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                ctx = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      unawaited(
        showKSeasonMenu(
          ctx,
          anchor: const Rect.fromLTWH(20, 200, 200, 40),
          labels: const ['Temporada 1', 'Temporada 2', 'Temporada 3'],
          selected: 1,
          progress: [KSeasonProgress.from(total: 6, viewed: 6), KSeasonProgress.from(total: 8, viewed: 3), null],
        ),
      );
      await tester.pumpAndSettle();
      final marks = tester.widgetList<KSeasonProgressMark>(find.byType(KSeasonProgressMark)).toList();
      expect(marks, hasLength(2));
      expect(marks[0].progress.isDone, isTrue);
      expect(marks[1].progress.isPartial, isTrue);
    });
  });
}
