import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/theme_audio_source.dart';
import 'package:plezy/services/theme_music/theme_music_controller.dart';
import 'package:plezy/services/theme_music/theme_music_player.dart';

class _FakePlayer implements ThemeMusicPlayer {
  _FakePlayer(this.source, this.registry);

  final ThemeAudioSource source;
  final List<_FakePlayer> registry;
  final ValueNotifier<ThemeMusicPlayback> _playback = ValueNotifier(const ThemeMusicPlayback());
  double volume = -1;
  bool playing = false;
  bool disposed = false;

  @override
  ValueListenable<ThemeMusicPlayback> get playback => _playback;

  @override
  Future<void> prepare() async {}

  @override
  Future<void> play() async => playing = true;

  @override
  Future<void> setVolume(double v) async => volume = v;

  void finish() => _playback.value = const ThemeMusicPlayback(ended: true);

  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}

ThemeAudioSource _source(String name) => ThemeAudioSource(uri: Uri.parse('https://s/$name'));

void main() {
  late List<_FakePlayer> players;
  late int resolves;
  late ThemeMusicController controller;

  ThemeMusicDemand demand(String key, {ThemeAudioSource? source, bool none = false}) => ThemeMusicDemand(
    key: key,
    resolve: () async {
      resolves++;
      return none ? null : source ?? _source(key);
    },
  );

  setUp(() {
    players = [];
    resolves = 0;
    controller = ThemeMusicController(
      playerFactory: (source) {
        final p = _FakePlayer(source, players);
        players.add(p);
        return p;
      },
    );
  });

  int alive() => players.where((p) => !p.disposed).length;

  test('nothing exists before the delay; then it resolves, fades in to 35% and plays', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      expect(controller.phase.value, ThemeMusicPhase.armed);
      async.elapse(const Duration(milliseconds: 700));
      expect(resolves, 0);
      expect(players, isEmpty);

      async.elapse(const Duration(milliseconds: 150));
      async.flushMicrotasks();
      expect(resolves, 1);
      expect(players, hasLength(1));
      expect(players.single.playing, isTrue);
      expect(controller.phase.value, ThemeMusicPhase.fadingIn);
      async.elapse(const Duration(milliseconds: 700));
      expect(players.single.volume, inInclusiveRange(0.1, 0.25));

      async.elapse(const Duration(milliseconds: 1000));
      expect(controller.phase.value, ThemeMusicPhase.playing);
      expect(players.single.volume, closeTo(0.35, 1e-9));
    });
  });

  test('no theme on the server: no player is ever created, and it is not asked again', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a', none: true));
      async.elapse(const Duration(seconds: 2));
      expect(players, isEmpty);
      expect(controller.phase.value, ThemeMusicPhase.idle);
      controller.setDemand(owner, demand('a', none: true));
      async.elapse(const Duration(seconds: 2));
      expect(resolves, 1);
    });
  });

  test('plays once: ending disposes the player and does not restart', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      players.single.finish();
      async.flushMicrotasks();
      expect(players.single.disposed, isTrue);
      expect(controller.phase.value, ThemeMusicPhase.idle);
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(1));
    });
  });

  test('withdrawing the demand (route pushed, popped) fades out over 0.6 s and disposes', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      final player = players.single;
      controller.setDemand(owner, null);
      expect(controller.phase.value, ThemeMusicPhase.idle);
      async.elapse(const Duration(milliseconds: 300));
      expect(player.disposed, isFalse);
      expect(player.volume, lessThan(0.35));
      async.elapse(const Duration(milliseconds: 400));
      expect(player.disposed, isTrue);
      expect(player.volume, 0);
    });
  });

  test('an immediate withdrawal (app to background) stops at once', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      controller.setDemand(owner, null, immediate: true);
      expect(players.single.disposed, isTrue);
    });
  });

  test('leaving while the player is still opening disposes it at once (no fade on a silent player)', () {
    fakeAsync((async) {
      final opening = Completer<void>();
      final volumes = <double>[];
      var disposed = false;
      final slow = ThemeMusicController(
        playerFactory: (source) => _OpeningPlayer(opening.future, volumes, () => disposed = true),
      );
      final owner = Object();
      slow.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 1));
      expect(slow.phase.value, ThemeMusicPhase.preparing);
      slow.setDemand(owner, null);
      async.flushMicrotasks();
      expect(disposed, isTrue);
      expect(slow.livePlayers, 0);
      async.elapse(const Duration(seconds: 1));
      // No fade ticks were sent to the half-open player.
      expect(volumes, isEmpty);
      opening.complete();
      async.flushMicrotasks();
      expect(volumes, isEmpty);
    });
  });

  test('leaving before the delay ends creates nothing', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(milliseconds: 400));
      controller.setDemand(owner, null);
      async.elapse(const Duration(seconds: 3));
      expect(resolves, 0);
      expect(players, isEmpty);
    });
  });

  test('leaving while the server is answering drops the answer', () {
    fakeAsync((async) {
      final owner = Object();
      final answer = Completer<ThemeAudioSource?>();
      controller.setDemand(owner, ThemeMusicDemand(key: 'a', resolve: () => answer.future));
      async.elapse(const Duration(milliseconds: 900));
      expect(controller.phase.value, ThemeMusicPhase.resolving);
      controller.setDemand(owner, null);
      answer.complete(_source('a'));
      async.elapse(const Duration(seconds: 2));
      expect(players, isEmpty);
    });
  });

  test('a video starting fades it out and keeps it off until the video stops', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      controller.noteVideoStarted();
      async.elapse(const Duration(seconds: 1));
      expect(players.single.disposed, isTrue);
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(1));

      controller.noteVideoStopped();
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(2));
      expect(players.last.playing, isTrue);
    });
  });

  test('turning the setting off stops it and never fetches; on again starts it', () {
    fakeAsync((async) {
      final owner = Object();
      controller.enabled = false;
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      expect(resolves, 0);
      expect(players, isEmpty);

      controller.enabled = true;
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(1));
      controller.enabled = false;
      async.elapse(const Duration(seconds: 1));
      expect(players.single.disposed, isTrue);
    });
  });

  test('never two themes at once: a second page takes over from the first', () {
    fakeAsync((async) {
      final show = Object();
      final season = Object();
      controller.setDemand(show, demand('show'));
      async.elapse(const Duration(seconds: 3));
      expect(alive(), 1);

      // The season page asks before the show page has withdrawn.
      controller.setDemand(season, demand('season'));
      expect(controller.livePlayers, 1); // the show's tune, fading out
      controller.setDemand(show, null); // not the owner any more: no effect
      var maxAlive = alive();
      for (var i = 0; i < 60; i++) {
        async.elapse(const Duration(milliseconds: 50));
        if (alive() > maxAlive) maxAlive = alive();
        final playing = players.where((p) => p.playing && !p.disposed).length;
        expect(playing, lessThanOrEqualTo(1));
      }
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(2));
      expect(players.first.disposed, isTrue);
      expect(players.last.source.uri.path, '/season');
      expect(alive(), 1);
      expect(controller.livePlayers, 1);
    });
  });

  test('the same demand again changes nothing', () {
    fakeAsync((async) {
      final owner = Object();
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      controller.setDemand(owner, demand('a'));
      async.elapse(const Duration(seconds: 3));
      expect(players, hasLength(1));
      expect(resolves, 1);
    });
  });

  test('a player that cannot be opened ends quietly', () {
    fakeAsync((async) {
      final failing = ThemeMusicController(playerFactory: (_) => throw StateError('no audio'));
      failing.setDemand(Object(), demand('a'));
      async.elapse(const Duration(seconds: 3));
      expect(failing.phase.value, ThemeMusicPhase.idle);
      expect(failing.livePlayers, 0);
    });
  });
}

class _OpeningPlayer implements ThemeMusicPlayer {
  _OpeningPlayer(this.opening, this.volumes, this.onDispose);

  final Future<void> opening;
  final List<double> volumes;
  final VoidCallback onDispose;
  final ValueNotifier<ThemeMusicPlayback> _playback = ValueNotifier(const ThemeMusicPlayback());

  @override
  ValueListenable<ThemeMusicPlayback> get playback => _playback;

  @override
  Future<void> prepare() => opening;

  @override
  Future<void> play() async {}

  @override
  Future<void> setVolume(double v) async => volumes.add(v);

  @override
  Future<void> dispose() async => onDispose();
}
