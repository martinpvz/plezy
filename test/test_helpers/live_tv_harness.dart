import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/data/k_live_guide_controller.dart';
import 'package:plezy/kinora/livetv/live_clock.dart';
import 'package:plezy/kinora/livetv/live_tv_phone_view.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/tv/live/tv_live_view.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/live_tv_support.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/models/media_grab_operation.dart';
import 'package:plezy/models/media_subscription.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/livetv/live_tv_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import 'multi_server_fixtures.dart';
import 'prefs.dart';

/// Which layout of the one Live TV screen a test drives.
enum LiveView { phone, tablet, tv }

/// The fixed moment the harness runs at: 20:14:30, so the guide window opens
/// at 20:00 and ends at 02:00.
final DateTime kLiveTestNow = DateTime(2026, 3, 10, 20, 14, 30);

int epochOf(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Epoch seconds of [hour]:[minute] on the harness day ([dayOffset] days later).
int liveAt(int hour, int minute, {int dayOffset = 0}) =>
    epochOf(DateTime(kLiveTestNow.year, kLiveTestNow.month, kLiveTestNow.day + dayOffset, hour, minute));

/// A Live TV server that records every request the screen makes and answers
/// from data the test can change: channels, the programmes of any window, the
/// DVR. [channelGate] / [scheduleGate] hold the answers until completed.
class FakeLiveTvServer implements MediaServerClient {
  FakeLiveTvServer({String serverId = 'srv', this.withDvr = true, List<String>? channelKeys})
    : serverId = ServerId(serverId),
      channelKeys = channelKeys ?? ['c1', 'c2', 'c3', 'c4', 'c5', 'c6'] {
    liveTv = _FakeLiveTv(this);
  }

  @override
  final ServerId serverId;
  final bool withDvr;

  /// The channels the server lists, and the prefix of their titles.
  List<String> channelKeys;
  String channelPrefix = 'Canal';

  /// Every programme the server knows (any window is answered with these).
  List<LiveTvProgram> programs = [];

  /// How many times the channel list was asked.
  int channelCalls = 0;

  /// Every schedule request as `[from, to]` epoch seconds.
  final List<List<int>> windows = [];

  /// Scheduled-recording and recording-rule requests of the DVR.
  int dvrCalls = 0;

  Completer<void>? channelGate;
  Completer<void>? scheduleGate;
  bool failChannels = false;
  bool failSchedule = false;

  @override
  late final LiveTvSupport liveTv;

  @override
  String? get serverName => 'Server ${serverId.value}';

  @override
  MediaBackend get backend => MediaBackend.jellyfin;

  @override
  ServerCapabilities get capabilities => ServerCapabilities(liveTv: true, liveTvDvr: withDvr);

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) => 'http://fake.invalid${path ?? ''}';

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLiveTv implements LiveTvSupport {
  _FakeLiveTv(this.server);

  final FakeLiveTvServer server;

  @override
  LiveTvDvrSupport? get dvr => server.withDvr ? _FakeDvr(server) : null;

  @override
  String get favoriteStoreKey => 'store-${server.serverId.value}';

  @override
  FavoriteChannelPersistenceMode get favoritePersistenceMode => FavoriteChannelPersistenceMode.serverSlice;

  @override
  Future<String> buildFavoriteChannelSource({String? lineup}) async =>
      'server://${server.serverId.value}/${lineup ?? 'x'}';

  @override
  Future<List<LiveTvChannel>> fetchChannels({String? lineup}) async {
    server.channelCalls++;
    final gate = server.channelGate;
    if (gate != null) await gate.future;
    if (server.failChannels) throw Exception('channels down');
    return [
      for (var i = 0; i < server.channelKeys.length; i++)
        LiveTvChannel(
          key: server.channelKeys[i],
          identifier: server.channelKeys[i],
          title: '${server.channelPrefix} ${i + 1}',
          number: '${i + 1}',
          serverId: server.serverId.value,
        ),
    ];
  }

  @override
  Future<List<LiveTvProgram>> fetchSchedule({DateTime? from, DateTime? to}) async {
    server.windows.add([epochOf(from!), epochOf(to!)]);
    final gate = server.scheduleGate;
    // The answer is what the server knows when asked, like a real one's.
    final answer = List.of(server.programs);
    if (gate != null) await gate.future;
    if (server.failSchedule) throw Exception('schedule down');
    return answer;
  }

  @override
  Future<List<FavoriteChannel>> fetchFavoriteChannels({bool migrate = true, void Function()? checkCurrent}) async =>
      const [];

  @override
  Future<void> setFavoriteChannels(List<FavoriteChannel> channels, {void Function()? checkCurrent}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDvr implements LiveTvDvrSupport {
  _FakeDvr(this.server);

  final FakeLiveTvServer server;

  @override
  bool get supportsRuleProcessing => false;

  @override
  Future<List<MediaGrabOperation>> fetchScheduledRecordings() async {
    server.dvrCalls++;
    return const [];
  }

  @override
  Future<List<MediaSubscription>> fetchRecordingRules({bool includeGrabs = true, bool includeStorage = true}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Programmes for [keys]: each channel airs back-to-back shows of different
/// lengths from before 20:00 until after 02:00. With [art] they carry artwork.
List<LiveTvProgram> liveGuideData(List<String> keys, {bool art = false, String tag = '', bool unique = false}) {
  const names = [
    'Noticias de la noche',
    'La casa del lago',
    'Cumbres lejanas',
    'El último tren',
    'Cocina en casa',
    'Mundo salvaje',
    'Duelo de titanes',
    'Cine de barrio',
    'Madrugada musical',
    'Ciencia al día',
  ];
  const lengths = [30, 60, 90, 120, 45, 75];
  final out = <LiveTvProgram>[];
  for (var c = 0; c < keys.length; c++) {
    var begin = liveAt(18, 30) - (c % 3) * 15 * 60;
    var i = 0;
    while (begin < liveAt(3, 0, dayOffset: 1)) {
      final minutes = lengths[(c + i) % lengths.length];
      final movie = (c + i) % 3 == 0;
      final title = unique ? '$tag${keys[c]} P$i' : '$tag${names[(c * 3 + i) % names.length]}';
      out.add(
        LiveTvProgram(
          key: '${keys[c]}-$i',
          title: movie || unique ? title : 'Episodio ${i + 1}',
          grandparentTitle: movie || unique ? null : title,
          summary: 'Una historia para ver con calma, $title.',
          type: movie ? 'movie' : 'episode',
          year: 2019 + (c + i) % 6,
          beginsAt: begin,
          endsAt: begin + minutes * 60,
          channelIdentifier: keys[c],
          serverId: 'srv',
          thumb: art ? '/t/${(c * 7 + i) % 8}' : null,
          art: art ? '/a/${(c * 5 + i) % 8}' : null,
        ),
      );
      begin += minutes * 60;
      i++;
    }
  }
  return out;
}

/// Whoever the app says is the active profile.
class FakeActiveProfile extends ChangeNotifier implements ActiveProfileProvider {
  String? id = 'adult';

  @override
  String? get activeId => id;

  @override
  bool isBinding = false;

  void switchTo(String next) {
    id = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Live TV screen as the phone, the tablet or the TV shows it, over
/// [server], with the page's clock pinned to [now].
final class LiveTvRun {
  LiveTvRun._(this.tester, this.view, this.server, this.provider, this.profile, this.now);

  final WidgetTester tester;
  final LiveView view;
  final FakeLiveTvServer server;
  final MultiServerProvider provider;
  final FakeActiveProfile profile;

  /// The injected time of the page; move it and pump to let a tick see it.
  DateTime now;

  bool get isTv => view == LiveView.tv;

  /// The controller behind the page on screen, whichever layout it is.
  KLiveGuideController get guide => isTv
      ? tester.state<KLiveTvTvViewState>(find.byType(KLiveTvTvView)).guide
      : tester.state<KLiveTvPhoneViewState>(find.byType(KLiveTvPhoneView)).guide;

  /// Lets answers land (and, with [ticks], the page's own refresh tick run).
  Future<void> settle({int rounds = 6}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The server list of the provider changes (a server connected, a rebind
  /// settled) and the provider says so.
  void setLiveTvServers(List<LiveTvServerInfo> servers) {
    provider.debugSetLiveTvServersForTesting(servers);
    // ignore: invalid_use_of_protected_member
    provider.notifyListeners();
  }

  /// Moves the injected time to [to] and lets the 30 s tick see it.
  Future<void> advanceTo(DateTime to) async {
    now = to;
    await tester.pump(const Duration(seconds: 31));
    await settle();
  }

  static Future<LiveTvRun> start(
    WidgetTester tester,
    FakeLiveTvServer server,
    LiveView view, {
    DateTime? at,
    bool dpr2 = false,
    FakeActiveProfile? profile,
    bool serverListed = true,
  }) async {
    await initializeDateFormatting('en');
    debugKinoraTvLookOverride = null;
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
    debugKinoraPhoneDeviceOverride = null;
    TvDetectionService.debugReset();
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    if (view == LiveView.tv) {
      debugKinoraTvLookOverride = true;
      TvDetectionService.debugSetAppleTVOverride(true);
    } else {
      debugKinoraPhoneLayoutOverride = true;
      debugKinoraPhoneLookOverride = true;
      debugKinoraPhoneDeviceOverride = true;
    }
    addTearDown(() {
      debugLiveClockOverride = null;
      debugKinoraPhoneLayoutOverride = null;
      debugKinoraPhoneLookOverride = null;
      debugKinoraPhoneDeviceOverride = null;
      debugKinoraTvLookOverride = null;
      TvDetectionService.debugReset();
    });
    final size = switch (view) {
      LiveView.phone => const Size(412, 915),
      LiveView.tablet => const Size(1180, 820),
      LiveView.tv => const Size(1920, 1080),
    };
    final dpr = dpr2 && view != LiveView.tv ? 2.0 : 1.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = size * dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final servers = testMultiServer(clients: [server]);
    if (serverListed) {
      servers.provider.debugSetLiveTvServersForTesting([
        LiveTvServerInfo(serverId: server.serverId.value, dvrKey: 'dvr', lineup: 'lineup'),
      ]);
    }
    final activeProfile = profile ?? FakeActiveProfile();
    addTearDown(activeProfile.dispose);
    final run = LiveTvRun._(tester, view, server, servers.provider, activeProfile, at ?? kLiveTestNow);
    debugLiveClockOverride = () => run.now;
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<MultiServerProvider>.value(value: servers.provider),
              ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfile),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: monoTheme(MonoPalette.dark),
              home: const LiveTvScreen(),
            ),
          ),
        ),
      ),
    );
    await run.settle();
    return run;
  }
}
