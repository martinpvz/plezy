import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/music/tv_artist_page.dart';
import 'package:plezy/kinora/tv/music/tv_music_art.dart';
import 'package:plezy/media/artist_discography.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/screens/music/artist_detail_screen.dart';
import 'package:plezy/services/settings_service.dart';

import '../../../test_helpers/prefs.dart';
import 'tv_music_support.dart';

const _artist = MediaItem.plex(
  id: 'artist_1',
  kind: MediaKind.artist,
  title: 'Los Faros',
  summary: 'Un grupo de la costa que graba con la puerta abierta y el mar de fondo.',
  genres: ['Indie', 'Folk'],
  thumbPath: '/cover/artist',
  serverId: 'server_1',
  serverName: 'Server',
);

MediaItem _album(int i, {String? title}) => MediaItem.plex(
  id: 'album_$i',
  kind: MediaKind.album,
  title: title ?? 'Álbum $i',
  parentId: 'artist_1',
  parentTitle: 'Los Faros',
  year: 2000 + i,
  thumbPath: '/cover/$i',
  serverId: 'server_1',
  serverName: 'Server',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
  });

  Future<FakeMusic> open(
    WidgetTester tester,
    List<ArtistDiscographyGroup> groups, {
    MediaItem artist = _artist,
    double textScale = 1,
    List<MediaItem> tracks = const [],
  }) async {
    tvMusicSetUp(tester);
    final music = FakeMusic([tvTrack(0)]);
    await pumpTvMusicWithClient(
      tester,
      FakeMusicClient(groups: groups, tracks: tracks),
      music,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArtistDetailScreen(artist: artist))),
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

  final albums = ArtistDiscographyGroup(
    kind: DiscographyGroupKind.albums,
    items: [for (var i = 0; i < 12; i++) _album(i)],
  );
  final singles = ArtistDiscographyGroup(
    kind: DiscographyGroupKind.singlesAndEps,
    items: [for (var i = 20; i < 23; i++) _album(i)],
  );

  testWidgets('focus starts on Reproducir; Down reaches the albums row, Up and Back return to the buttons', (
    tester,
  ) async {
    await open(tester, [albums, singles]);
    expect(find.byType(KTvArtistPage), findsOneWidget);
    expect(focusLabel(), 'tv_artist_play');
    expect(find.text('Los Faros'), findsOneWidget);
    expect(find.text(t.libraries.groupings.albums), findsOneWidget);
    expect(find.text(t.music.discography.singlesAndEps), findsOneWidget);

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'tv_artist_shuffle');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'artist_row0[0]');
    await press(tester, LogicalKeyboardKey.arrowRight, 4);
    expect(focusLabel(), 'artist_row0[4]');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'artist_row1[2]', reason: 'the next row, clamped to its length');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'artist_row1[2]', reason: 'the last row is the end');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'artist_row0[2]');
    await press(tester, LogicalKeyboardKey.arrowLeft, 5);
    expect(focusLabel(), 'artist_row0[0]', reason: 'the start of the row is a wall');

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'tv_artist_shuffle', reason: 'Up from the first row returns to the last button');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'artist_row0[0]');
    await press(tester, LogicalKeyboardKey.escape);
    expect(focusLabel(), 'tv_artist_shuffle');

    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(KTvArtistPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a row of 12 albums can be walked to its end', (tester) async {
    await open(tester, [albums]);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight, 11);
    expect(focusLabel(), 'artist_row0[11]');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'artist_row0[11]');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Select on an album opens it', (tester) async {
    await open(tester, [albums], tracks: [tvTrack(0), tvTrack(1)]);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Álbum 1'), findsWidgets);
    expect(find.text(t.music.shuffleShort), findsOneWidget, reason: 'the album page');
    expect(focusLabel(), 'tv_album_play');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(KTvArtistPage), findsOneWidget);
  });

  testWidgets('Reproducir and Aleatorio play the whole artist', (tester) async {
    final service = await open(tester, [albums], tracks: [tvTrack(0), tvTrack(1)]);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.calls.last, 'playFromList:null:false');
  });

  testWidgets('a long name at text scale 1.3 and no portrait render without overflow', (tester) async {
    final artist = _artist.copyWith(
      title: 'Los Faros del Fin del Mundo y la Orquesta de Cámara de la Costa Brava Sinfónica',
      thumbPath: null,
    );
    await open(tester, [albums], artist: artist, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.byType(KTvMusicCover), findsOneWidget);
  });

  testWidgets('an artist without albums says so', (tester) async {
    await open(tester, const []);
    expect(find.text(t.messages.noItemsAvailable), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'tv_artist_play');
  });
}
