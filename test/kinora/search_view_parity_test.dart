import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/genre_browse_screen.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/mixins/refreshable.dart';
import 'package:plezy/screens/search_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/search_fake_client.dart';
import '../test_helpers/search_screen_harness.dart';

/// The phone view (Kinora phone layout) and the TV view (Kinora TV layout) of
/// the same Search screen, driven against the very same fake servers.
/// Whatever one does with the servers the other must do too: same requests
/// for the same typing, same results, same hidden libraries, same genre
/// tiles, same paging.
enum _View { phone, tv }

const _phoneSize = Size(412, 915);
const _tvSize = Size(1920, 1080);

MediaLibrary _library(String id, String title, String server, {MediaKind kind = MediaKind.movie}) =>
    MediaLibrary(id: id, backend: MediaBackend.plex, title: title, kind: kind, serverId: server);

/// Two servers: `a` (movies library 1 "Cine", shows library 2 "Series") and
/// `b` (movies library 1 "Otro"). Drama is listed by all three libraries under
/// three different tag ids and two spellings.
class _World {
  _World() {
    a.genres['1'] = const [
      LibraryGenre(title: 'Drama', filterValue: 'd1'),
      LibraryGenre(title: 'Acción', filterValue: 'x1'),
    ];
    a.genres['2'] = const [
      LibraryGenre(title: 'drama', filterValue: 'd2'),
      LibraryGenre(title: 'Comedia', filterValue: 'c2'),
    ];
    b.genres['1'] = const [
      LibraryGenre(title: 'Drama ', filterValue: 'd3'),
      LibraryGenre(title: 'Ciencia ficción', filterValue: 's3'),
    ];
    a.genreTitleCount['1/d1'] = 70;
    a.genreTitleCount['2/d2'] = 5;
    b.genreTitleCount['1/d3'] = 50;
    a.searchResult = (q) => [
      a.item('m1', 'Alba $q'),
      a.item('m2', 'Alba oculta $q', libraryId: '2'),
      a.item('s1', 'Serie $q', libraryId: '2', kind: MediaKind.show),
    ];
    b.searchResult = (q) => [b.item('m9', 'Bruma $q')];
  }

  final a = FakeSearchClient(serverId: 'a', name: 'Alfa');
  final b = FakeSearchClient(serverId: 'b', name: 'Beta');

  List<MediaLibrary> get libraries => [
    _library('1', 'Cine', 'a'),
    _library('2', 'Series', 'a'),
    _library('1', 'Otro', 'b'),
  ];
}

class _Run {
  _Run(this.tester, this.view, this.world, this.harness);

  final WidgetTester tester;
  final _View view;
  final _World world;
  final SearchScreenHarness harness;

  TextEditingController get field => (tester.state(find.byType(SearchScreen)) as dynamic).searchController;

  /// Types [text] into the search field, the way the keyboard would.
  Future<void> type(String text) async {
    field.text = text;
    await tester.pump();
  }

  Future<void> debounce() async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  Future<void> scrollDown({int steps = 40}) async {
    if (view == _View.tv) {
      for (var i = 0; i < steps; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 50));
      }
    } else {
      for (var i = 0; i < steps ~/ 4; i++) {
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    await tester.pumpAndSettle();
  }

  FullRefreshable get screen => tester.state(find.byType(SearchScreen)) as FullRefreshable;
}

Future<_Run> _start(
  WidgetTester tester,
  _View view, {
  _World? world,
  List<String> hidden = const [],
  List<MediaLibrary>? libraries,
}) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  switch (view) {
    case _View.phone:
      debugKinoraPhoneLayoutOverride = true;
      debugKinoraPhoneLookOverride = true;
      debugKinoraPhoneDeviceOverride = true;
      debugKinoraTvLookOverride = false;
      TvDetectionService.debugSetAppleTVOverride(false);
    case _View.tv:
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
  }
  final w = world ?? _World();
  final harness = await SearchScreenHarness.create(clients: [w.a, w.b], libraryOrder: libraries ?? w.libraries);
  for (final key in hidden) {
    await harness.hiddenLibraries.hideLibrary(key);
  }
  await harness.pump(tester, size: view == _View.phone ? _phoneSize : _tvSize, dpr: view == _View.phone ? 2 : 1);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return _Run(tester, view, w, harness);
}

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
  });

  tearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  /// Runs [scenario] on both views and returns what each reported.
  Future<Map<_View, T>> both<T>(WidgetTester tester, Future<T> Function(_View view) scenario) async {
    final out = <_View, T>{};
    for (final view in _View.values) {
      out[view] = await scenario(view);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
    return out;
  }

  void agree<T>(Map<_View, T> seen, [Object? expected]) {
    // Compared as text: records of lists and sets have no value equality.
    expect('${seen[_View.tv]}', '${seen[_View.phone]}', reason: 'the TV must do what the phone does');
    if (expected != null) expect('${seen[_View.phone]}', '$expected');
  }

  group('query lifecycle', () {
    testWidgets('typing asks each server once, after the debounce, for the final text', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.type('a');
        await tester.pump(const Duration(milliseconds: 200));
        await run.type('al');
        await tester.pump(const Duration(milliseconds: 200));
        await run.type('alb');
        expect(run.world.a.queries, isEmpty, reason: 'still inside the debounce');
        await run.debounce();
        await run.settle();
        return (run.world.a.queries, run.world.b.queries);
      });
      agree(seen, (['alb'], ['alb']));
    });

    testWidgets('an empty query asks nothing and clears the results', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        final had = run.shows('Alba alb');
        await run.type('   ');
        await run.debounce();
        await run.settle();
        return (had, run.shows('Alba alb'), run.world.a.queries);
      });
      agree(seen, (true, false, ['alb']));
    });

    testWidgets('a stale answer never replaces the newer query\'s results', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        final run = await _start(tester, view, world: world);
        world.a.searchGate = Completer<void>();
        world.a.gateQuery = 'old';
        await run.type('old');
        await run.debounce();
        await run.type('new');
        await run.debounce();
        await run.settle();
        final gate = world.a.searchGate!;
        gate.complete();
        await run.settle();
        return (world.a.queries, run.shows('Alba new'), run.shows('Alba old'));
      });
      agree(seen, (['old', 'new'], true, false));
    });

    testWidgets('submitting asks at once, and once', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.type('alb');
        (run.screen as dynamic).handleSearchSubmit();
        await run.settle();
        await tester.pump(const Duration(milliseconds: 600));
        return run.world.a.queries;
      });
      agree(seen, ['alb']);
    });
  });

  group('results and sections', () {
    testWidgets('the same hits, grouped in the same sections, over every server', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        return [
          for (final title in [
            'Alba alb',
            'Alba oculta alb',
            'Bruma alb',
            'Serie alb',
            // The TV shows one poster grid: no section titles.
            if (view == _View.phone) ...[t.libraries.groupings.movies, t.libraries.groupings.shows],
          ])
            '$title:${find.text(title).evaluate().length}',
        ];
      });
      expect(seen[_View.tv], seen[_View.phone]!.take(4).toList(), reason: 'the TV shows the same hits');
      expect(seen[_View.phone], everyElement(endsWith(':1')), reason: 'every hit and section title, once');
    });

    testWidgets('nothing found answers the empty message', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.a.searchResult = (_) => const [];
        world.b.searchResult = (_) => const [];
        final run = await _start(tester, view, world: world);
        await run.type('zzz');
        await run.debounce();
        await run.settle();
        return run.shows(t.messages.noResultsFound);
      });
      agree(seen, true);
    });
  });

  group('server failure', () {
    testWidgets('one server down: the others still show, the failure is said', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.b.searchDown = true;
        final run = await _start(tester, view, world: world);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        return (run.shows('Alba alb'), run.shows('Bruma alb'), run.shows(t.messages.searchPartialResults));
      });
      agree(seen, (true, false, true));
    });

    testWidgets('every server down: the failed state, and a new submit asks each server once', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.a.searchDown = true;
        world.b.searchDown = true;
        final run = await _start(tester, view, world: world);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        final failed = run.shows(t.explore.searchFailed);
        final before = world.a.queries.length;
        world.a.searchDown = false;
        world.b.searchDown = false;
        (run.screen as dynamic).handleSearchSubmit();
        await run.settle();
        return (failed, world.a.queries.length - before, run.shows('Alba alb'));
      });
      agree(seen, (true, 1, true));
    });
  });

  group('hidden libraries', () {
    testWidgets('a hidden library is excluded from searches and its genres are never asked', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        final run = await _start(tester, view, world: world, hidden: ['a:2']);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        return (
          world.a.excluded.single,
          world.b.excluded.single,
          world.a.genreLibraries..sort(),
          world.b.genreLibraries,
        );
      });
      agree(seen, ({'2'}, <String>{}, ['1'], ['1']));
    });
  });

  group('explore genres', () {
    testWidgets('same-name genres of every library and server are one tile', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.settle();
        return [
          for (final title in ['Drama', 'Acción', 'Comedia', 'Ciencia ficción'])
            '$title:${find.text(title).evaluate().length}',
          'drama:${find.text('drama').evaluate().length}',
        ];
      });
      agree(seen, ['Drama:1', 'Acción:1', 'Comedia:1', 'Ciencia ficción:1', 'drama:0']);
    });

    testWidgets('a library whose genres fail costs only its own tiles', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.a.genresDown.add('2');
        final run = await _start(tester, view, world: world);
        await run.settle();
        return [
          for (final title in ['Drama', 'Acción', 'Comedia']) '$title:${find.text(title).evaluate().length}',
        ];
      });
      agree(seen, ['Drama:1', 'Acción:1', 'Comedia:0']);
    });

    testWidgets('a hidden library adds no tiles of its own', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view, hidden: ['a:2']);
        await run.settle();
        return [
          for (final title in ['Drama', 'Comedia']) '$title:${find.text(title).evaluate().length}',
        ];
      });
      agree(seen, ['Drama:1', 'Comedia:0']);
    });

    testWidgets('a profile switch drops the old profile\'s genres, even one still on its way', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.a.genresGate = Completer<void>();
        final run = await _start(tester, view, world: world);
        // The old profile's genres are still being asked when the profile switches.
        run.screen.fullRefresh();
        await run.harness.libraries.updateLibraryOrder([_library('1', 'Otro', 'b')]);
        await tester.pump();
        world.a.genresGate!.complete();
        await run.settle();
        return [
          for (final title in ['Acción', 'Comedia', 'Ciencia ficción']) '$title:${find.text(title).evaluate().length}',
        ];
      });
      agree(seen, ['Acción:0', 'Comedia:0', 'Ciencia ficción:1']);
    });

    testWidgets('recent searches: remembered, newest first, cleared by a profile switch', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.type('alb');
        await run.debounce();
        await run.settle();
        await run.type('bru');
        await run.debounce();
        await run.settle();
        await run.type('');
        await run.settle();
        final before = (run.shows('alb'), run.shows('bru'));
        run.screen.fullRefresh();
        await run.settle();
        return (before, run.shows('alb'), run.shows('bru'));
      });
      agree(seen, ((true, true), false, false));
    });
  });

  group('genre browse', () {
    Future<void> openDrama(_Run run) async {
      await run.settle();
      await run.tester.tap(find.text('Drama'));
      await run.tester.pumpAndSettle();
    }

    testWidgets('pages contiguously over the libraries, no title twice', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        final run = await _start(tester, view, world: world);
        await openDrama(run);
        await run.scrollDown(steps: 80);
        final titles = [
          for (final e in find.byType(Text).evaluate()) (e.widget as Text).data,
        ].whereType<String>().where((s) => s.startsWith('Alfa') || s.startsWith('Beta')).toList();
        expect(titles.toSet().length, titles.length, reason: '$view: no title on screen twice');
        return (world.a.genrePages, world.b.genrePages);
      });
      agree(seen);
      final (aPages, bPages) = seen[_View.phone]!;
      expect(aPages.first, '1/d1@0x60');
      // 70 titles of a/1, then the 5 of a/2, then b/1: each library asked from where the last ended.
      expect(aPages, contains('1/d1@60x60'));
      expect(bPages.isEmpty || bPages.first.startsWith('1/d3@0x'), isTrue);
    });

    testWidgets('a failed page shows Retry, and Retry asks once', (tester) async {
      final seen = await both(tester, (view) async {
        final world = _World();
        world.a.genrePagesFailFrom = 0;
        final run = await _start(tester, view, world: world);
        await openDrama(run);
        final failed = run.shows(t.common.retry);
        final asked = world.a.genrePages.length;
        world.a.genrePagesFailFrom = null;
        await tester.tap(find.text(t.common.retry));
        await tester.pumpAndSettle();
        return (
          failed,
          asked,
          world.a.genrePages.length - asked,
          run.shows(t.common.retry),
          find.byType(KGenreBrowseScreen).evaluate().length,
        );
      });
      agree(seen, (true, 1, 1, false, 1));
    });
  });
}
