import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:plezy/kinora/detail/detail_trailer.dart';
import 'package:plezy/kinora/detail/theme_music_host.dart';
import 'package:plezy/media/theme_audio_source.dart';
import 'package:plezy/services/music/music_playback_service.dart';
import 'package:plezy/services/theme_music/theme_music_controller.dart';
import 'package:plezy/services/theme_music/theme_music_player.dart';

import '../test_helpers/prefs.dart';

class _Player implements ThemeMusicPlayer {
  final ValueNotifier<ThemeMusicPlayback> _playback = ValueNotifier(const ThemeMusicPlayback());
  bool playing = false;
  bool disposed = false;

  @override
  ValueListenable<ThemeMusicPlayback> get playback => _playback;
  @override
  Future<void> prepare() async {}
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}

class _Trailer extends KDetailTrailerController {
  bool visible = false;

  @override
  bool get videoVisible => visible;

  void show(bool value) {
    visible = value;
    notifyListeners();
  }
}

void main() {
  late List<_Player> players;
  late ThemeMusicController controller;
  late _Trailer trailer;

  ThemeMusicDemand demand(String key) => ThemeMusicDemand(
    key: key,
    resolve: () async => ThemeAudioSource(uri: Uri.parse('https://s/$key')),
  );

  Widget page(String key, {KDetailTrailerController? trailer, Widget? child}) =>
      ThemeMusicHost(controller: controller, demand: demand(key), trailer: trailer, child: child ?? const SizedBox());

  Future<void> settle(WidgetTester tester, [Duration d = const Duration(seconds: 3)]) async {
    await tester.pump(d);
    await tester.pump(d);
  }

  // Leaves no timer behind: the tree goes, the tune fades out.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  int playing() => players.where((p) => p.playing && !p.disposed).length;

  setUp(() {
    resetSharedPreferencesForTest();
    KDetailTrailerController.sessionMuted = true;
    trailer = _Trailer();
    players = [];
    controller = ThemeMusicController(
      playerFactory: (_) {
        final p = _Player();
        players.add(p);
        return p;
      },
    );
  });

  testWidgets('plays on the page, and stops when another route is pushed over it', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: page('show')));
    await settle(tester);
    expect(playing(), 1);

    navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(playing(), 0);
    expect(players.single.disposed, isTrue);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await settle(tester);
    // Uncovered again: it starts afresh.
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('stops when a route is pushed on a parent navigator over a nested page, and returns', (tester) async {
    final rootKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: rootKey,
        home: Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => page('show'))),
      ),
    );
    await settle(tester);
    expect(playing(), 1);

    rootKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(playing(), 0);
    expect(players.single.disposed, isTrue);

    rootKey.currentState!.pop();
    await tester.pumpAndSettle();
    await settle(tester);
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('a pushed season page takes over; never two playing', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: page('show')));
    await settle(tester);
    expect(playing(), 1);

    navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page('season')));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(playing(), lessThanOrEqualTo(1));
    }
    expect(playing(), 1);
    expect(players, hasLength(2));
    expect(players.first.disposed, isTrue);
    await finish(tester);
  });

  testWidgets('popping the page fades the tune out', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: const Scaffold()));
    navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page('show')));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(playing(), 1);

    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The page is leaving: the demand is already withdrawn (fading out).
    expect(controller.phase.value, ThemeMusicPhase.idle);
    await tester.pump(const Duration(seconds: 1));
    expect(playing(), 0);
    expect(players.single.disposed, isTrue);
    await finish(tester);
  });

  testWidgets('going to the background stops it at once; resuming starts it again', (tester) async {
    await tester.pumpWidget(MaterialApp(home: page('show')));
    await settle(tester);
    expect(playing(), 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(players.single.disposed, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await settle(tester);
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('an audible trailer silences the theme; a muted one does not', (tester) async {
    await tester.pumpWidget(MaterialApp(home: page('show', trailer: trailer)));
    await settle(tester);
    expect(playing(), 1);

    trailer.show(true); // muted trailer on screen: still plays
    await tester.pump();
    expect(playing(), 1);

    trailer.setMuted(false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(playing(), 0);

    trailer.setMuted(true);
    await tester.pump();
    await settle(tester);
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('the in-app music player silences the theme while it plays', (tester) async {
    final music = _Music();
    await tester.pumpWidget(
      ChangeNotifierProvider<MusicPlaybackService>.value(
        value: music,
        child: MaterialApp(home: page('show')),
      ),
    );
    await settle(tester);
    expect(playing(), 1);

    music.set(MusicPlaybackStatus.loading);
    await tester.pump(const Duration(seconds: 2));
    expect(playing(), 0);
    music.set(MusicPlaybackStatus.playing);
    await settle(tester);
    expect(playing(), 0);

    music.set(MusicPlaybackStatus.paused);
    await settle(tester);
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('a back gesture that is cancelled brings the theme back', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: const SizedBox()));
    final route = _DrivenRoute(builder: (_) => page('show'));
    navigatorKey.currentState!.push(route);
    await tester.pumpAndSettle();
    await settle(tester);
    expect(playing(), 1);

    // The user starts dragging the page away, then lets it snap back.
    unawaited(route.drive.reverse());
    await tester.pump(const Duration(milliseconds: 100));
    unawaited(route.drive.forward());
    await tester.pumpAndSettle();
    await settle(tester);
    expect(playing(), 1);
    await finish(tester);
  });

  testWidgets('a null demand (movie, offline, loading) plays nothing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ThemeMusicHost(controller: controller, demand: null, child: const SizedBox()),
      ),
    );
    await settle(tester);
    expect(players, isEmpty);
  });

  testWidgets('disposing the page stops the tune', (tester) async {
    await tester.pumpWidget(MaterialApp(home: page('show')));
    await settle(tester);
    expect(playing(), 1);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
    expect(playing(), 0);
  });
}

class _Music extends ChangeNotifier implements MusicPlaybackService {
  MusicPlaybackStatus _status = MusicPlaybackStatus.idle;

  @override
  MusicPlaybackStatus get status => _status;

  void set(MusicPlaybackStatus value) {
    _status = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A page route whose transition the test drives by hand, as a back gesture
/// does.
class _DrivenRoute extends MaterialPageRoute<void> {
  _DrivenRoute({required super.builder});

  AnimationController get drive => controller!;
}
