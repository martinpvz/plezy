import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/music/tv_lyrics_view.dart';
import 'package:plezy/kinora/tv/music/tv_music_art.dart';
import 'package:plezy/kinora/tv/music/tv_music_widgets.dart';
import 'package:plezy/kinora/tv/music/tv_now_playing.dart';
import 'package:plezy/kinora/tv/music/tv_queue_panel.dart';
import 'package:plezy/kinora/tv/tv_side_panel.dart';
import 'package:plezy/media/lyrics.dart';
import 'package:plezy/screens/music/now_playing_screen.dart';
import 'package:plezy/services/music/music_playback_service.dart';

import 'tv_music_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FakeMusic album({int index = 0, int count = 5}) =>
      FakeMusic([for (var i = 0; i < count; i++) tvTrack(i)], index: index);

  Future<void> open(WidgetTester tester, FakeMusic service, {double textScale = 1}) async {
    tvMusicSetUp(tester);
    await pumpTvMusic(tester, service, const NowPlayingScreen(), textScale: textScale);
  }

  testWidgets('play / pause has focus first and the D-pad follows the chain', (tester) async {
    await open(tester, album());
    expect(find.byType(KTvNowPlayingPage), findsOneWidget);
    expect(focusLabel(), 'tv_np_play');

    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'tv_np_previous');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'tv_np_shuffle');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'tv_np_shuffle', reason: 'the left edge traps Left');
    await press(tester, LogicalKeyboardKey.arrowRight, 4);
    expect(focusLabel(), 'tv_np_repeat');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'tv_np_repeat');

    await press(tester, LogicalKeyboardKey.arrowLeft, 2);
    expect(focusLabel(), 'tv_np_play');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_np_lyrics_pill');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'tv_np_queue_pill');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_np_queue_pill', reason: 'the pills are the bottom');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_play');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_seek');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_overflow');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_overflow');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_np_seek');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_np_play');
  });

  testWidgets('the transport keys, the media keys and Select drive the service', (tester) async {
    final service = album(index: 1);
    await open(tester, service);

    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls, ['toggle']);
    await press(tester, LogicalKeyboardKey.mediaPlayPause);
    expect(service.calls, ['toggle', 'toggle']);
    await press(tester, LogicalKeyboardKey.mediaTrackNext);
    expect(service.calls.last, 'next');
    await press(tester, LogicalKeyboardKey.mediaTrackPrevious);
    expect(service.calls.last, 'previous');
    await press(tester, LogicalKeyboardKey.mediaPlay);
    expect(service.calls.last, 'play');
    await press(tester, LogicalKeyboardKey.mediaPause);
    expect(service.calls.last, 'pause');

    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'next');
    await press(tester, LogicalKeyboardKey.arrowLeft, 2);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'previous');
  });

  testWidgets('Left / Right on the progress line seek 10 s', (tester) async {
    final service = album();
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_seek');

    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 1));
    expect(service.seeks.last, const Duration(seconds: 79));
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(seconds: 1));
    expect(service.seeks.last, const Duration(seconds: 69));
  });

  testWidgets('shuffle and repeat read without colour: a dot when on, 60 % grey when off', (tester) async {
    final service = album();
    await open(tester, service);
    final shuffle = find.byWidgetPredicate((w) => w is KTvMusicButton && w.label == t.common.shuffle);
    Finder dot() => find.descendant(
      of: shuffle,
      matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 7 && w.height == 7),
    );
    Color glyph() => tester.widget<Icon>(find.descendant(of: shuffle, matching: find.byType(Icon))).color!;

    expect(dot(), findsNothing);
    expect(glyph(), KTvMusic.quiet);

    service.toggleShuffle();
    await tester.pump();
    expect(dot(), findsOneWidget);
    expect(glyph(), KTvMusic.white);

    // The repeat button cycles off, all, one: on for both.
    final repeat = find.byWidgetPredicate((w) => w is KTvMusicButton && w.toggle && w.label != t.common.shuffle);
    Finder repeatDot() => find.descendant(
      of: repeat,
      matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 7 && w.height == 7),
    );
    expect(repeatDot(), findsNothing);
    service.setRepeatMode(MusicRepeatMode.all);
    await tester.pump();
    expect(repeatDot(), findsOneWidget);
  });

  testWidgets('only the focused control is solid white: unfocused play is 20 % white', (tester) async {
    final service = album();
    await open(tester, service);
    Color discOf(String label) {
      final button = find.byWidgetPredicate((w) => w is KTvMusicButton && w.focusNode?.debugLabel == label);
      final box = tester.widget<DecoratedBox>(find.descendant(of: button, matching: find.byType(DecoratedBox)).first);
      return (box.decoration as BoxDecoration).color!;
    }

    expect(discOf('tv_np_play'), KTvMusic.white, reason: 'play has focus');
    expect(discOf('tv_np_next'), KTvMusic.fillLight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(discOf('tv_np_play'), KTvMusic.fill, reason: 'unfocused play is 20 % white');
    expect(KTvMusic.fill.a, closeTo(0.2, 0.01));
  });

  testWidgets('a song change keeps the focus where it was', (tester) async {
    final service = album();
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    expect(focusLabel(), 'tv_np_repeat');

    service.index = 2;
    service.notifyListeners();
    // The old title leaves before the new one comes in.
    await tester.pumpAndSettle();
    expect(find.text('Song 2'), findsWidgets);
    expect(focusLabel(), 'tv_np_repeat');

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_np_seek');
    service.index = 3;
    service.notifyListeners();
    await tester.pump();
    expect(focusLabel(), 'tv_np_seek');
  });

  testWidgets('the progress line repaints at most once a second', (tester) async {
    final service = album();
    await open(tester, service);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    for (var ms = 69100; ms <= 69900; ms += 100) {
      service.positions.add(Duration(milliseconds: ms));
    }
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'ticks inside the same second change nothing');
    service.positions.add(const Duration(milliseconds: 70050));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(find.text('1:10'), findsOneWidget);
  });

  testWidgets('lyrics open in the right half, Back closes them and returns to the pill', (tester) async {
    final service = album()
      ..lyrics = const Lyrics(
        synced: true,
        lines: [
          LyricLine(text: 'First line', startMs: 0),
          LyricLine(text: 'Second line', startMs: 30000),
          LyricLine(text: 'Third line', startMs: 60000),
          LyricLine(text: 'Fourth line', startMs: 90000),
        ],
      );
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(KTvLyricsView), findsOneWidget);
    expect(find.text('Third line'), findsOneWidget);
    expect(focusLabel(), 'tv_np_lyrics_pane');
    // The line being sung (69 s: the third) is white, the others grey.
    Color colorOf(String text) => tester.widget<Text>(find.text(text)).style!.color!;
    expect(colorOf('Third line'), KTvMusic.white);
    expect(colorOf('Second line').a, lessThan(0.5));

    // Up / Down move the highlight, Select seeks to it.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.seeks.last, const Duration(seconds: 90));

    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(KTvLyricsView), findsNothing);
    expect(focusLabel(), 'tv_np_lyrics_pill');
    expect(find.byType(NowPlayingScreen), findsOneWidget, reason: 'Back only closed the lyrics');
  });

  testWidgets('the lyrics follow the song, but not while they are read with the D-pad', (tester) async {
    final service = album()
      ..pos = Duration.zero
      ..lyrics = Lyrics(
        synced: true,
        lines: [for (var i = 0; i < 40; i++) LyricLine(text: 'Line $i', startMs: i * 1000)],
      );
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    final view = find.byType(KTvLyricsView);
    double offset() =>
        tester.state<ScrollableState>(find.descendant(of: view, matching: find.byType(Scrollable))).position.pixels;
    Future<void> sing(int second) async {
      service.positions.add(Duration(seconds: second));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16)); // the scroll starts here
      await tester.pump(const Duration(milliseconds: 400));
    }

    String highlighted() => tester
        .widgetList<Container>(find.descendant(of: view, matching: find.byType(Container)))
        .where((c) => (c.decoration as BoxDecoration?)?.color == const Color(0x1FFFFFFF))
        .map((c) => (c.child! as Text).data!)
        .single;

    // Focused and untouched: the view and the highlight go with the song.
    await sing(5);
    expect(highlighted(), 'Line 5');
    final at5 = offset();
    await sing(6);
    expect(highlighted(), 'Line 6');
    expect(offset(), greaterThan(at5));

    // Reading ahead: new lines are sung and nothing is taken away.
    await press(tester, LogicalKeyboardKey.arrowDown, 10);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400));
    expect(highlighted(), 'Line 16');
    final reading = offset();
    await sing(7);
    await sing(8);
    expect(highlighted(), 'Line 16');
    expect(offset(), reading);

    // A while without a key: the next line sung brings it back, the wait alone does not.
    await tester.pump(KTvLyricsView.resumeAfter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(offset(), reading);
    await sing(14);
    expect(highlighted(), 'Line 14');
    expect(offset(), lessThan(reading));

    // Select seeks and follows from there at once.
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.seeks.last, const Duration(seconds: 20));
    await sing(20);
    final at20 = offset();
    await sing(21);
    expect(highlighted(), 'Line 21');
    expect(offset(), greaterThan(at20));
  });

  testWidgets('no lyrics: the page says so', (tester) async {
    final service = album();
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.music.noLyrics), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(KTvLyricsView), findsNothing);
  });

  testWidgets('the queue opens as a side panel with the equalizer on the playing song', (tester) async {
    final service = album(index: 2, count: 8);
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(KTvQueuePanel), findsOneWidget);
    expect(find.text(t.music.upNext), findsWidgets);
    expect(find.byType(KTvEqualizerMark), findsOneWidget);
    expect(focusLabel(), 'queue[2]', reason: 'focus lands on the song playing now');

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'queue[3]');
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'jump3');

    // Right reaches the "x" of the row; Select removes the song.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'remove3');

    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(KTvQueuePanel), findsNothing);
    expect(focusLabel(), 'tv_np_queue_pill');
  });

  testWidgets('the queue: removing lands on what is left, and Up from "clear" on the last song', (tester) async {
    final service = _TrimmingMusic([for (var i = 0; i < 6; i++) tvTrack(i)], index: 1);
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(focusLabel(), 'queue[1]');

    await press(tester, LogicalKeyboardKey.arrowDown, 5);
    expect(focusLabel(), 'queue_clear');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'queue[5]', reason: 'the row above the button, not the song playing');

    // The key handler around the button is no stop of its own.
    final handler = tester
        .widgetList<Focus>(find.ancestor(of: find.byType(KTvPanelButton), matching: find.byType(Focus)))
        .first;
    expect(handler.canRequestFocus, isFalse);
    expect(handler.skipTraversal, isTrue);

    // The queue lost another song at the same time: the focus goes to the row that is there now.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'remove5');
    await tester.pump();
    expect(service.queue, hasLength(4));
    expect(focusLabel(), 'queue[3]');
  });

  testWidgets('an empty queue shows a message and a Close button', (tester) async {
    final service = album()..emptyQueue = true;
    await open(tester, service);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(t.messages.noItemsAvailable), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(KTvQueuePanel), findsNothing);
  });

  testWidgets('a long title at text scale 1.3 and no cover render without overflow', (tester) async {
    final service = FakeMusic([
      tvTrack(
        1,
        title: 'Cabo Norte (versión extendida de la noche más larga en el faro del fin del mundo, remasterizada)',
        cover: false,
      ),
    ]);
    await open(tester, service, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Cabo Norte (versión'), findsOneWidget);
    expect(find.byIcon(Icons.music_note), findsNothing);
    // The cover slot is a placeholder, not a stretched or missing image.
    expect(find.byType(KTvMusicCover), findsOneWidget);
  });

  testWidgets('the page ends with the session', (tester) async {
    final service = album();
    await open(tester, service);
    service.items = [];
    service.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the cover and its backdrop are baked once per cover and released', (tester) async {
    tvMusicSetUp(tester);
    final red = await tester.runAsync(() => solidImage(const Color(0xFFCC3322)));
    final blue = await tester.runAsync(() => solidImage(const Color(0xFF2233CC)));
    KTvMusicArt.debugProvider = (path) => SolidArt(path ?? '', path == '/cover/1' ? red! : blue!);
    final bakes = KTvMusicArt.debugBakes;
    final service = album();
    await pumpTvMusic(tester, service, const NowPlayingScreen());
    final art = tester.state<KTvNowPlayingPageState>(find.byType(KTvNowPlayingPage)).art;

    Future<void> settle() async {
      for (var i = 0; i < 20 && art.fade.isAnimating || art.backdrop == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(const Duration(milliseconds: 600));
    }

    await settle();
    expect(art.backdrop, isNotNull);
    expect((art.backdrop!.width, art.backdrop!.height), (160, 90), reason: 'baked small, scaled up when drawn');
    expect(KTvMusicArt.debugBakes, bakes + 1);

    // The same cover again: nothing is baked.
    service.notifyListeners();
    await tester.pump();
    expect(KTvMusicArt.debugBakes, bakes + 1);

    // Another song, another cover: both images cross-fade, then the old ones are let go.
    final first = art.backdrop!;
    final firstCover = art.cover!;
    service.index = 1;
    service.notifyListeners();
    await tester.pump();
    for (var i = 0; i < 10 && art.previousBackdrop == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(art.previousBackdrop, same(first), reason: 'the old backdrop stays under the new one while it fades');
    expect(art.fade.isAnimating, isTrue);
    expect(KTvMusicArt.debugBakes, bakes + 2);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));
    expect(art.previousBackdrop, isNull);
    expect(first.debugDisposed, isTrue);
    expect(firstCover.debugDisposed, isTrue);

    // Closing the page lets everything go.
    final current = art.backdrop!;
    final currentCover = art.cover!;
    await tester.pumpWidget(const SizedBox());
    expect(current.debugDisposed, isTrue);
    expect(currentCover.debugDisposed, isTrue);
  });

  testWidgets('a song whose cover already failed shows its icon, without a build error', (tester) async {
    final image = (await tester.runAsync(() => solidImage(const Color(0xFF884422))))!;
    addTearDown(image.dispose);
    final service = album();
    tvMusicSetUp(tester);
    KTvMusicArt.debugProvider = (path) => path == '/cover/0' ? _ReadyImage(image) : const _FailedImage();
    await pumpTvMusic(tester, service, const NowPlayingScreen());
    final cover = find.byType(KTvMusicCover);
    final icon = find.descendant(of: cover, matching: find.byType(Icon));
    final art = tester.widget<KTvMusicCover>(cover).art;
    for (var i = 0; i < 20 && art.cover == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 600));
    expect(art.cover, isNotNull);
    expect(icon, findsNothing);

    // The next song's picture reports its error inside addListener, while the page builds.
    await service.next();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(art.cover, isNull);

    // The icon comes in as the old cover leaves, and stays.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(icon, findsOneWidget);
    final fade = tester.widget<FadeTransition>(find.descendant(of: cover, matching: find.byType(FadeTransition)));
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(art.previousCover, isNull);
    expect(icon, findsOneWidget);
    expect(fade.opacity.value, 1);
    expect(tester.takeException(), isNull);
  });
}

/// A removal takes the song before it along, as a queue edited elsewhere at the same moment does.
class _TrimmingMusic extends FakeMusic {
  _TrimmingMusic(super.items, {super.index});

  @override
  void removeAt(int i) {
    items = [...items]..removeAt(i - 1);
    super.removeAt(i - 1);
    calls.last = 'remove$i';
  }
}

/// A picture already in memory.
class _ReadyImage extends ImageProvider<_ReadyImage> {
  const _ReadyImage(this.image);

  final ui.Image image;

  @override
  Future<_ReadyImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_ReadyImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));
}

/// A picture that failed before anyone listened to it.
class _FailedImage extends ImageProvider<_FailedImage> {
  const _FailedImage();

  @override
  Future<_FailedImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FailedImage key, ImageDecoderCallback decode) => _FailedCompleter();
}

class _FailedCompleter extends ImageStreamCompleter {
  _FailedCompleter() {
    // Kept alive as the image cache keeps it; the error is replayed to whoever listens next.
    keepAlive();
    final first = ImageStreamListener((_, _) {}, onError: (_, _) {});
    addListener(first);
    reportError(exception: StateError('404'), silent: true);
    removeListener(first);
  }
}
