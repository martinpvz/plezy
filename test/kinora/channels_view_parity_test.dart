import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/channels/channel_logos.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/channels/channel_widgets.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/home/tv_channels.dart';
import 'package:plezy/kinora/tv/home/tv_rows.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import 'channels/channel_fakes.dart';

/// The phone view (Kinora phone layout) and the TV view (Kinora TV layout) of
/// the Home "Canales" row and of a channel's page, driven against the very
/// same fake server. Whatever one does with the server the other must do too:
/// same requests, same channels, same shelves, same hidden libraries, same
/// paging, the same loyalty to the active profile.
enum _View { phone, tv }

const _phoneSize = Size(412, 915);
const _tvSize = Size(1920, 1080);

/// A server whose answers wait for [gate] while it is set.
class _World extends FakeChannelServer {
  _World() : super() {
    stock();
  }

  Completer<void>? gate;

  void stock() {
    add('1', MediaKind.movie, studio: 'Pixar', count: 260);
    add('1', MediaKind.movie, studio: 'Netflix', count: 4);
    add('1', MediaKind.movie, studio: 'Netflix', title: 'Half watched', viewOffsetMs: 1200000);
    add('2', MediaKind.show, network: 'Netflix', count: 5);
    add('2', MediaKind.show, network: 'Apple TV+', count: 3);
    // The hidden library.
    add('3', MediaKind.movie, studio: 'Warner Bros. Pictures', count: 8);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    final held = gate;
    if (held != null) await held.future;
    return super.fetchLibraryPagedContent(libraryId, query: query, libraryKind: libraryKind, abort: abort);
  }

  /// What was asked of the server, as text, order aside.
  List<String> get asked => [
    for (final (library, q) in queries)
      '$library ${q.kind?.name} ${q.sort?.field} ${q.offset}+${q.limit} '
          '${[for (final f in q.filters) '${f.field}=${f.values.join(',')}']}',
  ]..sort();
}

/// The repository, remembering every shelf it answered.
class _RecordingRepository extends KChannelsRepository {
  _RecordingRepository({required super.studioLister})
    : super(store: MemoryChannelsStore(), availabilityStore: MemoryAvailabilityStore());

  final List<String> shelves = [];

  @override
  Future<KChannelShelf> shelf(
    KChannelSummary summary,
    KChannelShelfKind kind,
    KChannelClientFor clientFor, {
    bool force = false,
  }) async {
    final result = await super.shelf(summary, kind, clientFor, force: force);
    shelves.add('${summary.channel.id}/${kind.name}: ${result.items.map((i) => i.id).join(',')} more=${result.more}');
    return result;
  }

  List<String> get sortedShelves => [...shelves]..sort();
}

class _Libraries extends LibrariesProvider {
  _Libraries(this._list);
  final List<MediaLibrary> _list;
  bool loading = false;

  @override
  List<MediaLibrary> get libraries => _list;

  @override
  bool get isLoading => loading;

  void ping() => notifyListeners();
}

class _ActiveProfile extends ChangeNotifier implements ActiveProfileProvider {
  String? id = 'adult';

  @override
  String? get activeId => id;

  void switchTo(String next) {
    id = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _libraries = [
  fakeLibrary('1', MediaKind.movie),
  fakeLibrary('2', MediaKind.show),
  fakeLibrary('3', MediaKind.movie),
];

class _Run {
  _Run(this.tester, this.view, this.world, this.lister, this.repository, this.libs, this.hidden, this.profile);

  final WidgetTester tester;
  final _View view;
  final _World world;
  final FakeStudioLister lister;
  final _RecordingRepository repository;
  final _Libraries libs;
  final HiddenLibrariesProvider hidden;
  final _ActiveProfile profile;

  Future<void> wait([int ms = 60]) async {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> loadHome() async {
    await tester.pump(KChannelsHomeSliver.startDelay);
    await wait();
  }

  /// The channels the row shows, in order (what the tiles on screen say).
  List<String> get tiles => view == _View.phone
      ? [for (final w in tester.widgetList<KChannelTile>(find.byType(KChannelTile))) w.summary.channel.id]
      : [for (final w in tester.widgetList<KTvChannelTile>(find.byType(KTvChannelTile))) w.summary.channel.id];

  Future<void> openChannelAt(int index) async {
    final finder = view == _View.phone ? find.byType(KChannelTile).at(index) : find.byType(KTvChannelTile).at(index);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await wait();
    // A row is built when it scrolls into reach: bring them all.
    await sections();
  }

  List<String> get _visibleSections => [
    for (final title in ['Recently Added', 'Continue Watching', 'Movies', 'TV Shows'])
      if (find.text(title, skipOffstage: false).evaluate().isNotEmpty) title,
  ];

  /// The titles of the page's rows, as shown (as they scroll past: both
  /// lists build a row when it comes near).
  Future<List<String>> sections() async {
    final shown = <String>{..._visibleSections};
    if (find.byType(CustomScrollView).evaluate().isNotEmpty) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -1400));
      await wait();
      await wait();
      shown.addAll(_visibleSections);
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 1400));
      await wait();
      shown.addAll(_visibleSections);
    }
    return [
      for (final title in ['Recently Added', 'Continue Watching', 'Movies', 'TV Shows'])
        if (shown.contains(title)) title,
    ];
  }

  Future<void> seeAll(String section) async {
    if (view == _View.phone) {
      await tester.tap(find.text(section));
    } else {
      // The row's trailing tile, at the end of the row.
      await tester.ensureVisible(find.text(section));
      await tester.pump();
      final row = find.ancestor(of: find.text(section), matching: find.byType(KTvCardRow)).first;
      final more = find.descendant(of: row, matching: find.text(t.kinoraHome.exploreAll));
      await tester.dragUntilVisible(
        more,
        find.descendant(of: row, matching: find.byType(ListView)),
        const Offset(-800, 0),
      );
      // To the very end, so the tile is fully on screen.
      await tester.drag(find.descendant(of: row, matching: find.byType(ListView)), const Offset(-1500, 0));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(more);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await wait();
  }

  Future<void> scrollToEnd() async {
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -2500));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<_Run> _start(WidgetTester tester, _View view, {bool openHome = true, List<String> hide = const []}) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  LocaleSettings.setLocaleSync(AppLocale.en);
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
  await SettingsService.getInstance();
  await StorageService.getInstance();
  final world = _World();
  final lister = FakeStudioLister(world);
  final repository = _RecordingRepository(studioLister: lister.call);
  final libs = _Libraries(_libraries);
  final hidden = HiddenLibrariesProvider();
  await hidden.ensureInitialized();
  for (final key in hide) {
    await hidden.hideLibrary(key);
  }
  final profile = _ActiveProfile();
  final servers = testMultiServer(clients: [world]);
  addTearDown(libs.dispose);
  addTearDown(hidden.dispose);
  addTearDown(profile.dispose);
  tester.view.devicePixelRatio = view == _View.phone ? 2 : 1;
  tester.view.physicalSize = (view == _View.phone ? _phoneSize : _tvSize) * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final Widget row = view == _View.phone
      ? CustomScrollView(slivers: [KChannelsHomeSliver(repository: repository)])
      : ListView(children: [KTvChannelsRow(repository: repository)]);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<MultiServerProvider>.value(value: servers.provider),
        ChangeNotifierProvider<LibrariesProvider>.value(value: libs),
        ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hidden),
        ChangeNotifierProvider<ActiveProfileProvider>.value(value: profile),
      ],
      child: MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(backgroundColor: Colors.black, body: row),
      ),
    ),
  );
  final run = _Run(tester, view, world, lister, repository, libs, hidden, profile);
  if (openHome) await run.loadHome();
  return run;
}

void main() {
  setUpAll(KChannelLogos.preload);

  // Artwork asks the image cache for a directory; nothing is downloaded.
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('kinora_parity').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir,
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      Directory(dir).deleteSync(recursive: true);
    });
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
      await tester.pump(const Duration(milliseconds: 100));
    }
    return out;
  }

  void agree<T>(Map<_View, T> seen, [Object? expected]) {
    // Compared as text: records of lists and sets have no value equality.
    expect('${seen[_View.tv]}', '${seen[_View.phone]}', reason: 'the TV must do what the phone does');
    if (expected != null) expect('${seen[_View.phone]}', '$expected');
  }

  group('Home row', () {
    testWidgets('both ask the servers the same questions and show the same channels, hidden libraries left out', (
      tester,
    ) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view, openHome: false, hide: ['srv:3']);
        // Nothing goes out before Home has settled.
        expect(run.lister.calls, 0);
        expect(run.world.queries, isEmpty);
        await run.loadHome();
        return (run.repository.channels.value!.map((c) => c.channel.id), run.world.asked, run.lister.calls);
      });
      agree(seen);
      final (ids, asked, lists) = seen[_View.phone]!;
      expect(ids, ['disneyplus', 'netflix', 'appletv']);
      expect(lists, 2, reason: 'the hidden library is not even listed');
      expect(asked.where((q) => q.startsWith('3 ')), isEmpty);
    });

    testWidgets('each shows the tiles of the channels the repository holds', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        return run.tiles.take(3).toList();
      });
      agree(seen, ['disneyplus', 'netflix', 'max']);
    });

    testWidgets('the hidden key set drives both: un-hiding brings the channel back', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view, hide: ['srv:3']);
        final before = run.tiles.toList();
        await run.hidden.unhideLibrary('srv:3');
        await run.wait();
        return (before, run.tiles.toList());
      });
      agree(seen, (['disneyplus', 'netflix', 'appletv'], ['disneyplus', 'netflix', 'max', 'appletv']));
    });

    testWidgets('a profile switch never shows the previous profile\'s channels', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        final before = run.tiles.toList();
        // The kid's server has no Pixar; the answer is held.
        run.world.libraries['1']!.removeWhere((title) => title.studios.contains('Pixar'));
        run.world.gate = Completer<void>();
        run.lister.gate = Completer<void>();
        run.profile.switchTo('kid');
        await run.wait();
        final during = run.tiles.toList();
        run.world.gate!.complete();
        run.lister.gate!.complete();
        await run.wait();
        return (before, during, run.tiles.toList());
      });
      agree(seen, (['disneyplus', 'netflix', 'max', 'appletv'], <String>[], ['netflix', 'max', 'appletv']));
    });

    testWidgets('a failure shows nothing, asks nothing again by itself', (tester) async {
      final seen = await both(tester, (view) async {
        final run = _start(tester, view, openHome: false);
        final started = await run;
        started.lister.fail = true;
        await started.loadHome();
        final calls = started.lister.calls;
        await started.wait(200);
        await started.tester.pump(const Duration(seconds: 5));
        return (started.tiles, calls, started.lister.calls);
      });
      agree(seen, (<String>[], 3, 3));
    });
  });

  group('channel page', () {
    testWidgets('both ask the same questions and show the same rows', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        run.world.queries.clear();
        await run.openChannelAt(1);
        return (run.world.asked, run.repository.sortedShelves, await run.sections());
      });
      agree(seen);
      final (_, shelves, sections) = seen[_View.phone]!;
      expect(sections, ['Recently Added', 'Continue Watching', 'Movies', 'TV Shows']);
      expect(shelves, hasLength(4));
      expect(shelves.where((s) => s.startsWith('netflix/continueWatching: ') && s.contains('item-')), isNotEmpty);
    });

    testWidgets('a channel without a kind of title leaves that row out', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openChannelAt(2);
        return await run.sections();
      });
      agree(seen, ['Recently Added', 'Movies']);
    });

    testWidgets('a failing server: no rows, one ask per row, no loop', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        run.world
          ..queries.clear()
          ..failures = 100000;
        await run.openChannelAt(1);
        final asked = run.world.asked.length;
        await run.wait(200);
        await run.tester.pump(const Duration(seconds: 5));
        return (await run.sections(), asked, run.world.asked.length);
      });
      agree(seen);
      final (sections, asked, later) = seen[_View.phone]!;
      expect(sections, isEmpty);
      expect(later, asked, reason: 'nothing asked again by itself');
    });

    testWidgets('a profile switch while the page is open leaves none of the previous profile\'s rows', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openChannelAt(1);
        final before = await run.sections();
        run.repository.adoptProfile('kid');
        await run.wait();
        return (before, await run.sections());
      });
      agree(seen, (['Recently Added', 'Continue Watching', 'Movies', 'TV Shows'], <String>[]));
    });

    testWidgets('see all pages contiguously, with no gap and no overlap', (tester) async {
      final seen = await both(tester, (view) async {
        final run = await _start(tester, view);
        await run.openChannelAt(0);
        expect(await run.sections(), ['Recently Added', 'Movies']);
        run.world.queries.clear();
        await run.seeAll('Movies');
        await run.scrollToEnd();
        // The titles of the Movies row only (the page also keeps its own ask).
        final offsets = [
          for (final (_, q) in run.world.queries)
            if (q.sort?.field == 'originallyAvailableAt') q.offset,
        ];
        return offsets;
      });
      agree(seen);
      final offsets = seen[_View.phone]!;
      expect(offsets, isNotEmpty);
      expect(offsets, [for (var i = 0; i < offsets.length; i++) i * 100], reason: '0, 100, 200, ...');
      expect(offsets.length, greaterThanOrEqualTo(3), reason: 'it went past the first 200 titles');
    });
  });
}
