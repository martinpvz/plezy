import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_trailer.dart';
import 'package:plezy/kinora/home/featured_trailer_row.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/models/featured_collection_choice.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:provider/provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/optimized_media_image.dart' show ClearLogoImage;

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _videoKey = Key('featured-video');
const _choice = FeaturedCollectionChoice(serverId: 's1', collectionId: 'c1', title: 'Tendencias');

class _FakePlayer implements KTrailerPlayer {
  _FakePlayer(this.source);

  final KTrailerSource source;
  final ValueNotifier<KTrailerPlayback> state = ValueNotifier(const KTrailerPlayback());
  final List<String> calls = [];
  bool disposed = false;

  @override
  ValueListenable<KTrailerPlayback> get playback => state;

  @override
  Future<void> prepare() async {
    calls.add('prepare');
    state.value = const KTrailerPlayback(size: Size(1920, 1080));
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _set(playing: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _set(playing: false);
  }

  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');

  @override
  Future<void> seekTo(Duration position) async => calls.add('seek');

  @override
  Widget buildView() => const ColoredBox(key: _videoKey, color: Colors.red);

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
  }

  void _set({Duration? position, bool? playing, bool ended = false}) {
    final v = state.value;
    state.value = KTrailerPlayback(
      size: v.size,
      position: position ?? v.position,
      playing: playing ?? v.playing,
      ended: ended,
    );
  }

  void advance(Duration position) => _set(position: position);
  void end() => _set(ended: true, playing: false);
}

class _Harness {
  final ScrollController scroll = ScrollController();
  final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
  final List<_FakePlayer> players = [];
  final List<int> aliveWhenCreated = [];
  final List<String> opened = [];
  int loads = 0;
  int resolves = 0;
  double topGap = 0;
  bool hasTrailer = true;
  List<MediaItem> items = [
    for (var i = 0; i < 4; i++) testMediaItem(id: 'm$i', title: 'Movie $i', serverId: 's1', year: 2020 + i),
  ];
  Future<List<MediaItem>> Function(FeaturedCollectionChoice choice)? loader;
  Future<MediaItem?> Function(MediaItem item)? enricher;

  final ValueNotifier<int> refresh = ValueNotifier<int>(0);

  _FakePlayer get player => players.last;
  int get alive => players.where((p) => !p.disposed).length;

  HiddenLibrariesProvider? hidden;

  Widget app() => _withHidden(
    MaterialApp(
      navigatorKey: navigator,
      home: Scaffold(
        body: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: topGap)),
            SliverToBoxAdapter(
              child: KFeaturedTrailerRow(
                scrollController: scroll,
                onOpenItem: (item) => opened.add(item.id),
                refreshListenable: refresh,
                refreshToken: () => refresh.value,
                minRefreshGap: Duration.zero,
                itemsLoader:
                    loader ??
                    (choice) async {
                      loads++;
                      return items;
                    },
                itemEnricher: enricher ?? (item) async => null,
                resolveTrailer: (item) async {
                  resolves++;
                  return hasTrailer ? KTrailerSource(uri: Uri.parse('https://server.test/${item.id}.mp4')) : null;
                },
                playerFactory: (source) {
                  aliveWhenCreated.add(alive);
                  final player = _FakePlayer(source);
                  players.add(player);
                  return player;
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 3000)),
          ],
        ),
      ),
    ),
  );

  Widget _withHidden(Widget child) =>
      hidden == null ? child : ChangeNotifierProvider<HiddenLibrariesProvider?>.value(value: hidden, child: child);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.pump();
  }

  /// The row has settled on its card, waited out the delay, and the player is
  /// open (not shown yet).
  Future<void> start(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  /// [start], then enough playback for the video to be shown.
  Future<void> show(WidgetTester tester) async {
    await start(tester);
    player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  void dispose() => scroll.dispose();
}

Finder get _video => find.byKey(_videoKey);
Finder get _list => find.byType(ListView);

void main() {
  late _Harness h;

  setUp(() async {
    resetSharedPreferencesForTest();
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.featuredCollection, _choice);
    KFeaturedRowCache.debugReset();
    KDetailTrailerController.sessionMuted = true;
    OverlaySheetController.openSheetCount.value = 0;
    h = _Harness();
  });

  tearDown(() {
    OverlaySheetController.openSheetCount.value = 0;
    KDetailTrailerController.sessionMuted = true;
    KTrailerRelease.flush();
    h.dispose();
  });

  testWidgets('no collection chosen: the row is not there at all', (tester) async {
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.featuredCollection, null);
    await h.pump(tester);

    expect(_list, findsNothing);
    expect(find.text('Tendencias'), findsNothing);
    expect(tester.getSize(find.byType(KFeaturedTrailerRow, skipOffstage: false)).height, 0);
    expect(h.loads, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(h.players, isEmpty);
  });

  testWidgets('a failed or empty load leaves no row', (tester) async {
    h.loader = (_) async => throw StateError('offline');
    await h.pump(tester);
    expect(_list, findsNothing);
    expect(find.text('Tendencias'), findsNothing);
  });

  testWidgets('on a tablet the cards are scaled by KTablet.cardScale', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 1180);
    addTearDown(tester.view.reset);
    await h.pump(tester);
    expect(tester.getSize(find.byType(ClipRRect).first), const Size(375, 500));
  });

  testWidgets('the row shows the collection title, its subtitle and the cards', (tester) async {
    // A phone: the default 800 x 600 window is a (small) tablet.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await h.pump(tester);

    expect(find.text('Tendencias'), findsOneWidget);
    expect(find.text('Featured collection'), findsOneWidget);
    expect(find.text('Movie 0'), findsOneWidget);
    // 300 x 400 cards.
    final card = find.byType(ClipRRect).first;
    expect(tester.getSize(card), const Size(300, 400));
    // Cards past the viewport are not built.
    expect(find.text('Movie 3'), findsNothing);
    await tester.tap(find.text('Movie 0'));
    expect(h.opened, ['m0']);
  });

  testWidgets('at most 20 cards, and only the setting decides which collection', (tester) async {
    h.items = [for (var i = 0; i < 30; i++) testMediaItem(id: 'x$i', title: 'X$i', serverId: 's1')];
    final seen = <String>[];
    h.loader = (choice) async {
      seen.add(choice.collectionId);
      return h.items;
    };
    await h.pump(tester);
    expect(seen, ['c1']);
    expect(tester.widget<ListView>(_list).childrenDelegate.estimatedChildCount, 20);
  });

  testWidgets('the front card plays muted after the delay, with its mute button; it fades back at the end', (
    tester,
  ) async {
    await h.pump(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.players, isEmpty, reason: 'inside the 300 ms debounce');
    // The front card's source was looked up ahead of time.
    expect(h.resolves, 1);

    await h.start(tester);
    expect(h.players, hasLength(1));
    expect(h.player.calls, containsAllInOrder(['prepare', 'volume:0.0', 'play']));
    expect(_video, findsNothing, reason: 'hidden until it has drawn');
    expect(find.bySemanticsLabel('Unmute trailer'), findsNothing);

    h.player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_video, findsOneWidget);
    expect(find.bySemanticsLabel('Unmute trailer'), findsOneWidget);

    h.player.end();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_video, findsNothing);
    expect(find.bySemanticsLabel('Unmute trailer'), findsNothing);
    expect(h.player.disposed, isTrue);

    // Not looped, not advanced to the next card.
    await tester.pump(const Duration(seconds: 5));
    expect(h.players, hasLength(1));
  });

  testWidgets('the mute button toggles the volume', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    await tester.tap(find.bySemanticsLabel('Unmute trailer'));
    await tester.pump();
    expect(h.player.calls.last, 'volume:1.0');
    await tester.tap(find.bySemanticsLabel('Mute trailer'));
    await tester.pump();
    expect(h.player.calls.last, 'volume:0.0');
  });

  testWidgets('the mute choice is the session one shared with the detail hero', (tester) async {
    KDetailTrailerController.sessionMuted = false;
    await h.pump(tester);
    await h.start(tester);
    expect(h.player.calls, containsAllInOrder(['prepare', 'play']));
    expect(h.player.calls.where((c) => c.startsWith('volume')), isEmpty, reason: 'already at 1.0: nothing to send');
    await h.show(tester);
    await tester.tap(find.bySemanticsLabel('Mute trailer'));
    await tester.pump();
    expect(KDetailTrailerController.sessionMuted, isTrue);
  });

  testWidgets('a sheet over Home stops the trailer; closing it brings it back', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(_video, findsOneWidget);
    OverlaySheetController.openSheetCount.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_video, findsNothing);
    expect(h.alive, 1, reason: 'parked, not freed');
    expect(h.player.state.value.playing, isFalse);
    OverlaySheetController.openSheetCount.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(h.players, hasLength(1), reason: 'the same player plays on');
    expect(h.player.state.value.playing, isTrue);
    expect(_video, findsOneWidget);
    expect(h.player.calls.where((c) => c == 'prepare' || c.startsWith('volume')).length, 2);
  });

  testWidgets('opening and closing sheets create no new player', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    for (var i = 0; i < 3; i++) {
      OverlaySheetController.openSheetCount.value = 1;
      await tester.pump(const Duration(milliseconds: 400));
      OverlaySheetController.openSheetCount.value = 0;
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(h.players, hasLength(1), reason: 'before: one new player per gate closing (7 here)');
    expect(h.alive, 1);
    expect(_video, findsOneWidget);
  });

  testWidgets('a gate closed for more than 30 s frees the player; a shorter one does not', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    OverlaySheetController.openSheetCount.value = 1;
    await tester.pump();
    await tester.pump(const Duration(seconds: 29));
    expect(h.alive, 1);
    OverlaySheetController.openSheetCount.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(h.players, hasLength(1));
    expect(h.alive, 1);

    OverlaySheetController.openSheetCount.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 31));
    expect(h.alive, 0, reason: 'released after 30 s hidden');
    OverlaySheetController.openSheetCount.value = 0;
    await tester.pump();
    await h.start(tester);
    expect(h.players, hasLength(2), reason: 'a new one only once it is wanted again');
    expect(h.alive, 1);
  });

  testWidgets('swiping across three cards without a pause creates no player; settling creates one', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(h.players, hasLength(1));
    for (var page = 0; page < 3; page++) {
      await tester.drag(_list, const Offset(-250, 0), warnIfMissed: false);
      // Next swipe begins well inside the settle delay of the last one.
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(h.players, hasLength(1), reason: 'nothing is created while cards pass');
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(h.players.length, lessThanOrEqualTo(2), reason: 'only the settled card gets one (source cannot change)');
    expect(h.alive, 1);
    expect(h.aliveWhenCreated, everyElement(0));
  });

  test('the featured cache is per profile and keeps at most 200 enriched items', () {
    expect(KFeaturedRowCache.adoptProfile('a'), isFalse);
    KFeaturedRowCache.write(_choice, [testMediaItem(id: 'x', serverId: 's1')]);
    expect(KFeaturedRowCache.adoptProfile('a'), isFalse);
    expect(KFeaturedRowCache.read(_choice), isNotNull);
    expect(KFeaturedRowCache.adoptProfile('b'), isTrue);
    expect(KFeaturedRowCache.read(_choice), isNull);
    for (var i = 0; i < 250; i++) {
      KFeaturedRowCache.writeEnriched('k$i', testMediaItem(id: 'i$i', serverId: 's1'));
    }
    expect(KFeaturedRowCache.enriched, hasLength(KFeaturedRowCache.maxEnriched));
    expect(KFeaturedRowCache.enriched.containsKey('k0'), isFalse);
    expect(KFeaturedRowCache.enriched.containsKey('k249'), isTrue);
  });

  testWidgets('dragging the row stops the trailer; the next card gets its own, never two at once', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    final first = h.player;

    final gesture = await tester.startGesture(tester.getCenter(_list));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    // Silenced at once, fading out.
    expect(first.calls.last, 'pause');
    await gesture.moveBy(const Offset(-220, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_video, findsNothing, reason: 'no video while the finger is on the row');
    expect(h.players, hasLength(1), reason: 'nothing starts during the drag');

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    // Snapped on the second card: its trailer starts after the delay.
    await h.start(tester);
    expect(h.players, hasLength(2));
    expect(first.disposed, isTrue);
    expect(h.aliveWhenCreated, everyElement(0), reason: 'the previous player is freed before the next exists');
    expect(h.alive, 1);
    expect(h.player.source.uri.path, '/m1.mp4');
  });

  testWidgets('paging across several cards never leaves more than one player alive', (tester) async {
    await h.pump(tester);
    for (var page = 0; page < 3; page++) {
      await h.show(tester);
      expect(h.alive, 1);
      await tester.drag(_list, const Offset(-250, 0));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(h.alive, lessThanOrEqualTo(1));
    }
    await h.show(tester);
    expect(h.players.length, greaterThanOrEqualTo(3));
    expect(h.aliveWhenCreated, everyElement(0));
    expect(h.alive, 1);
  });

  testWidgets('trailerAutoplay = never starts nothing, and turning it on mid-play stops it', (tester) async {
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.trailerAutoplay, TrailerAutoplay.never);
    await h.pump(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(h.resolves, 0);
    expect(h.players, isEmpty);

    await settings.write(SettingsService.trailerAutoplay, TrailerAutoplay.always);
    await tester.pump();
    await h.show(tester);
    expect(_video, findsOneWidget);

    await settings.write(SettingsService.trailerAutoplay, TrailerAutoplay.never);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_video, findsNothing);
    expect(h.alive, 0, reason: 'the setting off frees it');
  });

  testWidgets('a card without a trailer just shows its artwork, and is not asked twice', (tester) async {
    h.hasTrailer = false;
    await h.pump(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(h.resolves, 2, reason: 'the front card and the next, once each');
    expect(h.players, isEmpty);
    expect(_video, findsNothing);
  });

  testWidgets('a row mostly off screen does not start, and stops when it scrolls away', (tester) async {
    h.topGap = 700;
    await h.pump(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(h.players, isEmpty, reason: 'below the fold');

    h.scroll.jumpTo(500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await h.show(tester);
    expect(_video, findsOneWidget);

    h.scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
    expect(_video, findsNothing);
    expect(h.alive, 1, reason: 'parked, not freed');
    expect(h.player.state.value.playing, isFalse);
  });

  testWidgets('the app going to the background releases the player; coming back makes a new one', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(_video, findsOneWidget);

    // No frames are drawn in the background: the decoder goes at once, without
    // waiting for a fade or for the park timer.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    KTrailerRelease.flush();
    expect(h.alive, 0);
    // (No frame is drawn while paused, so the tree only drops the video on
    // the next frame after resuming; the decoder is what matters here.)

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await h.start(tester);
    expect(h.players, hasLength(2));
    expect(h.alive, 1);
  });

  testWidgets('a page pushed over Home releases the player at once', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(_video, findsOneWidget);

    unawaited(
      h.navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('detail')))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    KTrailerRelease.flush();
    expect(h.alive, 0, reason: 'no second decoder under the page');
    expect(h.players, hasLength(1), reason: 'and nothing starts under the page');
    await tester.pump(const Duration(seconds: 2));
    expect(h.players, hasLength(1));
  });

  testWidgets('a player that failed while parked is not shown again: it is released', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    OverlaySheetController.openSheetCount.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(h.alive, 1);
    h.player.state.value = const KTrailerPlayback(size: Size(1920, 1080), failed: true);
    OverlaySheetController.openSheetCount.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    KTrailerRelease.flush();
    expect(h.alive, 0);
    expect(_video, findsNothing);
  });

  testWidgets('a player that ended while parked is not shown again: it is released', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    OverlaySheetController.openSheetCount.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    h.player.end();
    OverlaySheetController.openSheetCount.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    KTrailerRelease.flush();
    expect(h.alive, 0);
    expect(_video, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(h.players, hasLength(1), reason: 'the card that played out does not restart');
  });

  testWidgets('the player opens right after the debounce: the source was resolved ahead of time', (tester) async {
    await h.pump(tester);
    // Resolved when the row became visible, before any player was wanted.
    expect(h.resolves, greaterThanOrEqualTo(1));
    expect(h.players, isEmpty);
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(h.players, hasLength(1));
    expect(h.resolves, 2, reason: 'the next card is looked up while this one starts; nothing is asked twice');
  });

  testWidgets('cards get their clear logo from the full record, the title only when there is none', (tester) async {
    final asked = <String>[];
    h.enricher = (item) async {
      asked.add(item.id);
      return item.id == 'm1' ? null : item.copyWith(clearLogoPath: '/logo/${item.id}');
    };
    await h.pump(tester);
    expect(asked.first, 'm0', reason: 'front card first');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, ['m0', 'm1', 'm2', 'm3']);
    expect(KFeaturedRowCache.enriched, isNotEmpty);
    // m0 got a logo path; m1 has none, so its title shows.
    expect(find.byType(ClearLogoImage), findsWidgets);
    expect(find.text('Movie 1'), findsOneWidget);
  });

  testWidgets('the vertical page scroll does not rebuild the row or its cards', (tester) async {
    h.topGap = 100;
    await h.pump(tester);
    await h.show(tester);
    final before = KFeaturedTrailerRow.debugBuilds;
    for (final offset in [50.0, 120.0, 300.0, 0.0]) {
      h.scroll.jumpTo(offset);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(KFeaturedTrailerRow.debugBuilds, before);
  });

  testWidgets('no video layer exists until a trailer shows, and none is an Opacity', (tester) async {
    await h.pump(tester);
    await h.start(tester);
    expect(_video, findsNothing);
    h.player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_video, findsOneWidget);
    expect(find.ancestor(of: _video, matching: find.byType(Opacity)), findsNothing);
  });

  testWidgets('a refresh with the same ids in the same order still shows changed titles', (tester) async {
    await h.pump(tester);
    expect(find.text('Movie 0'), findsOneWidget);
    expect(h.loads, 1);

    h.items = [for (final item in h.items) item.copyWith(title: '${item.title} (remastered)')];
    h.refresh.value++;
    await tester.pump();
    await tester.pump();

    expect(h.loads, 2);
    expect(find.text('Movie 0 (remastered)'), findsOneWidget);
    expect(find.text('Movie 0'), findsNothing);
  });

  testWidgets('titles of a library the user hid are left out, and come back when it is shown again', (tester) async {
    h.items = [
      testMediaItem(id: 'a', title: 'Visible', serverId: 's1', libraryId: 'L1'),
      testMediaItem(id: 'b', title: 'Hidden one', serverId: 's1', libraryId: 'L2'),
      testMediaItem(id: 'c', title: 'Unattributed', serverId: 's1'),
    ];
    final hidden = (await tester.runAsync(() async {
      final provider = HiddenLibrariesProvider();
      await provider.hideLibrary('s1:L2');
      return provider;
    }))!;
    h.hidden = hidden;
    await h.pump(tester);
    await tester.pump();

    expect(find.text('Visible'), findsOneWidget);
    expect(find.text('Hidden one'), findsNothing);
    expect(find.text('Unattributed'), findsOneWidget);
    expect(tester.widget<ListView>(_list).childrenDelegate.estimatedChildCount, 2);

    await tester.runAsync(() => hidden.unhideLibrary('s1:L2'));
    await tester.pump();
    expect(tester.widget<ListView>(_list).childrenDelegate.estimatedChildCount, 3);
  });

  testWidgets('a collection that lives in a hidden library shows no row', (tester) async {
    final settings = await SettingsService.getInstance();
    await settings.write(
      SettingsService.featuredCollection,
      const FeaturedCollectionChoice(serverId: 's1', collectionId: 'c1', title: 'Tendencias', libraryId: 'L9'),
    );
    final hidden = (await tester.runAsync(() async {
      final provider = HiddenLibrariesProvider();
      await provider.hideLibrary('s1:L9');
      return provider;
    }))!;
    h.hidden = hidden;
    await h.pump(tester);
    await tester.pump();
    expect(_list, findsNothing);
  });

  testWidgets('a cached collection is shown at once and not fetched again until Home refreshes', (tester) async {
    await h.pump(tester);
    expect(h.loads, 1);
    await tester.pumpWidget(const SizedBox());
    await h.pump(tester);
    expect(find.text('Movie 0'), findsOneWidget);
    expect(h.loads, 1);
  });

  test('the row cache is emptied by the first real profile id when it was written under none', () {
    KFeaturedRowCache.debugReset();
    expect(KFeaturedRowCache.adoptProfile(null), isFalse);
    KFeaturedRowCache.write(_choice, [testMediaItem(id: 'x', title: 'X', serverId: 's1')]);
    expect(KFeaturedRowCache.adoptProfile('kids'), isTrue);
    expect(KFeaturedRowCache.read(_choice), isNull);

    KFeaturedRowCache.write(_choice, [testMediaItem(id: 'y', title: 'Y', serverId: 's1')]);
    expect(KFeaturedRowCache.adoptProfile('kids'), isFalse, reason: 'same profile keeps it');
    expect(KFeaturedRowCache.read(_choice), isNotNull);
    expect(KFeaturedRowCache.adoptProfile('adult'), isTrue);
    expect(KFeaturedRowCache.read(_choice), isNull);
    KFeaturedRowCache.debugReset();
  });
}
