import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/music/tv_music_art.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/media/lyrics.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/music/music_playback_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../../test_helpers/media_items.dart';
import '../../../test_helpers/multi_server_fixtures.dart';
import '../../../test_helpers/stub_music_playback_service.dart';

/// A track of the album "Costa" by "Los Faros".
MediaItem tvTrack(int i, {String? title, bool cover = true, int? index}) => testMediaItem(
  id: 't$i',
  backend: MediaBackend.plex,
  kind: MediaKind.track,
  title: title ?? 'Song $i',
  parentId: 'album_1',
  parentTitle: 'Costa',
  grandparentId: 'artist_1',
  grandparentTitle: 'Los Faros',
  year: 2021,
  parentIndex: 1,
  index: index ?? i + 1,
  thumbPath: cover ? '/cover/$i' : null,
  durationMs: 180000 + i * 7000,
  serverId: 'server_1',
);

/// A music service whose state the tests move by hand.
class FakeMusic extends StubMusicPlaybackService {
  FakeMusic(this.items, {this.index = 0});

  List<MediaItem> items;
  int index;
  bool playing = true;
  bool shuf = false;
  bool emptyQueue = false;
  MusicRepeatMode rep = MusicRepeatMode.off;
  Lyrics? lyrics;
  Duration pos = const Duration(seconds: 69);
  final StreamController<Duration> positions = StreamController<Duration>.broadcast(sync: true);
  final List<Duration> seeks = [];
  final List<String> calls = [];

  @override
  MediaItem? get currentTrack => items.isEmpty ? null : items[index];
  @override
  MusicPlaybackStatus get status => playing ? MusicPlaybackStatus.playing : MusicPlaybackStatus.paused;
  @override
  Duration get position => pos;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Duration? get duration => Duration(milliseconds: currentTrack?.durationMs ?? 180000);
  @override
  List<MediaItem> get queue => emptyQueue ? const [] : items;
  @override
  int get currentIndex => emptyQueue ? -1 : index;
  @override
  MusicPlayContext? get playContext => const MusicPlayContext(title: 'Costa', kind: MusicPlayContextKind.album);
  @override
  bool get shuffled => shuf;
  @override
  MusicRepeatMode get repeatMode => rep;
  @override
  Future<Lyrics?> fetchLyrics(MediaItem track) async => lyrics;
  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    pos = position;
  }

  @override
  Future<void> togglePlayPause() async {
    calls.add('toggle');
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> next() async {
    calls.add('next');
    if (index < items.length - 1) index++;
    pos = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> previous() async {
    calls.add('previous');
    if (index > 0) index--;
    pos = Duration.zero;
    notifyListeners();
  }

  @override
  void toggleShuffle() {
    shuf = !shuf;
    notifyListeners();
  }

  @override
  void setRepeatMode(MusicRepeatMode mode) {
    rep = mode;
    notifyListeners();
  }

  @override
  Future<void> jumpTo(int i) async {
    calls.add('jump$i');
    index = i;
    notifyListeners();
  }

  @override
  void removeAt(int i) {
    calls.add('remove$i');
    items = [...items]..removeAt(i);
    if (index >= items.length) index = items.length - 1;
    notifyListeners();
  }

  @override
  void clearUpcoming() {
    calls.add('clear');
    items = items.sublist(0, index + 1);
    notifyListeners();
  }

  @override
  void dispose() {
    positions.close();
    super.dispose();
  }
}

/// Switches the test host to a 1920 x 1080 Android TV with the Kinora look.
void tvMusicSetUp(WidgetTester tester) {
  LocaleSettings.setLocaleSync(AppLocale.en);
  debugKinoraTvLookOverride = true;
  TvDetectionService.debugSetAppleTVOverride(true);
  PlatformDetector.debugSetIsDesktopOSOverride(false);
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.reset();
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    KTvMusicArt.debugProvider = null;
  });
}

/// Pumps [home] under the providers the music pages read.
Future<void> pumpTvMusic(WidgetTester tester, FakeMusic service, Widget home, {double textScale = 1}) async {
  addTearDown(service.dispose);
  await tester.pumpWidget(
    InputModeTracker(
      child: TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: testMultiServer().provider),
            ChangeNotifierProvider<MusicPlaybackService>.value(value: service),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.oled),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// A decoded solid-colour image (needs a real async gap: use inside runAsync).
Future<ui.Image> solidImage(Color color, {int size = 64}) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()), Paint()..color = color);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  picture.dispose();
  return image;
}

/// An image provider that hands out clones of [image].
class SolidArt extends ImageProvider<SolidArt> {
  SolidArt(this.name, this.image);

  final String name;
  final ui.Image image;

  @override
  Future<SolidArt> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(SolidArt key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image.clone())));

  @override
  bool operator ==(Object other) => other is SolidArt && other.name == name;

  @override
  int get hashCode => name.hashCode;
}
