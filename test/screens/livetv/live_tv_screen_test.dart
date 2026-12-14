import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/exceptions/media_server_exceptions.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/livetv/live_tv_phone_view.dart';
import 'package:plezy/kinora/livetv/live_widgets.dart' show KLiveHero, KLiveNowCard;
import 'package:plezy/kinora/livetv/phone_guide.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/live_tv_support.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/models/media_grab_operation.dart';
import 'package:plezy/models/media_subscription.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/livetv/guide_search_sheet.dart';
import 'package:plezy/screens/livetv/live_tv_screen.dart';
import 'package:plezy/screens/livetv/tabs/guide_tab.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/multi_server_fixtures.dart';
import '../../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('en'));

  setUp(() async {
    // Tablet-sized windows get the Kinora phone layout too; these tests pin Plezy's.
    debugKinoraPhoneLayoutOverride = false;
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.liveTvDefaultFavorites, true);
  });

  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('loaded empty favorites shows the favorites empty state and can restore all channels', (tester) async {
    final harness = await _pumpLiveTvScreen(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    expect(find.byIcon(Symbols.star_rounded), findsOneWidget);
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);

    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();

    expect(find.byType(GuideTab), findsNothing);
    expect(find.text(t.liveTv.noFavoriteChannels), findsOneWidget);
    expect(find.text(t.liveTv.showAllChannels), findsOneWidget);

    await tester.tap(find.text(t.liveTv.showAllChannels));
    await tester.pumpAndSettle();

    expect(find.text(t.liveTv.noFavoriteChannels), findsNothing);
    expect(find.byIcon(Symbols.star_outline_rounded), findsOneWidget);
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);
  });

  testWidgets('favorites matching no loaded channel show the favorites empty state', (tester) async {
    final harness = await _pumpLiveTvScreen(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    harness.liveTv.favorites.complete([FavoriteChannel(id: 'channel-gone', source: 'server://server-a/provider-a')]);
    await tester.pumpAndSettle();

    expect(find.byType(GuideTab), findsNothing);
    expect(find.text(t.liveTv.noFavoriteChannels), findsOneWidget);
    expect(find.text(t.liveTv.showAllChannels), findsOneWidget);
  });

  testWidgets('refresh keeps the favorites filter narrow while favorites reload', (tester) async {
    final harness = await _pumpLiveTvScreen(tester, channelKeys: const ['channel-a', 'channel-b']);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    final favorite = FavoriteChannel(id: 'channel-a', source: 'server://server-a/provider-a');
    harness.liveTv.favorites.complete([favorite]);
    await tester.pumpAndSettle();

    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);

    await tester.tap(find.byIcon(Symbols.refresh_rounded));
    await tester.pumpAndSettle();

    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);

    harness.liveTv.favorites.complete([favorite]);
    await tester.pumpAndSettle();

    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);
  });

  testWidgets('guide search covers all channels and selecting a non-favorite drops the favorites filter', (
    tester,
  ) async {
    final harness = await _pumpLiveTvScreen(tester, channelKeys: const ['channel-a', 'channel-b']);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    harness.liveTv.favorites.complete([FavoriteChannel(id: 'channel-a', source: 'server://server-a/provider-a')]);
    await tester.pumpAndSettle();
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);

    await tester.tap(find.byIcon(Symbols.search_rounded));
    await tester.pumpAndSettle();

    // The sheet searches the full lineup, not the favorites-filtered one.
    final sheet = find.byType(GuideSearchSheet);
    expect(find.descendant(of: sheet, matching: find.text('Unique Channel A')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Unique Channel channel-b')), findsOneWidget);

    await tester.tap(find.descendant(of: sheet, matching: find.text('Unique Channel channel-b')));
    await tester.pumpAndSettle();

    // The target row must exist to land on, so the filter is dropped and the
    // guide widens to the full lineup.
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a', 'channel-b']);
  });

  testWidgets('favorite read failure preserves raw Guide channels', (tester) async {
    final harness = await _pumpLiveTvScreen(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);

    harness.liveTv.favorites.completeError(StateError('favorite read failed'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Symbols.star_rounded), findsOneWidget);
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a']);
  });
  testWidgets('favorite failure keeps favorites loaded from healthy stores', (tester) async {
    final failedLiveTv = _FakeLiveTvSupport(serverId: 'server-a', storeKey: 'store-a');
    final healthyLiveTv = _FakeLiveTvSupport(serverId: 'server-b', storeKey: 'store-b');
    final failedClient = _FakeMediaServerClient(failedLiveTv, serverId: ServerId('server-a'));
    final healthyClient = _FakeMediaServerClient(healthyLiveTv, serverId: ServerId('server-b'));
    final manager = MultiServerManager()
      ..debugRegisterClientForTesting(failedClient)
      ..debugRegisterClientForTesting(healthyClient);
    final provider = testMultiServerProvider(manager);
    provider.debugSetLiveTvServersForTesting([
      LiveTvServerInfo(serverId: 'server-a', dvrKey: 'dvr-a', lineup: 'provider-a'),
      LiveTvServerInfo(serverId: 'server-b', dvrKey: 'dvr-b', lineup: 'provider-b'),
    ]);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      provider.dispose();
      manager.dispose();
    });
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: ChangeNotifierProvider<MultiServerProvider>.value(
            value: provider,
            child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const LiveTvScreen()),
          ),
        ),
      ),
    );
    failedLiveTv.favorites.completeError(StateError('favorite read failed'));
    healthyLiveTv.favorites.complete([FavoriteChannel(id: 'channel-server-b', source: 'server://server-b/provider-b')]);
    await tester.pumpAndSettle();

    final guide = tester.widget<GuideTab>(find.byType(GuideTab));
    final healthyChannel = guide.channels.singleWhere((channel) => channel.serverId == 'server-b');
    expect(guide.isFavoriteChannel!(healthyChannel), isTrue);
    expect(guide.channels.map((channel) => channel.serverId), ['server-b']);
  });

  testWidgets('favorite write failure keeps optimistic state, shows feedback, and leaves the queue usable', (
    tester,
  ) async {
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.liveTvDefaultFavorites, false);
    final harness = await _pumpLiveTvScreen(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });
    harness.liveTv.writeFailures.add(StateError('favorite write failed'));
    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Unique Channel A'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    var guide = tester.widget<GuideTab>(find.byType(GuideTab));
    expect(guide.isFavoriteChannel!(guide.channels.single), isTrue);
    expect(find.text(t.liveTv.favoritesUpdateFailed), findsOneWidget);
    expect(harness.liveTv.writes.map((write) => write.map((favorite) => favorite.id).toList()), [
      ['channel-a'],
    ]);

    await tester.longPress(find.text('Unique Channel A'));
    await tester.pumpAndSettle();

    guide = tester.widget<GuideTab>(find.byType(GuideTab));
    expect(guide.isFavoriteChannel!(guide.channels.single), isFalse);
    expect(harness.liveTv.writes.map((write) => write.map((favorite) => favorite.id).toList()), [
      ['channel-a'],
      <String>[],
    ]);
  });

  testWidgets('What\'s On is hidden when no Live TV server is Plex', (tester) async {
    final harness = await _pumpLiveTvScreen(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });
    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();

    expect(find.text(t.liveTv.guide), findsWidgets);
    expect(find.text(t.liveTv.whatsOn), findsNothing);
  });

  testWidgets('a refresh that fails on every server keeps the loaded channels', (tester) async {
    final harness = await _pumpLiveTvScreen(tester, channelKeys: const ['channel-a', 'channel-b']);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });
    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.liveTv.showAllChannels));
    await tester.pumpAndSettle();
    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a', 'channel-b']);

    harness.liveTv.channelsFailure = StateError('offline');
    await tester.tap(find.byIcon(Symbols.refresh_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(_guideChannels(tester).map((channel) => channel.key), ['channel-a', 'channel-b']);
    expect(find.text(t.errors.unableToLoad(context: t.liveTv.title)), findsOneWidget);
    expect(find.text(t.liveTv.noChannels), findsNothing);
  });

  testWidgets('a first load that fails on every server shows the error state', (tester) async {
    final harness = await _pumpLiveTvScreen(tester, channelsFailure: StateError('offline'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });

    expect(find.text(t.errors.unableToLoad(context: t.liveTv.title)), findsOneWidget);
    expect(find.text(t.liveTv.noChannels), findsNothing);
  });

  testWidgets('guide refresh reports a DVR reload failure instead of success', (tester) async {
    final dvr = _FakeLiveTvDvrSupport(reloadFailure: StateError('reload failed'));
    final harness = await _pumpLiveTvScreen(tester, dvr: dvr);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });
    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Symbols.refresh_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(dvr.reloadedDvrKeys, ['dvr-a']);
    expect(find.text(t.liveTv.guideReloadFailed), findsOneWidget);
    expect(find.text(t.liveTv.guideReloadRequested), findsNothing);
  });

  testWidgets('guide refresh names the admin requirement when the DVR rejects it with 403', (tester) async {
    final dvr = _FakeLiveTvDvrSupport(
      reloadFailure: MediaServerHttpException(type: MediaServerHttpErrorType.unknown, statusCode: 403),
    );
    final harness = await _pumpLiveTvScreen(tester, dvr: dvr);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    });
    harness.liveTv.favorites.complete(const []);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Symbols.refresh_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(t.liveTv.dvrAdminRequired), findsOneWidget);
    expect(find.text(t.liveTv.guideReloadRequested), findsNothing);
  });
  group('Kinora phone layout', () {
    void usePhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(390, 844);
      debugKinoraPhoneLayoutOverride = null; // phone-sized: the Kinora layout
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    List<LiveTvProgram> airingNow(List<String> channelKeys) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return [
        for (final key in channelKeys) ...[
          LiveTvProgram(
            title: 'Now on $key',
            type: 'movie',
            beginsAt: now - 600,
            endsAt: now + 1800,
            channelIdentifier: key,
            serverId: 'server-a',
          ),
          LiveTvProgram(
            title: 'Next on $key',
            beginsAt: now + 1800,
            endsAt: now + 5400,
            channelIdentifier: key,
            serverId: 'server-a',
          ),
        ],
      ];
    }

    testWidgets('portrait phone shows the single-page Live TV with hero, live cards and guide', (tester) async {
      usePhoneViewport(tester);
      final harness = await _pumpLiveTvScreen(
        tester,
        channelKeys: const ['channel-a', 'channel-b'],
        schedule: airingNow(const ['channel-a', 'channel-b']),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      });
      harness.liveTv.favorites.complete(const []);
      await tester.pumpAndSettle();

      expect(find.byType(KLiveTvPhoneView), findsOneWidget);
      expect(find.byType(TabBarView), findsNothing);
      // Favorites default on with none saved: the empty state offers all channels.
      expect(find.text(t.liveTv.noFavoriteChannels), findsOneWidget);
      await tester.tap(find.text(t.liveTv.showAllChannels));
      await tester.pumpAndSettle();
      expect(find.text(t.liveTv.live), findsWidgets);
      expect(find.text(t.liveTv.liveNow), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Next on channel-b'), 300, scrollable: _pageScrollable());
      expect(find.byType(KGuideChannelRow), findsNWidgets(2));
      expect(find.text('Next on channel-a'), findsOneWidget);

      // The guide scrolls horizontally (shared offset) and springs back.
      await tester.drag(find.byType(KGuideChannelRow).first, const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(KGuideChannelRow).first, const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final (name, size, scale) in [
      ('phone', const Size(412, 915), 1.0),
      ('tablet portrait', const Size(820, 1180), 1.25),
      ('tablet landscape', const Size(1280, 800), 1.25),
    ]) {
      testWidgets('live-now cards are phone-sized on a phone and scaled on a tablet ($name)', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        debugKinoraPhoneLayoutOverride = true;
        final harness = await _pumpLiveTvScreen(
          tester,
          channelKeys: const ['channel-a', 'channel-b'],
          schedule: airingNow(const ['channel-a', 'channel-b']),
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
        });
        harness.liveTv.favorites.complete(const []);
        await tester.pumpAndSettle();
        await tester.tap(find.text(t.liveTv.showAllChannels));
        await tester.pumpAndSettle();
        final card = tester.getSize(find.byType(KLiveNowCard).first);
        expect(card.width, closeTo(250 * scale, 0.5));
        expect(card.height, closeTo(172 * scale, 0.5));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('category chips filter the guide by what is airing', (tester) async {
      usePhoneViewport(tester);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final harness = await _pumpLiveTvScreen(
        tester,
        channelKeys: const ['channel-a', 'channel-b'],
        schedule: [
          LiveTvProgram(
            title: 'A film',
            type: 'movie',
            beginsAt: now - 60,
            endsAt: now + 3600,
            channelIdentifier: 'channel-a',
            serverId: 'server-a',
          ),
          LiveTvProgram(
            title: 'Pilot',
            grandparentTitle: 'A show',
            type: 'episode',
            beginsAt: now - 60,
            endsAt: now + 3600,
            channelIdentifier: 'channel-b',
            serverId: 'server-a',
          ),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      });
      harness.liveTv.favorites.complete(const []);
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.liveTv.showAllChannels));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(t.libraries.groupings.shows, skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.libraries.groupings.shows));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byType(KGuideChannelRow).first, 300, scrollable: _pageScrollable());
      expect(find.byType(KGuideChannelRow), findsOneWidget);
      expect(tester.widget<KGuideChannelRow>(find.byType(KGuideChannelRow)).channel.key, 'channel-b');
    });

    testWidgets('the hero moves to the next program when the current one ends', (tester) async {
      usePhoneViewport(tester);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final harness = await _pumpLiveTvScreen(
        tester,
        channelKeys: const ['channel-a'],
        schedule: [
          LiveTvProgram(
            title: 'Ends soon',
            type: 'movie',
            beginsAt: now - 600,
            endsAt: now + 2,
            channelIdentifier: 'channel-a',
            serverId: 'server-a',
          ),
          LiveTvProgram(
            title: 'Comes next',
            type: 'movie',
            beginsAt: now + 2,
            endsAt: now + 3600,
            channelIdentifier: 'channel-a',
            serverId: 'server-a',
          ),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        harness.dispose();
      });
      harness.liveTv.favorites.complete(const []);
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.liveTv.showAllChannels));
      await tester.pumpAndSettle();
      expect(tester.widget<KLiveHero>(find.byType(KLiveHero)).program.title, 'Ends soon');

      // The wall clock passes the boundary, then the page's periodic refresh ticks.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3200)));
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(tester.widget<KLiveHero>(find.byType(KLiveHero)).program.title, 'Comes next');
    });
  });
}

List<LiveTvChannel> _guideChannels(WidgetTester tester) => tester.widget<GuideTab>(find.byType(GuideTab)).channels;

Future<_LiveTvHarness> _pumpLiveTvScreen(
  WidgetTester tester, {
  List<String>? channelKeys,
  _FakeLiveTvDvrSupport? dvr,
  Object? channelsFailure,
  List<LiveTvProgram> schedule = const [],
}) async {
  final liveTv = _FakeLiveTvSupport(channelKeys: channelKeys, dvr: dvr)
    ..channelsFailure = channelsFailure
    ..schedule = schedule;
  final client = _FakeMediaServerClient(liveTv);
  final manager = MultiServerManager()..debugRegisterClientForTesting(client);
  final provider = testMultiServerProvider(manager);
  provider.debugSetLiveTvServersForTesting([
    LiveTvServerInfo(serverId: client.serverId.value, dvrKey: 'dvr-a', lineup: 'provider-a'),
  ]);
  final harness = _LiveTvHarness(manager: manager, provider: provider, liveTv: liveTv);

  await tester.pumpWidget(
    TranslationProvider(
      child: InputModeTracker(
        child: ChangeNotifierProvider<MultiServerProvider>.value(
          value: provider,
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const LiveTvScreen()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

class _LiveTvHarness {
  const _LiveTvHarness({required this.manager, required this.provider, required this.liveTv});

  final MultiServerManager manager;
  final MultiServerProvider provider;
  final _FakeLiveTvSupport liveTv;

  void dispose() {
    provider.dispose();
    manager.dispose();
  }
}

class _FakeMediaServerClient implements MediaServerClient {
  _FakeMediaServerClient(this.liveTv, {ServerId? serverId}) : serverId = serverId ?? ServerId('server-a');

  @override
  final LiveTvSupport liveTv;

  @override
  final ServerId serverId;

  @override
  String? get serverName => 'Server ${serverId.value}';

  @override
  MediaBackend get backend => MediaBackend.jellyfin;

  @override
  ServerCapabilities get capabilities => ServerCapabilities(liveTv: true, liveTvDvr: liveTv.dvr != null);

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLiveTvSupport implements LiveTvSupport {
  _FakeLiveTvSupport({this.serverId = 'server-a', this.storeKey = 'test-store', List<String>? channelKeys, this.dvr})
    : channelKeys = channelKeys ?? [serverId == 'server-a' ? 'channel-a' : 'channel-$serverId'];

  final String serverId;
  final String storeKey;
  final List<String> channelKeys;
  Object? channelsFailure;
  final List<Completer<List<FavoriteChannel>>> _favoriteRequests = [];
  int _servedFavoriteRequests = 0;

  Completer<List<FavoriteChannel>> get favorites {
    if (_favoriteRequests.length > _servedFavoriteRequests) {
      return _favoriteRequests[_servedFavoriteRequests];
    }
    if (_servedFavoriteRequests > 0 && !_favoriteRequests[_servedFavoriteRequests - 1].isCompleted) {
      return _favoriteRequests[_servedFavoriteRequests - 1];
    }
    final request = Completer<List<FavoriteChannel>>();
    _favoriteRequests.add(request);
    return request;
  }

  @override
  final LiveTvDvrSupport? dvr;

  @override
  String get favoriteStoreKey => storeKey;

  @override
  FavoriteChannelPersistenceMode get favoritePersistenceMode => FavoriteChannelPersistenceMode.serverSlice;

  @override
  Future<String> buildFavoriteChannelSource({String? lineup}) async => 'server://$serverId/${lineup ?? 'default'}';

  @override
  Future<List<LiveTvChannel>> fetchChannels({String? lineup}) async => [
    if (channelsFailure case final failure?) throw failure,
    for (final key in channelKeys)
      LiveTvChannel(
        key: key,
        title: key == 'channel-a' ? 'Unique Channel A' : 'Unique Channel $key',
        serverId: serverId,
      ),
  ];

  @override
  Future<List<LiveTvProgram>> fetchSchedule({DateTime? from, DateTime? to}) async => schedule;

  List<LiveTvProgram> schedule = const [];

  @override
  Future<List<FavoriteChannel>> fetchFavoriteChannels({bool migrate = true, void Function()? checkCurrent}) {
    if (_favoriteRequests.length == _servedFavoriteRequests) {
      _favoriteRequests.add(Completer<List<FavoriteChannel>>());
    }
    return _favoriteRequests[_servedFavoriteRequests++].future;
  }

  final List<Object> writeFailures = [];
  final List<List<FavoriteChannel>> writes = [];

  @override
  Future<void> setFavoriteChannels(List<FavoriteChannel> channels, {void Function()? checkCurrent}) async {
    checkCurrent?.call();
    writes.add(List.of(channels));
    if (writeFailures.isNotEmpty) throw writeFailures.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLiveTvDvrSupport implements LiveTvDvrSupport {
  _FakeLiveTvDvrSupport({this.reloadFailure});

  final Object? reloadFailure;
  final List<String> reloadedDvrKeys = [];

  @override
  bool get supportsRuleProcessing => false;

  @override
  Future<void> reloadGuide(String dvrId) async {
    reloadedDvrKeys.add(dvrId);
    if (reloadFailure != null) throw reloadFailure!;
  }

  // The Recordings tab is built alongside the guide once a DVR exists.
  @override
  Future<List<MediaGrabOperation>> fetchScheduledRecordings() async => const [];

  @override
  Future<List<MediaSubscription>> fetchRecordingRules({bool includeGrabs = true, bool includeStorage = true}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _pageScrollable() => find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
