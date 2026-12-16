import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/kinora/detail/detail_controls.dart';
import 'package:plezy/kinora/detail/detail_trailer.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

const _videoKey = Key('trailer-video');
const _imageKey = Key('hero-backdrop');
const _heroHeight = 400.0;
const _delay = Duration(milliseconds: 1000);

/// Long enough at rest for a player dropped by a close or a drag to be freed.
const _quiet = Duration(milliseconds: 400);

class _FakePlayer implements KTrailerPlayer {
  _FakePlayer(this.source, {this.prepareError, this.holdPrepare = false});

  final KTrailerSource source;
  final Object? prepareError;
  final bool holdPrepare;
  final Completer<void> prepareGate = Completer<void>();
  final ValueNotifier<KTrailerPlayback> state = ValueNotifier(const KTrailerPlayback());
  final List<String> calls = [];
  bool disposed = false;

  @override
  ValueListenable<KTrailerPlayback> get playback => state;

  @override
  Future<void> prepare() async {
    calls.add('prepare');
    if (holdPrepare) await prepareGate.future;
    if (prepareError != null) throw prepareError!;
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
  Future<void> seekTo(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    _set(position: position);
  }

  @override
  Widget buildView() => const ColoredBox(key: _videoKey, color: Colors.red);

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
  }

  void _set({Duration? position, bool? playing, bool ended = false, bool failed = false}) {
    final v = state.value;
    state.value = KTrailerPlayback(
      size: v.size,
      position: position ?? v.position,
      playing: playing ?? v.playing,
      ended: ended,
      failed: failed,
    );
  }

  /// The decoder delivered frames up to [position].
  void advance(Duration position) => _set(position: position);
  void end() => _set(ended: true, playing: false);
  void fail() => _set(failed: true);
}

class _Harness {
  final KDetailTrailerController controller = KDetailTrailerController();
  final ScrollController scroll = ScrollController();
  final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
  final ValueNotifier<bool> ready = ValueNotifier<bool>(false);
  final List<_FakePlayer> players = [];
  int resolves = 0;
  KTrailerSource? source = KTrailerSource(uri: Uri.parse('https://server.test/trailer.mp4'));
  Object? prepareError;
  bool holdPrepare = false;

  /// Called as the page asks for a player, before it exists.
  VoidCallback? onCreate;

  final inner = GlobalKey<NavigatorState>();

  _FakePlayer get player => players.last;

  Widget _page() => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: _heroHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(key: _imageKey, color: Colors.teal),
                    ValueListenableBuilder<bool>(
                      valueListenable: ready,
                      builder: (context, ready, _) => KDetailHeroTrailer(
                        controller: controller,
                        ready: ready,
                        resolve: () async {
                          resolves++;
                          return source;
                        },
                        playerFactory: (source) {
                          onCreate?.call();
                          final player = _FakePlayer(source, prepareError: prepareError, holdPrepare: holdPrepare);
                          players.add(player);
                          return player;
                        },
                        scrollController: scroll,
                        heroHeight: _heroHeight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 3000)),
          ],
        ),
        Positioned(
          top: 0,
          right: 0,
          child: KDetailTrailerMuteButton(controller: controller, muteTooltip: 'Mute', unmuteTooltip: 'Unmute'),
        ),
      ],
    ),
  );

  /// The detail page pushed over a first route, as in the app.
  Future<void> pump(WidgetTester tester, {bool kinoraRoute = false, bool nested = false}) async {
    // [nested]: the page lives in a content navigator below the app one (the
    // desktop shell), so what covers it is pushed on [navigator], the root.
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: nested
            ? Navigator(
                key: inner,
                onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('home'))),
              )
            : const Scaffold(body: Text('home')),
      ),
    );
    final Route<void> route = kinoraRoute
        ? KDetailRoute<void>(builder: (_) => _page())
        : MaterialPageRoute<void>(builder: (_) => _page());
    unawaited((nested ? inner : navigator).currentState!.push(route));
    await tester.pumpAndSettle();
  }

  /// Lands the page, waits out the idle delay and lets the player open.
  Future<void> start(WidgetTester tester) async {
    ready.value = true;
    await tester.pump();
    await tester.pump(_delay);
    await tester.pump();
  }

  /// [start], then enough playback for the video to be shown and faded in.
  Future<void> show(WidgetTester tester) async {
    await start(tester);
    player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  void dispose() {
    scroll.dispose();
    ready.dispose();
    controller.dispose();
  }
}

Finder get _video => find.byKey(_videoKey);
Finder get _fadeOverVideo => find.ancestor(
  of: _video,
  matching: find.descendant(of: find.byType(KDetailHeroTrailer), matching: find.byType(FadeTransition)),
);

void main() {
  late _Harness h;

  setUp(() {
    KDetailTrailerController.sessionMuted = true;
    OverlaySheetController.openSheetCount.value = 0;
    h = _Harness();
  });

  tearDown(() {
    h.dispose();
    OverlaySheetController.openSheetCount.value = 0;
  });

  testWidgets('nothing exists before the page has landed and then sat idle', (tester) async {
    await h.pump(tester);

    // Not landed: however long it takes, nothing is asked for.
    await tester.pump(const Duration(seconds: 10));
    expect(h.resolves, 0);
    expect(h.players, isEmpty);

    h.ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(h.resolves, 0, reason: 'still inside the idle delay');
    expect(h.players, isEmpty);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(h.resolves, 1);
    expect(h.players, hasLength(1));
    // Prepared hidden and silent.
    expect(h.player.calls, containsAllInOrder(['prepare', 'volume:0.0', 'play']));
    expect(_video, findsNothing);
    expect(find.byKey(_imageKey), findsOneWidget);
  });

  testWidgets('scrolling during the idle delay puts the start off', (tester) async {
    await h.pump(tester);
    h.ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    h.scroll.jumpTo(40);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(h.resolves, 0, reason: 'the delay counts from the last scroll');

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(h.resolves, 1);
  });

  testWidgets('the cross-fade starts only once the video has played a frame, and runs once', (tester) async {
    await h.pump(tester);
    await h.start(tester);

    // Opened and told to play, but nothing drawn yet.
    expect(h.player.state.value.playing, isTrue);
    expect(_video, findsNothing);
    expect(h.controller.videoVisible, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(_video, findsNothing);

    h.player.advance(const Duration(milliseconds: 60));
    await tester.pump();
    expect(_video, findsNothing, reason: 'not enough playback to prove a frame');

    h.player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_video, findsOneWidget);
    expect(_fadeOverVideo, findsOneWidget);
    expect(tester.widget<FadeTransition>(_fadeOverVideo).opacity.value, 0);
    expect(h.controller.videoVisible, isTrue);
    // The backdrop stays underneath the whole time.
    expect(find.byKey(_imageKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 250));
    final mid = tester.widget<FadeTransition>(_fadeOverVideo).opacity.value;
    expect(mid, inExclusiveRange(0, 1));

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    // Fully shown: no opacity layer is left over the texture.
    expect(_video, findsOneWidget);
    expect(_fadeOverVideo, findsNothing);
    expect(find.ancestor(of: _video, matching: find.byType(RepaintBoundary)), findsWidgets);

    // The video covers the hero exactly.
    expect(tester.getSize(find.byType(KDetailHeroTrailer)), const Size(800, _heroHeight));
    final fitted = tester.widget<FittedBox>(find.ancestor(of: _video, matching: find.byType(FittedBox)));
    expect(fitted.fit, BoxFit.cover);
  });

  testWidgets('a trailer that cannot be found leaves the backdrop and is not asked for again', (tester) async {
    h.source = null;
    await h.pump(tester);
    await h.start(tester);
    expect(h.resolves, 1);
    expect(h.players, isEmpty);
    await tester.pump(const Duration(seconds: 30));
    expect(h.resolves, 1);
    expect(_video, findsNothing);
    expect(find.byKey(_imageKey), findsOneWidget);
  });

  testWidgets('a player that fails to open is dropped silently', (tester) async {
    h.prepareError = StateError('no decoder');
    await h.pump(tester);
    await h.start(tester);
    expect(h.players, hasLength(1));
    expect(h.player.disposed, isTrue);
    expect(_video, findsNothing);
    expect(h.controller.videoVisible, isFalse);
    await tester.pump(const Duration(seconds: 30));
    expect(h.players, hasLength(1), reason: 'no retry');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a player that never draws a frame times out', (tester) async {
    await h.pump(tester);
    await h.start(tester);
    expect(h.player.disposed, isFalse);
    await tester.pump(KDetailHeroTrailer.defaultPrepareTimeout);
    await tester.pump();
    expect(h.player.disposed, isTrue);
    expect(_video, findsNothing);
  });

  testWidgets('an error during playback goes back to the backdrop', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(_video, findsOneWidget);
    h.player.fail();
    await tester.pump();
    expect(_video, findsNothing);
    expect(h.player.disposed, isTrue);
    expect(h.controller.videoVisible, isFalse);
  });

  testWidgets('the mute button appears with the video and toggles the sound for the session', (tester) async {
    await h.pump(tester);
    expect(find.byType(KGlassIconButton), findsNothing);
    await h.start(tester);
    expect(find.byType(KGlassIconButton), findsNothing, reason: 'not before the video is on screen');

    h.player.advance(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(KGlassIconButton), findsOneWidget);
    expect(tester.getSize(find.byType(KGlassIconButton)), const Size(42, 42));
    expect(tester.widget<AppIcon>(find.byType(AppIcon)).icon, Symbols.volume_off_rounded);

    await tester.tap(find.byType(KGlassIconButton));
    await tester.pump();
    expect(h.player.calls.last, 'volume:1.0');
    expect(h.controller.muted, isFalse);
    expect(tester.widget<AppIcon>(find.byType(AppIcon)).icon, Symbols.volume_up_rounded);
    await tester.pump(const Duration(milliseconds: 500));

    // The next page's trailer starts with the sound as the user left it.
    final next = KDetailTrailerController();
    addTearDown(next.dispose);
    expect(next.muted, isFalse);

    await tester.tap(find.byType(KGlassIconButton));
    await tester.pump();
    expect(h.player.calls.last, 'volume:0.0');
    expect(KDetailTrailerController.sessionMuted, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('scrolling the hero away pauses; coming back resumes', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    h.player.calls.clear();

    h.scroll.jumpTo(_heroHeight);
    await tester.pump();
    expect(h.player.calls, ['pause']);
    expect(h.player.disposed, isFalse);

    h.scroll.jumpTo(0);
    await tester.pump();
    expect(h.player.calls, ['pause', 'play']);
  });

  testWidgets('a sheet over the page pauses the trailer', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    h.player.calls.clear();
    OverlaySheetController.openSheetCount.value = 1;
    expect(h.player.calls, ['pause']);
    OverlaySheetController.openSheetCount.value = 0;
    expect(h.player.calls, ['pause', 'play']);
  });

  testWidgets('another route covering the page releases the player; uncovering resumes where it was', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    h.player.advance(const Duration(seconds: 12));
    final first = h.player;

    unawaited(
      h.navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('player')))),
    );
    await tester.pump();
    expect(first.disposed, isTrue);
    expect(h.controller.videoVisible, isFalse);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(h.players, hasLength(1), reason: 'nothing starts while covered');

    h.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_video, findsNothing, reason: 'the backdrop is what comes back');
    await tester.pump(_delay);
    await tester.pump();
    expect(h.players, hasLength(2));
    expect(h.player.calls, containsAllInOrder(['prepare', 'volume:0.0', 'seek:12000', 'play']));
  });

  testWidgets('a route pushed on the ROOT navigator over a nested page releases the player', (tester) async {
    await h.pump(tester, nested: true);
    await h.show(tester);
    h.player.advance(const Duration(seconds: 12));
    final first = h.player;

    unawaited(
      h.navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('player')))),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(first.disposed, isTrue);
    expect(h.controller.videoVisible, isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(h.players, hasLength(1), reason: 'nothing starts while covered');

    h.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(_delay);
    await tester.pump();
    expect(h.players, hasLength(2));
    expect(h.player.calls, containsAllInOrder(['prepare', 'volume:0.0', 'seek:12000', 'play']));
  });

  testWidgets('going to the background releases the player', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    final first = h.player;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(first.calls.last, 'pause');
    expect(first.disposed, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(first.disposed, isTrue);
    expect(h.controller.videoVisible, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    // Back in the foreground the page shows its backdrop.
    expect(_video, findsNothing);
    await tester.pump(_delay);
    await tester.pump();
    expect(h.players, hasLength(2));
  });

  testWidgets('the backdrop is what the page shows from the first frame of a close', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(_video, findsOneWidget);

    h.navigator.currentState!.pop();
    // The very next frame: no video in the leaving page.
    await tester.pump();
    expect(_video, findsNothing);
    expect(find.byKey(_imageKey), findsOneWidget);
    // Silenced, but the decoder is not freed in a frame of the flight.
    expect(h.player.calls.last, 'pause');
    expect(h.player.disposed, isFalse);
    await tester.pumpAndSettle();
    expect(h.player.disposed, isFalse, reason: 'not while the page was still moving');
    await tester.pump(_quiet);
    expect(h.player.disposed, isTrue);
    expect(h.players, hasLength(1));
  });

  testWidgets('a drag-to-dismiss drops the video at once and a cancelled drag starts over', (tester) async {
    await h.pump(tester);
    await h.show(tester);

    h.navigator.currentState!.didStartUserGesture();
    await tester.pump();
    expect(_video, findsNothing);
    expect(h.player.calls.last, 'pause');
    expect(h.player.disposed, isFalse, reason: 'not in the first frame under the finger');
    await tester.pump(const Duration(seconds: 3));
    expect(h.player.disposed, isTrue);
    expect(h.players, hasLength(1), reason: 'nothing starts under the finger');

    h.navigator.currentState!.didStopUserGesture();
    await tester.pump();
    await tester.pump(_delay);
    await tester.pump();
    expect(h.players, hasLength(2));
  });

  testWidgets('the Kinora detail route: a drag shows the backdrop from its first frame, and so does a pop', (
    tester,
  ) async {
    await h.pump(tester, kinoraRoute: true);
    await h.show(tester);
    expect(_video, findsOneWidget);

    // A drag to the right that is let go early springs back.
    final gesture = await tester.startGesture(const Offset(200, 200));
    final navigator = h.navigator.currentState!;
    var draggedFrames = 0;
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(20, 2));
      await tester.pump(const Duration(milliseconds: 16));
      if (navigator.userGestureInProgress) {
        draggedFrames++;
        // Every frame of the drag, the first included.
        expect(_video, findsNothing);
      }
    }
    expect(draggedFrames, greaterThan(2));
    expect(_video, findsNothing, reason: 'the dragged page is drawn from a snapshot: never of a live video');
    expect(h.player.disposed, isFalse, reason: 'no decoder is freed while the page follows the finger');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(h.players, hasLength(1));
    final dragged = h.player;

    await tester.pump(_delay);
    await tester.pump();
    expect(dragged.disposed, isTrue, reason: 'freed once the page was back at rest');
    expect(h.players, hasLength(2));
    h.player.advance(h.player.state.value.position + const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_video, findsOneWidget);

    h.navigator.currentState!.pop();
    await tester.pump();
    expect(_video, findsNothing);
    expect(h.player.disposed, isFalse);
    await tester.pumpAndSettle();
    await tester.pump(_quiet);
    expect(h.player.disposed, isTrue);
    expect(h.players, hasLength(2));
  });

  testWidgets('a gate that changes while the player is opening is applied once it has opened', (tester) async {
    h.holdPrepare = true;
    await h.pump(tester);
    await h.start(tester);
    final player = h.player;

    // Scrolled away and back before the stream opened.
    h.scroll.jumpTo(_heroHeight);
    await tester.pump();
    h.scroll.jumpTo(0);
    await tester.pump();
    expect(player.calls, ['prepare']);

    player.prepareGate.complete();
    await tester.pump();
    await tester.pump();
    expect(player.calls, ['prepare', 'volume:0.0', 'play']);
  });

  testWidgets('closing while the player is still opening never shows it', (tester) async {
    h.holdPrepare = true;
    await h.pump(tester);
    await h.start(tester);
    final player = h.player;
    expect(player.calls, ['prepare']);

    h.navigator.currentState!.pop();
    await tester.pump();
    player.prepareGate.complete();
    await tester.pumpAndSettle();
    await tester.pump(_quiet);
    expect(player.disposed, isTrue);
    expect(player.calls, isNot(contains('play')));
  });

  testWidgets('when the trailer ends the hero fades back to the backdrop and stays there', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    expect(find.byType(KGlassIconButton), findsOneWidget);

    h.player.end();
    await tester.pump();
    expect(_video, findsOneWidget);
    expect(_fadeOverVideo, findsOneWidget, reason: 'fading out, not cut');
    expect(h.controller.videoVisible, isFalse);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(_video, findsNothing);
    expect(h.player.disposed, isTrue);
    expect(find.byType(KGlassIconButton), findsNothing);

    await tester.pump(const Duration(seconds: 30));
    expect(h.players, hasLength(1), reason: 'no loop');
  });

  testWidgets('leaving the page disposes the player', (tester) async {
    await h.pump(tester);
    await h.show(tester);
    final player = h.player;
    await tester.pumpWidget(const SizedBox());
    expect(player.disposed, isTrue);
  });

  testWidgets('players of pages just left are freed before this page asks for its own', (tester) async {
    await h.pump(tester);
    h.ready.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));

    // Two pages closed a moment ago: their players wait for a quiet screen.
    final source = KTrailerSource(uri: Uri.parse('https://server.test/earlier.mp4'));
    final earlier = [_FakePlayer(source), _FakePlayer(source)];
    earlier.forEach(KTrailerRelease.whenQuiet);
    expect(KTrailerRelease.debugWaiting, 2);
    expect(earlier.every((player) => !player.disposed), isTrue);

    List<bool>? freedBeforeCreate;
    h.onCreate = () => freedBeforeCreate = [for (final player in earlier) player.disposed];
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(h.players, hasLength(1));
    expect(freedBeforeCreate, [true, true], reason: 'their decoders are back before a new one is taken');
    expect(KTrailerRelease.debugWaiting, 0);
    expect(h.player.disposed, isFalse);
    expect(h.player.calls, contains('prepare'));
  });

  group('the page scroll is listened to only while it can matter', () {
    // ignore: invalid_use_of_protected_member
    bool listening() => h.scroll.hasListeners;

    testWidgets('until the trailer has played out', (tester) async {
      await h.pump(tester);
      expect(listening(), isTrue);
      await h.show(tester);
      expect(listening(), isTrue, reason: 'scrolling the hero away pauses it');

      h.player.end();
      await tester.pump();
      expect(listening(), isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(h.player.disposed, isTrue);

      // Scrolling the hero away and back starts nothing.
      h.scroll.jumpTo(_heroHeight);
      await tester.pump();
      h.scroll.jumpTo(0);
      await tester.pump(const Duration(seconds: 30));
      expect(h.players, hasLength(1));
      expect(listening(), isFalse);
    });

    testWidgets('until there turns out to be no trailer', (tester) async {
      h.source = null;
      await h.pump(tester);
      expect(listening(), isTrue);
      await h.start(tester);
      expect(h.resolves, 1);
      expect(listening(), isFalse);
    });

    testWidgets('until the player fails', (tester) async {
      await h.pump(tester);
      await h.show(tester);
      h.player.fail();
      await tester.pump();
      expect(listening(), isFalse);
    });

    testWidgets('and a page that leaves takes its listener with it', (tester) async {
      await h.pump(tester);
      await h.show(tester);
      await tester.pumpWidget(const SizedBox());
      expect(listening(), isFalse);
    });
  });
}
