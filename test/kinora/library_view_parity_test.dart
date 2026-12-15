import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/mixins/refreshable.dart';
import 'package:plezy/screens/libraries/libraries_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../test_helpers/libraries_screen_harness.dart';
import '../test_helpers/library_fake_client.dart';
import '../test_helpers/prefs.dart';

/// The phone view (Kinora phone layout, Browse / Collections tabs) and the TV
/// view (Kinora TV layout, Explorar / Colecciones chips) of the same screen,
/// driven against the very same fake server. Whatever one does with the
/// server the other must do too: same requests, same items, same hidden
/// libraries, no answer from a previous profile.
enum _View { phone, tv }

const _phoneSize = Size(412, 915);
const _tvSize = Size(1920, 1080);

MediaLibrary _library(String id, String title, String server) =>
    MediaLibrary(id: id, backend: MediaBackend.plex, title: title, kind: MediaKind.movie, serverId: server);

/// What a view did to the server, reduced to what both must agree on.
class _Run {
  _Run(this.tester, this.view, this.client, this.harness);

  final WidgetTester tester;
  final _View view;
  final FakeLibraryClient client;
  final LibrariesScreenHarness harness;

  List<int> starts(String kind) => [for (final r in client.of(kind)) r.start];

  /// Each request starts where the previous one ended: no gap, no repeat.
  bool contiguous(String kind) {
    final requests = client.of(kind);
    for (var i = 1; i < requests.length; i++) {
      if (requests[i].start != requests[i - 1].start + requests[i - 1].size) return false;
    }
    return requests.isEmpty || requests.first.start == 0;
  }

  /// The titles of the cards on screen, in order.
  List<String> titles(String prefix) {
    final found = <String>[];
    for (final element in find.textContaining(RegExp('^$prefix ')).evaluate()) {
      found.add((element.widget as Text).data!);
    }
    return found;
  }

  Future<void> open(String tab, {bool settle = true}) async {
    await tester.ensureVisible(find.text(tab));
    await tester.pump();
    await tester.tap(find.text(tab));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A response is being held: the spinner never settles.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> openBrowse({bool settle = true}) => open(t.libraries.tabs.browse, settle: settle);
  Future<void> openCollections() => open(t.libraries.tabs.collections);

  /// Scrolls the open grid to its end, the way each view does (a fling on the
  /// phone, the D-pad held down on the TV).
  Future<void> scrollDown({int steps = 40}) async {
    if (view == _View.tv) {
      (tester.state(find.byType(LibrariesScreen)) as FocusableTab).focusActiveTabIfReady();
      await tester.pump();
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

  Future<void> tapRetry() async {
    await tester.tap(find.text(t.common.retry));
    await tester.pumpAndSettle();
  }

  /// What MainScreen does when the profile changes: the libraries are cleared,
  /// loaded again for the new profile, and the content tabs fully refreshed.
  Future<void> switchProfile(String prefix, List<MediaLibrary> libraries) async {
    client.itemPrefix = prefix;
    harness.libraries.clear();
    await tester.pump();
    await harness.libraries.updateLibraryOrder(libraries);
    screen.fullRefresh();
    await tester.pump();
  }

  FullRefreshable get screen => tester.state(find.byType(LibrariesScreen)) as FullRefreshable;
}

Future<_Run> _start(
  WidgetTester tester,
  _View view, {
  FakeLibraryClient? client,
  List<MediaLibrary>? libraries,
  bool registerClient = true,
  List<String> hidden = const [],
}) async {
  // Both views run in one test: start each from clean storage.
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
  final server = client ?? FakeLibraryClient();
  final harness = await LibrariesScreenHarness.create(
    clients: registerClient ? [server] : const [],
    libraryOrder: libraries ?? [_library('1', 'Cine', server.serverId.value)],
  );
  for (final key in hidden) {
    await harness.hiddenLibraries.hideLibrary(key);
  }
  await harness.pump(tester, size: view == _View.phone ? _phoneSize : _tvSize, dpr: view == _View.phone ? 2 : 1);
  await tester.pumpAndSettle();
  return _Run(tester, view, server, harness);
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
    }
    return out;
  }

  group('first page and paging', () {
    testWidgets('both ask for the first page at offset 0 and show the same first items', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openBrowse();
        return (starts: run.starts('browse'), titles: run.titles('Movie').take(6).toList());
      });
      expect(seen[_View.phone]!.starts.first, 0);
      expect(seen[_View.tv]!.starts.first, 0);
      expect(seen[_View.phone]!.titles, ['Movie 0', 'Movie 1', 'Movie 2', 'Movie 3', 'Movie 4', 'Movie 5']);
      expect(seen[_View.phone]!.titles, seen[_View.tv]!.titles);
    });

    testWidgets('scrolling to the end pages on with contiguous requests until everything is loaded', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openBrowse();
        await run.scrollDown();
        return (
          contiguous: run.contiguous('browse'),
          count: run.client.of('browse').length,
          starts: run.starts('browse'),
          loaded: run.client.of('browse').fold<int>(0, (a, r) => a + r.size),
        );
      });
      for (final view in _View.values) {
        final s = seen[view]!;
        expect(s.contiguous, isTrue, reason: '$view: ${s.starts}');
        expect(s.count, greaterThan(1), reason: '$view paged on after the first page: ${s.starts}');
        expect(s.starts.toSet().length, s.starts.length, reason: '$view never asked for the same page twice');
      }
    });

    testWidgets('collections page the same way', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openCollections();
        await run.scrollDown();
        return (
          first: run.starts('collections').first,
          starts: run.starts('collections'),
          unique: run.starts('collections').toSet().length == run.starts('collections').length,
        );
      });
      for (final view in _View.values) {
        expect(seen[view]!.first, 0);
        expect(seen[view]!.unique, isTrue, reason: '${seen[view]!.starts}');
      }
    });
  });

  group('failure and retry', () {
    testWidgets('a failed first page asks nothing more until Retry, then exactly one request', (tester) async {
      final seen = await both(tester, (view) async {
        final client = FakeLibraryClient()..failAll = true;
        final run = await _start(tester, view, client: client);
        await run.openBrowse();
        // Time passes (frames, a second of backoff timers): still the one failed request.
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final before = client.of('browse').length;
        client.failAll = false;
        await run.tapRetry();
        return (before: before, after: client.of('browse').length, shows: run.titles('Movie').isNotEmpty);
      });
      for (final view in _View.values) {
        final s = seen[view]!;
        expect(s.before, 1, reason: '$view: one request, no retry loop');
        expect(s.after, 2, reason: '$view: Retry issued exactly one request');
        expect(s.shows, isTrue, reason: '$view shows the items after Retry');
      }
    });

    testWidgets('a failed next page is not requested again on every frame', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view, client: FakeLibraryClient(browseCount: 400)..failFromStart = 30);
        await run.openBrowse();
        await run.scrollDown(steps: 24);
        final settled = run.client.of('browse').length;
        // Frames only (no time for a backoff): nothing may be asked.
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        return (settled: settled, after: run.client.of('browse').length);
      });
      for (final view in _View.values) {
        expect(seen[view]!.after, seen[view]!.settled, reason: '$view re-requested the failed page per frame');
      }
    });
  });

  group('hidden libraries', () {
    List<MediaLibrary> two(FakeLibraryClient client) => [
      _library('1', 'Cine', client.serverId.value),
      _library('2', 'Docs', client.serverId.value),
    ];

    FakeLibraryClient twoLibraryClient() => FakeLibraryClient()..prefixByLibrary.addAll({'1': 'Cine', '2': 'Docs'});

    testWidgets('a library hidden from the start is never requested; the visible one is shown', (tester) async {
      final seen = await both(tester, (view) async {
        final client = twoLibraryClient();
        final run = await _start(
          tester,
          view,
          client: client,
          libraries: two(client),
          hidden: ['${client.serverId.value}:1'],
        );
        await run.openBrowse();
        return (
          ids: client.libraryIds.toSet(),
          docs: run.titles('Docs').isNotEmpty,
          cine: run.titles('Cine').isNotEmpty,
        );
      });
      for (final view in _View.values) {
        expect(seen[view]!.ids, {'2'}, reason: '$view asked for a hidden library');
        expect(seen[view]!.docs, isTrue, reason: '$view shows the visible library');
        expect(seen[view]!.cine, isFalse, reason: '$view shows the hidden library');
      }
    });

    testWidgets('hiding the library on screen moves to the next visible one', (tester) async {
      final seen = await both(tester, (view) async {
        final client = twoLibraryClient();
        final run = await _start(tester, view, client: client, libraries: two(client));
        await run.openBrowse();
        final first = run.titles('Cine').isNotEmpty;
        await run.harness.hiddenLibraries.hideLibrary('${client.serverId.value}:1');
        await tester.pumpAndSettle();
        if (find.text(t.libraries.tabs.browse).evaluate().isNotEmpty) await run.openBrowse();
        return (first: first, docs: run.titles('Docs').isNotEmpty, cine: run.titles('Cine').isNotEmpty);
      });
      for (final view in _View.values) {
        expect(seen[view]!.first, isTrue, reason: '$view starts on the first library');
        expect(seen[view]!.docs, isTrue, reason: '$view moved to the visible library');
        expect(seen[view]!.cine, isFalse, reason: '$view still shows the hidden library');
      }
    });
  });

  group('profile switch', () {
    testWidgets('items loaded for the previous profile are replaced by the new profile\'s', (tester) async {
      final seen = await both(tester, (view) async {
        final client = FakeLibraryClient();
        final run = await _start(tester, view, client: client);
        await run.openBrowse();
        final before = run.titles('Movie').isNotEmpty;
        await run.switchProfile('Other', [_library('1', 'Cine', client.serverId.value)]);
        await tester.pumpAndSettle();
        if (run.titles('Other').isEmpty && find.text(t.libraries.tabs.browse).evaluate().isNotEmpty) {
          await run.openBrowse();
        }
        return (before: before, old: run.titles('Movie').length, fresh: run.titles('Other').length);
      });
      for (final view in _View.values) {
        final s = seen[view]!;
        expect(s.before, isTrue);
        expect(s.old, 0, reason: '$view kept the previous profile\'s items');
        expect(s.fresh, greaterThan(0), reason: '$view did not load the new profile\'s items');
      }
    });

    testWidgets('an answer for the previous profile that lands after the switch is discarded', (tester) async {
      final seen = await both(tester, (view) async {
        final client = FakeLibraryClient();
        final run = await _start(tester, view, client: client);
        // The old profile's first page is on its way when the profile changes.
        client.gate = Completer<void>();
        await run.openBrowse(settle: false);
        await run.switchProfile('Other', [_library('1', 'Cine', client.serverId.value)]);
        await tester.pump(const Duration(milliseconds: 600));
        if (find.text(t.libraries.tabs.browse).evaluate().isNotEmpty && client.requests.length < 2) {
          await tester.tap(find.text(t.libraries.tabs.browse));
          await tester.pump(const Duration(milliseconds: 600));
        }
        client.gate!.complete();
        client.gate = null;
        await tester.pumpAndSettle();
        return (old: run.titles('Movie').length, fresh: run.titles('Other').length);
      });
      for (final view in _View.values) {
        final s = seen[view]!;
        expect(s.old, 0, reason: '$view showed the previous profile\'s items');
        expect(s.fresh, greaterThan(0), reason: '$view did not load the new profile\'s items');
      }
    });
  });

  group('server offline', () {
    testWidgets('an unreachable server shows the failure with Retry, not an empty library', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view, registerClient: false);
        await run.openBrowse();
        return (
          retry: find.text(t.common.retry).evaluate().isNotEmpty,
          empty: find.text(t.libraries.thisLibraryIsEmpty).evaluate().isNotEmpty,
        );
      });
      for (final view in _View.values) {
        expect(seen[view]!.empty, isFalse, reason: '$view says the library is empty while the server is offline');
        expect(seen[view]!.retry, isTrue, reason: '$view offers Retry');
      }
    });

    testWidgets('Retry loads the library once the server is back', (tester) async {
      final seen = await both(tester, (view) async {
        final client = FakeLibraryClient();
        final run = await _start(tester, view, client: client, registerClient: false);
        await run.openBrowse();
        run.harness.manager.debugRegisterClientForTesting(client);
        await run.tapRetry();
        return (asked: client.of('browse').length, shows: run.titles('Movie').isNotEmpty);
      });
      for (final view in _View.values) {
        expect(seen[view]!.shows, isTrue, reason: '$view did not recover after the server came back');
        expect(seen[view]!.asked, 1, reason: '$view: Retry asked once');
      }
    });
  });
}
