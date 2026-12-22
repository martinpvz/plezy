import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/channels/channel_catalog.dart';
import 'package:plezy/kinora/channels/channel_logos.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/channels/channel_widgets.dart';
import 'package:plezy/kinora/data/k_channels_controller.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/profile/avatar_confirm_screen.dart';
import 'package:plezy/kinora/profile/avatar_picker_screen.dart';
import 'package:plezy/kinora/tv/browse/tv_downloads_page.dart';
import 'package:plezy/kinora/tv/browse/tv_explore_page.dart';
import 'package:plezy/kinora/tv/browse/tv_media_grid_page.dart';
import 'package:plezy/kinora/tv/home/tv_channels.dart';
import 'package:plezy/kinora/tv/home/tv_home.dart';
import 'package:plezy/kinora/tv/onboarding/tv_profile_edit.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/kinora/tv/tv_list.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/kinora/tv/tv_skeletons.dart';
import 'package:plezy/kinora/tv/tv_tokens.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/models/download_summary.dart';
import 'package:plezy/models/plex/plex_home_user.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/avatar_catalog.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar_store.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

List<MediaItem> _items(String prefix, int n) => [
  for (var i = 0; i < n; i++) testMediaItem(id: '$prefix$i', title: '$prefix $i', serverId: 's1', year: 2020 + i),
];

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

class _FakeChannelsRepo implements KChannelsRepository {
  _FakeChannelsRepo(this.list, this.shelves);

  final List<KChannelSummary> list;
  final Map<KChannelShelfKind, KChannelShelf> shelves;

  @override
  late final ValueNotifier<List<KChannelSummary>?> channels = ValueNotifier(list);

  @override
  final ValueNotifier<int> profileEpoch = ValueNotifier(0);

  @override
  Future<KChannelShelf> shelf(
    KChannelSummary summary,
    KChannelShelfKind kind,
    KChannelClientFor clientFor, {
    bool force = false,
  }) async => shelves[kind] ?? KChannelShelf.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeActiveProfileProvider extends ChangeNotifier implements ActiveProfileProvider {
  _FakeActiveProfileProvider(this.list);

  List<Profile> list;
  final List<(String, String?)> calls = [];

  @override
  List<Profile> get profiles => list;

  @override
  Map<String, Connection> get connectionsById => const {};

  @override
  Map<String, List<ProfileConnection>> get connectionsByProfile => const {};

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  Future<void> setAvatar(String profileId, String? avatarKey) async {
    calls.add((profileId, avatarKey));
    list = [for (final p in list) p.id == profileId ? p.copyWith(avatarKey: avatarKey) : p];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProfileConnectionRegistry implements ProfileConnectionRegistry {
  @override
  Stream<List<ProfileConnection>> watchForProfile(String profileId) => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConnectionRegistry implements ConnectionRegistry {
  @override
  Stream<List<Connection>> watchConnections() => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlexHomeService implements PlexHomeService {
  @override
  Stream<Map<String, List<PlexHomeUser>>> get stream => const Stream.empty();

  @override
  Map<String, List<PlexHomeUser>> get current => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAvatarStore extends ProfileAvatarStore {
  @override
  Future<List<String>> listCustom({required String profileId}) async => const [];
}

Profile _profile(String id, String name, {String? avatarKey}) =>
    Profile.local(id: id, displayName: name, avatarKey: avatarKey, createdAt: DateTime(2026, 1, 1));

void main() {
  setUpAll(KChannelLogos.preload);

  setUp(() async {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
    await SettingsService.getInstance();
    ProfileAvatarStore.debugSetDirectoryPath(null);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      backgroundColor: Colors.black,
      body: FlatGlassScope(child: KTvCanvas(child: child)),
    ),
  );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  group('KTvChannelPage', () {
    testWidgets('renders logo, title count, rows, handles D-pad Select and Back cleanly', (tester) async {
      tvScreen(tester);
      final channel = KChannelCatalog.channels.first;
      final summary = KChannelSummary(channel: channel, count: 14, legs: const [], art: const []);
      final repo = _FakeChannelsRepo(
        [summary],
        {KChannelShelfKind.recentlyAdded: KChannelShelf(items: _items('Ch', 4), more: false)},
      );
      final controller = KChannelPageController(summary: summary, repository: repo, clientFor: (_) => null);
      addTearDown(controller.dispose);
      final opened = <String>[];
      var backed = 0;

      await tester.pumpWidget(
        host(KTvChannelPage(controller: controller, onOpen: (item) => opened.add(item.id), onBack: () => backed++)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KChannelLogo), findsOneWidget);
      expect(find.text(t.kinoraChannels.titleCount(n: 14)), findsOneWidget);
      expect(find.text('Ch 0'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(find.byType(ImageFiltered, skipOffstage: false), findsNothing);

      // Initial focus landed on the first shelf item: Select opens it.
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['Ch0']);

      // Up from the first shelf hits Back button; Select pops.
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.select);
      expect(backed, 1);
    });
  });

  group('KTvMediaGridPage', () {
    testWidgets('renders header, facts, actions, 6-column grid with titles, and synopsis side panel', (tester) async {
      tvScreen(tester);
      final items = _items('Col', 8);
      var playCalls = 0;
      final opened = <String>[];
      var backed = 0;

      await tester.pumpWidget(
        host(
          KTvMediaGridPage(
            title: 'Trilogía Estelar',
            subtitle: '8 elementos · 2020–2027',
            facts: const [(label: 'Estudio', value: 'A24')],
            description: 'Una colección extensa sobre exploración espacial.',
            actions: [
              KTvHeaderAction(icon: Symbols.play_arrow_rounded, label: t.common.play, onSelect: () => playCalls++),
            ],
            itemCount: items.length,
            itemAt: (i) => items[i],
            clientFor: (_) => null,
            onOpenIndex: (_, item) => opened.add(item.id),
            onBack: () => backed++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trilogía Estelar'), findsOneWidget);
      expect(find.text('8 elementos · 2020–2027'), findsOneWidget);
      expect(find.text('Estudio: '), findsNothing); // rich text span check via rich text predicate
      expect(find.text('Col 0'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);

      // Starts on grid[0]: Select opens Col0.
      expect(_focusLabel(), 'ktv-grid[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['Col0']);

      // Down moves by 6 columns (grid[6]).
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'ktv-grid[6]');

      // Up twice reaches action chip; Select fires Play; Up reaches MÁS; Select opens side panel.
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-gridpage-chip-0');
      await press(tester, LogicalKeyboardKey.select);
      expect(playCalls, 1);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-gridpage-more');
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(KTvPanelScaffold), findsNothing);

      // Up to Back button and Select fires onBack.
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-gridpage-back');
      await press(tester, LogicalKeyboardKey.select);
      expect(backed, 1);
    });
  });

  group('KTvProfileEdit & TV avatar screens', () {
    testWidgets('KTvProfileEdit draws two-column TV layout and triggers Cambiar avatar', (tester) async {
      tvScreen(tester);
      final profile = _profile('p1', 'Elena');
      var changeAvatar = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ProfileConnectionRegistry>.value(value: _FakeProfileConnectionRegistry()),
            Provider<ConnectionRegistry>.value(value: _FakeConnectionRegistry()),
            Provider<PlexHomeService>.value(value: _FakePlexHomeService()),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: KTvProfileEdit(
              profile: profile,
              avatarUrl: null,
              onBack: () {},
              onRename: (_) async {},
              onChangeAvatar: () => changeAvatar++,
              onPinChanged: (_) {},
              onChangePin: () {},
              onAddServer: () {},
              onSetDefault: (_) {},
              onRemoveConnection: (_, _) {},
              onShowLink: () {},
              onDelete: () {},
              onSignOutPlex: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Elena'), findsWidgets);
      expect(find.text(t.profiles.edit.changeAvatar), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(_focusLabel(), 'ktv-profile-edit-avatar');
      await press(tester, LogicalKeyboardKey.select);
      expect(changeAvatar, 1);
    });

    testWidgets('AvatarPickerScreen on TV navigates tiles via D-pad and enables Save', (tester) async {
      tvScreen(tester);
      final owner = _profile('p1', 'Owner');
      final provider = _FakeActiveProfileProvider([owner]);

      await tester.pumpWidget(
        ChangeNotifierProvider<ActiveProfileProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: AvatarPickerScreen(profile: owner, store: _FakeAvatarStore()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KTvCanvas), findsOneWidget);
      expect(find.text(t.profiles.avatarPicker.title), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);

      // Initial focus sits on the first tile of the first catalog row; Select picks it.
      final firstSlug = KAvatarCatalog.rows.first.keys.first;
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('avatar-selected-ring')), findsOneWidget);
      expect(find.text('Owner · ${KAvatarCatalog.nameFor(firstSlug)}'), findsOneWidget);
    });

    testWidgets('AvatarConfirmScreen on TV autofocuses Apply, saves avatar, and pops true', (tester) async {
      tvScreen(tester);
      final owner = _profile('p1', 'Owner');
      final provider = _FakeActiveProfileProvider([owner]);
      Object? popped;

      await tester.pumpWidget(
        ChangeNotifierProvider<ActiveProfileProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => AvatarConfirmScreen(profile: owner, fromKey: null, toKey: 'kinora:zorro'),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(KTvCanvas), findsOneWidget);
      expect(find.text(t.profiles.avatarPicker.confirmTitle), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
      expect(_focusLabel(), 'ktv-avatar-confirm-apply');

      await press(tester, LogicalKeyboardKey.select);
      expect(provider.calls, [('p1', 'kinora:zorro')]);
      expect(popped, isTrue);
    });
  });

  group('KTvExplorePage', () {
    testWidgets('renders title, chips, poster captions, and navigates cleanly via D-pad', (tester) async {
      tvScreen(tester);
      var topBar = 0;
      var searched = 0;
      var refreshed = 0;
      final opened = <String>[];

      await tester.pumpWidget(
        host(
          KTvExplorePage(
            title: 'Trakt',
            hubs: [MediaHub(id: 'trend', title: 'Tendencias', type: 'movie', items: _items('Trend', 4), size: 4)],
            sources: const [(id: 'trakt', label: 'Trakt'), (id: 'mal', label: 'MyAnimeList')],
            activeSourceId: 'trakt',
            loading: false,
            clientFor: (_) => null,
            onOpenItem: (item) => opened.add(item.id),
            onSearch: () => searched++,
            onRefresh: () => refreshed++,
            onFocusTopBar: () => topBar++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trakt'), findsWidgets);
      expect(find.text('Tendencias'), findsOneWidget);
      expect(find.text('Trend 0'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);

      final state = tester.state<KTvExplorePageState>(find.byType(KTvExplorePage));
      expect(state.focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'ktv-explore-chip-0');

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(searched, 1);

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(refreshed, 1);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusLabel(), 'explore-trend[0]');
      await press(tester, LogicalKeyboardKey.select);
      expect(opened, ['Trend0']);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-explore-chip-0');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
    });
  });

  group('KTvDownloadsPage', () {
    testWidgets('switches Movies / TV Shows / Music / Manage tabs and shows manage menu', (tester) async {
      tvScreen(tester);
      final movies = _items('Mov', 2);
      final shows = _items('Show', 1);
      final albums = _items('Alb', 1);
      var resumedKey = '';
      var topBar = 0;

      await tester.pumpWidget(
        host(
          KTvDownloadsPage(
            movies: movies,
            shows: shows,
            musicAlbums: albums,
            downloads: {
              movies.first.globalKey: DownloadProgress(
                globalKey: movies.first.globalKey,
                status: DownloadStatus.paused,
                progress: 45,
              ),
            },
            metadata: {movies.first.globalKey: movies.first},
            localArtworkFor: (_) => null,
            onOpenItem: (_) {},
            onOpenAlbum: (_) {},
            onPause: (_) {},
            onResume: (k) => resumedKey = k,
            onRetry: (_) {},
            onDelete: (_) {},
            onSyncRules: () {},
            onFocusTopBar: () => topBar++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mov 0'), findsOneWidget);
      expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);

      final state = tester.state<KTvDownloadsPageState>(find.byType(KTvDownloadsPage));
      expect(state.focusInitial(), isTrue);
      await tester.pump();
      expect(_focusLabel(), 'ktv-downloads-chip-0');

      // Switch to TV Shows.
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Show 0'), findsOneWidget);

      // Switch to Music.
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Alb 0'), findsOneWidget);

      // Switch to Manage.
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(KTvListRow), findsOneWidget);
      // A paused download says so (not the verb), under the title, with its bar.
      expect(find.text(t.downloads.pausedTooltip), findsOneWidget);

      // Down enters manage row, Select opens menu, Select on Resume fires callback.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(t.common.resume), findsOneWidget);
      await press(tester, LogicalKeyboardKey.select);
      expect(resumedKey, movies.first.globalKey);

      // Up from Manage chip reaches topBar.
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusLabel(), 'ktv-downloads-chip-3');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(topBar, 1);
    });
  });

  group('KTvDownloadsPage progress', () {
    testWidgets('the state cell follows a one-second tick, not each progress event', (tester) async {
      tvScreen(tester);
      final movies = _items('Mov', 1);
      var minutes = 30;
      await tester.pumpWidget(
        host(
          KTvDownloadsPage(
            initialTab: KTvDownloadsTab.manage,
            movies: movies,
            shows: const [],
            musicAlbums: const [],
            downloads: {
              movies.first.globalKey: DownloadProgress(
                globalKey: movies.first.globalKey,
                status: DownloadStatus.downloading,
                progress: 10,
              ),
            },
            metadata: {movies.first.globalKey: movies.first},
            localArtworkFor: (_) => null,
            onOpenItem: (_) {},
            onOpenAlbum: (_) {},
            onPause: (_) {},
            onResume: (_) {},
            onRetry: (_) {},
            onDelete: (_) {},
            onSyncRules: () {},
            onFocusTopBar: () {},
            summaryOf: (g) => DownloadSummary(
              state: DownloadGroupState.downloading,
              itemsDone: 0,
              itemsTotal: 1,
              bytesOnDisk: 100,
              bytesTotal: 1000,
              fraction: 0.1,
              failedCount: 0,
              timeLeft: Duration(minutes: minutes),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: 30))), findsOneWidget);

      // The estimate drops, but nothing is read before the next tick.
      minutes = 20;
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: 30))), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text(t.tvHome.timeLeft(time: t.tvHome.minutes(minutes: 30))), findsNothing);

      // Leaving the page stops the timer (no pending timers at the end).
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the tick stops under a page on top, and delete names the whole row', (tester) async {
      tvScreen(tester);
      final movies = _items('Mov', 1);
      final navigator = GlobalKey<NavigatorState>();
      var reads = 0;
      DownloadGroup? deleted;
      final page = KTvDownloadsPage(
        initialTab: KTvDownloadsTab.manage,
        movies: movies,
        shows: const [],
        musicAlbums: const [],
        downloads: {
          movies.first.globalKey: DownloadProgress(
            globalKey: movies.first.globalKey,
            status: DownloadStatus.downloading,
            progress: 10,
          ),
        },
        metadata: {movies.first.globalKey: movies.first},
        localArtworkFor: (_) => null,
        onOpenItem: (_) {},
        onOpenAlbum: (_) {},
        onPause: (_) {},
        onResume: (_) {},
        onRetry: (_) {},
        onDelete: (group) => deleted = group,
        onSyncRules: () {},
        onFocusTopBar: () {},
        summaryOf: (g) {
          reads++;
          return const DownloadSummary(
            state: DownloadGroupState.downloading,
            itemsDone: 0,
            itemsTotal: 1,
            bytesOnDisk: 100,
            bytesTotal: 1000,
            fraction: 0.1,
            failedCount: 0,
          );
        },
      );
      await tester.pumpWidget(
        host(
          Navigator(
            key: navigator,
            onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (_, _, _) => page),
          ),
        ),
      );
      await tester.pump();
      reads = 0;
      await tester.pump(const Duration(seconds: 1));
      expect(reads, greaterThan(0));

      unawaited(
        navigator.currentState!.push(
          PageRouteBuilder<void>(pageBuilder: (_, _, _) => const ColoredBox(color: Colors.black)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      reads = 0;
      await tester.pump(const Duration(seconds: 3));
      expect(reads, 0);

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      expect(reads, greaterThan(0));

      final state = tester.state<KTvDownloadsPageState>(find.byType(KTvDownloadsPage));
      state.focusInitial();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      await tester.tap(find.text(t.downloads.deleteDownload));
      await tester.pump(const Duration(milliseconds: 400));
      expect(deleted?.key, movies.first.globalKey);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('review fixes', () {
    Future<void> pumpHome(WidgetTester tester, {bool loading = false, String? error, VoidCallback? onRetry}) async {
      tvScreen(tester);
      await tester.pumpWidget(
        host(
          KinoraTvHome(
            onDeck: const [],
            hubs: const [],
            // Like Discover: a host-owned row that can collapse to nothing.
            channelsBuilder: (context, _) => const SizedBox.shrink(),
            featuredBuilder: (context, _) => const SizedBox.shrink(),
            loading: loading,
            errorMessage: error,
            onRetry: onRetry,
            clientFor: (_) => null,
            onOpen: (_) {},
            onPlay: (_) {},
            onFocusTopBar: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('TV home shows its loading skeleton even with host-owned rows (channels/featured)', (tester) async {
      await pumpHome(tester, loading: true);
      expect(find.byType(KTvRowSkeleton), findsWidgets);
    });

    testWidgets('TV home shows the error and Retry even with host-owned rows (channels/featured)', (tester) async {
      var retried = 0;
      await pumpHome(tester, error: 'No se pudo cargar', onRetry: () => retried++);
      expect(find.text('No se pudo cargar'), findsOneWidget);
      expect(find.text(t.common.retry), findsOneWidget);
    });

    testWidgets('TV home with no content says so instead of a blank page (host-owned rows present)', (tester) async {
      await pumpHome(tester);
      expect(find.text(t.discover.noContentAvailable), findsOneWidget);
      expect(find.byType(KTvRowSkeleton), findsNothing);
    });

    testWidgets('KTvMediaGridPage puts focus back on the grid after Retry succeeds', (tester) async {
      tvScreen(tester);
      final items = _items('Col', 8);
      final state = ValueNotifier<({int count, bool loading, String? error})>((
        count: 0,
        loading: false,
        error: 'Boom',
      ));
      var retries = 0;
      await tester.pumpWidget(
        host(
          ValueListenableBuilder(
            valueListenable: state,
            builder: (context, s, _) => KTvMediaGridPage(
              title: 'Hub',
              itemCount: s.count,
              itemAt: (i) => items[i],
              clientFor: (_) => null,
              loading: s.loading,
              errorMessage: s.error,
              onRetry: () {
                retries++;
                state.value = (count: 0, loading: true, error: null);
              },
              onOpenIndex: (_, _) {},
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-gridpage-retry');

      await press(tester, LogicalKeyboardKey.select);
      expect(retries, 1);
      state.value = (count: items.length, loading: false, error: null);
      await tester.pumpAndSettle();
      expect(_focusLabel(), 'ktv-grid[0]');
    });

    testWidgets('KTvProfileEdit rename panel closes cleanly (controller outlives the exit transition)', (tester) async {
      tvScreen(tester);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ProfileConnectionRegistry>.value(value: _FakeProfileConnectionRegistry()),
            Provider<ConnectionRegistry>.value(value: _FakeConnectionRegistry()),
            Provider<PlexHomeService>.value(value: _FakePlexHomeService()),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: KTvProfileEdit(
              profile: _profile('p1', 'Elena'),
              avatarUrl: null,
              onBack: () {},
              onRename: (_) async {},
              onChangeAvatar: () {},
              onPinChanged: (_) {},
              onChangePin: () {},
              onAddServer: () {},
              onSetDefault: (_) {},
              onRemoveConnection: (_, _) {},
              onShowLink: () {},
              onDelete: () {},
              onSignOutPlex: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowRight);
      // Right enters the settings column on a real row, not on the bare scope.
      expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(KTvPanelScaffold), findsOneWidget);
      // Cancel mid-transition: the panel keeps building while it slides out.
      await press(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(KTvPanelScaffold), findsNothing);
    });
  });
}
