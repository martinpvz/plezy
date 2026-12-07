import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/onboarding/poster_wall.dart';
import 'package:plezy/kinora/onboarding/tmdb_posters.dart';

// 1×1 transparent PNG: no network in tests.
final _pixel = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

List<TmdbPoster> _bundled() => TmdbPosters.parse(File(TmdbPosters.asset).readAsStringSync());

void main() {
  group('TmdbPosters', () {
    test('the bundled list parses into mixed, unique movie and series posters', () {
      final posters = _bundled();
      expect(posters.length, greaterThanOrEqualTo(30));
      expect(posters.where((p) => p.isSeries), isNotEmpty);
      expect(posters.where((p) => !p.isSeries), isNotEmpty);
      expect(posters.map((p) => p.posterPath).toSet().length, posters.length);
      expect(posters.every((p) => p.posterPath.startsWith('/') && p.title.isNotEmpty), isTrue);
    });

    test('parse skips malformed entries and duplicates; bad input yields nothing', () {
      final posters = TmdbPosters.parse('''
        {"generatedAt": "2026-01-01", "items": [
          {"title": "A", "type": "movie", "poster": "/a.jpg"},
          {"title": "B", "type": "tv", "poster": "/b.jpg"},
          {"title": "A again", "type": "movie", "poster": "/a.jpg"},
          {"title": "No poster", "type": "movie"},
          {"title": "Bad type", "type": "person", "poster": "/p.jpg"},
          {"title": "Bad path", "type": "tv", "poster": "c.jpg"},
          "junk"
        ]}''');
      expect(posters, const [
        TmdbPoster(title: 'A', isSeries: false, posterPath: '/a.jpg'),
        TmdbPoster(title: 'B', isSeries: true, posterPath: '/b.jpg'),
      ]);
      expect(TmdbPosters.parse('not json'), isEmpty);
      expect(TmdbPosters.parse('[]'), isEmpty);
      expect(TmdbPosters.parse('{"items": 3}'), isEmpty);
    });

    test('image URLs use the keyless CDN with a size bucket fit for the tile', () {
      expect(
        TmdbPosters.imageUrl('/x.jpg', logicalWidth: 60, devicePixelRatio: 3),
        'https://image.tmdb.org/t/p/w185/x.jpg',
      );
      expect(
        TmdbPosters.imageUrl('/x.jpg', logicalWidth: 130, devicePixelRatio: 3),
        'https://image.tmdb.org/t/p/w342/x.jpg',
      );
      expect(TmdbPosters.sizeFor(100, 2), 'w185');
      expect(TmdbPosters.sizeFor(130, 2), 'w342');
    });

    test('dealColumns keeps every poster and mixes movies and series in each column', () {
      final posters = _bundled();
      final columns = TmdbPosters.dealColumns(posters, 4, math.Random(7));
      expect(columns, hasLength(4));
      expect(columns.expand((c) => c).toSet(), posters.toSet());
      for (final column in columns) {
        expect(column.any((p) => p.isSeries) && column.any((p) => !p.isSeries), isTrue);
      }
      // A different seed gives a different order.
      expect(TmdbPosters.dealColumns(posters, 4, math.Random(8)).first, isNot(columns.first));
      expect(TmdbPosters.dealColumns(const [], 4, math.Random(1)).every((c) => c.isEmpty), isTrue);
    });
  });

  group('KPosterWall', () {
    final requested = <String>[];
    ImageProvider fakeImage(String url, int cacheWidth) {
      requested.add(url);
      return MemoryImage(_pixel);
    }

    Widget wall(Future<List<TmdbPoster>> posters, {bool reduced = false}) => MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: KPosterWall(posters: posters, imageBuilder: fakeImage, random: math.Random(1)),
        ),
      ),
    );

    setUp(requested.clear);

    testWidgets('builds poster tiles from the bundled list and starts drifting', (tester) async {
      await tester.pumpWidget(wall(Future.value(_bundled())));
      await tester.pump();
      expect(find.byType(Image), findsWidgets);
      expect(requested, isNotEmpty);
      expect(requested.every((u) => u.startsWith('https://image.tmdb.org/t/p/w')), isTrue);
      // Primed (or timed out) → the single drift ticker runs.
      await tester.pump(const Duration(seconds: 3));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // App paused → the ticker stops; resumed → it runs again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an empty list paints gradient frames only', (tester) async {
      await tester.pumpWidget(wall(Future.value(const [])));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(Image), findsNothing);
      expect(find.descendant(of: find.byType(KPosterWall), matching: find.byType(CustomPaint)), findsWidgets);
      expect(requested, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failed list falls back to gradient frames', (tester) async {
      // Fails on a later event-loop turn, once the wall is listening.
      await tester.pumpWidget(wall(Future<List<TmdbPoster>>(() => throw StateError('offline'))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.descendant(of: find.byType(KPosterWall), matching: find.byType(CustomPaint)), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reduced motion keeps the wall static', (tester) async {
      await tester.pumpWidget(wall(Future.value(_bundled()), reduced: true));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(Image), findsWidgets);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
