import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/music/tv_album_page.dart';
import 'package:plezy/kinora/tv/music/tv_music_art.dart';
import 'package:plezy/kinora/tv/music/tv_music_widgets.dart';
import 'package:plezy/kinora/tv/music/tv_now_playing.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/screens/music/album_detail_screen.dart';
import 'package:plezy/services/settings_service.dart';

import '../../../test_helpers/prefs.dart';
import 'tv_music_support.dart';

const _album = MediaItem.plex(
  id: 'album_1',
  kind: MediaKind.album,
  title: 'Costa',
  parentId: 'artist_1',
  parentTitle: 'Los Faros',
  year: 2021,
  thumbPath: '/cover/1',
  serverId: 'server_1',
  serverName: 'Server',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
  });

  /// Opens the album over a first page, so that Back has somewhere to go.
  Future<FakeMusic> open(
    WidgetTester tester,
    List<MediaItem> tracks, {
    MediaItem album = _album,
    FakeMusic? service,
    FakeMusicClient? client,
    double textScale = 1,
  }) async {
    tvMusicSetUp(tester);
    final music = service ?? FakeMusic([tvTrack(0)]);
    await pumpTvMusicWithClient(
      tester,
      client ?? FakeMusicClient(tracks: tracks),
      music,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlbumDetailScreen(album: album))),
            child: const Text('open'),
          ),
        ),
      ),
      textScale: textScale,
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    return music;
  }

  List<MediaItem> tracks(int n) => [for (var i = 0; i < n; i++) tvTrack(i)];

  testWidgets('focus starts on Reproducir; Down and Right reach the tracks; Back returns to the buttons then leaves', (
    tester,
  ) async {
    await open(tester, tracks(20));
    // The count arrives with the tracks and swaps in.
    await tester.pumpAndSettle();
    expect(find.byType(KTvAlbumPage), findsOneWidget);
    expect(find.text(t.common.play), findsOneWidget);
    expect(focusLabel(), 'tv_album_play');
    expect(find.text('Costa'), findsWidgets);
    expect(find.text('Los Faros'), findsOneWidget);
    expect(find.textContaining('2021'), findsOneWidget);
    expect(find.textContaining(t.music.trackCount(n: 20)), findsOneWidget);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'album_row[0]');

    // Back from a track returns to the button focus last rested on.
    await press(tester, LogicalKeyboardKey.escape);
    expect(focusLabel(), 'tv_album_play');

    // Right moves along the buttons and from the last one reaches the tracks.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'tv_album_shuffle');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'tv_album_more');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'album_row[0]');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'tv_album_more', reason: 'Left from a track returns to the button it came from');

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_album_more', reason: 'the buttons are the top');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'album_row[0]', reason: 'the remembered track');
    await press(tester, LogicalKeyboardKey.arrowDown, 3);
    expect(focusLabel(), 'album_row[3]');
    await press(tester, LogicalKeyboardKey.arrowUp, 3);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_album_more', reason: 'Up from the first track goes back to the buttons');

    // From the buttons, Back leaves the page.
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(KTvAlbumPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a list of 20 tracks can be walked to the end and back', (tester) async {
    await open(tester, tracks(20));
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown, 19);
    expect(focusLabel(), 'album_row[19]');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'album_row[19]', reason: 'the end of the list');
    await press(tester, LogicalKeyboardKey.arrowUp, 19);
    expect(focusLabel(), 'album_row[0]');
  });

  testWidgets('Select on a track plays the album from it; Reproducir and Aleatorio play it all', (tester) async {
    final service = await open(tester, tracks(6));
    Future<void> backFromNowPlaying() async {
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(KTvNowPlayingPage), findsOneWidget, reason: 'a TV goes straight to now playing');
      await press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(KTvNowPlayingPage), findsNothing);
    }

    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'playFromList:null:false');
    await backFromNowPlaying();
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'playFromList:null:true');
    await backFromNowPlaying();

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    expect(focusLabel(), 'album_row[2]');
    await press(tester, LogicalKeyboardKey.select);
    expect(service.calls.last, 'playFromList:t2:false');
    await backFromNowPlaying();
  });

  testWidgets('the song that is playing is marked with the equalizer', (tester) async {
    final list = tracks(5);
    await open(tester, list, service: FakeMusic(list, index: 2));
    expect(find.byType(KTvEqualizerMark), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'album_row[2]', reason: 'Down lands on the song playing');
  });

  testWidgets('discs get headers and the D-pad skips them', (tester) async {
    final list = [
      tvTrack(0),
      tvTrack(1),
      tvTrack(2).copyWith(parentIndex: 2, index: 1),
      tvTrack(3).copyWith(parentIndex: 2, index: 2),
    ];
    await open(tester, list);
    expect(find.text(t.music.discNumber(n: 1)), findsOneWidget);
    expect(find.text(t.music.discNumber(n: 2)), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'album_row[1]', reason: 'row 0 is the disc 1 header');
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    expect(focusLabel(), 'album_row[4]', reason: 'the disc 2 header is skipped');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'album_row[2]');
  });

  testWidgets('a long title at text scale 1.3 and no cover render without overflow', (tester) async {
    final album = _album.copyWith(
      title: 'Costa, mar adentro: crónicas de un faro en el fin del mundo (edición de lujo remasterizada)',
      thumbPath: null,
    );
    await open(tester, tracks(3), album: album, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.byType(KTvMusicCover), findsOneWidget);
    expect(find.textContaining('Costa, mar adentro'), findsOneWidget);
  });

  testWidgets('an album without tracks says so, and a failed load can be retried', (tester) async {
    await open(tester, const []);
    expect(find.text(t.messages.noItemsAvailable), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_album_play', reason: 'no tracks, nothing to reach');
  });

  testWidgets('a failed load shows the error with Retry', (tester) async {
    final client = FakeMusicClient(tracks: tracks(3), failTracks: true);
    await open(tester, const [], client: client);
    expect(find.text(t.common.retry), findsOneWidget);
    client.failTracks = false;
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_album_retry');
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Song 0'), findsOneWidget);
    expect(client.trackFetches, 2);
    expect(focusLabel(), 'tv_album_play', reason: 'the Retry button is gone: focus is not lost with it');
  });
}
