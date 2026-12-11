import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/plex_mappers.dart';
import 'package:plezy/services/theme_music/plex_theme_keys.dart';

import '../../test_helpers/media_items.dart';

void main() {
  group('PlexThemeKeys.of', () {
    test('a show uses its own theme', () {
      final show = testMediaItem(kind: MediaKind.show, raw: {'theme': '/library/metadata/1/theme/99'});
      expect(PlexThemeKeys.of(show), '/library/metadata/1/theme/99');
    });

    test('a season uses parentTheme, its own theme first', () {
      final season = testMediaItem(kind: MediaKind.season, raw: {'parentTheme': '/library/metadata/1/theme/99'});
      expect(PlexThemeKeys.of(season), '/library/metadata/1/theme/99');
      final own = testMediaItem(
        kind: MediaKind.season,
        raw: {'theme': '/library/metadata/2/theme/5', 'parentTheme': '/library/metadata/1/theme/99'},
      );
      expect(PlexThemeKeys.of(own), '/library/metadata/2/theme/5');
    });

    test('an episode uses grandparentTheme', () {
      final episode = testMediaItem(kind: MediaKind.episode, raw: {'grandparentTheme': '/library/metadata/1/theme/99'});
      expect(PlexThemeKeys.of(episode), '/library/metadata/1/theme/99');
    });

    test('movies, blanks and records without a key have none', () {
      expect(PlexThemeKeys.of(testMediaItem(kind: MediaKind.movie, raw: {'theme': '/x'})), isNull);
      expect(PlexThemeKeys.of(testMediaItem(kind: MediaKind.show, raw: {'theme': '  '})), isNull);
      expect(PlexThemeKeys.of(testMediaItem(kind: MediaKind.show)), isNull);
      expect(PlexThemeKeys.of(testMediaItem(kind: MediaKind.show, raw: {'parentTheme': '/x'})), isNull);
    });

    test('the keys survive the Plex mapper', () {
      final show = PlexMappers.mediaItem(
        PlexMetadataDto.fromJson({'ratingKey': '1', 'type': 'show', 'theme': '/library/metadata/1/theme/7'}),
      );
      expect(PlexThemeKeys.of(show), '/library/metadata/1/theme/7');
      final season = PlexMappers.mediaItem(
        PlexMetadataDto.fromJson({'ratingKey': '2', 'type': 'season', 'parentTheme': '/library/metadata/1/theme/7'}),
      );
      expect(PlexThemeKeys.of(season), '/library/metadata/1/theme/7');
      final episode = PlexMappers.mediaItem(
        PlexMetadataDto.fromJson({
          'ratingKey': '3',
          'type': 'episode',
          'grandparentTheme': '/library/metadata/1/theme/7',
        }),
      );
      expect(PlexThemeKeys.of(episode), '/library/metadata/1/theme/7');
      expect(show.backend, MediaBackend.plex);
    });
  });

  group('PlexThemeKeys.url', () {
    test('joins the server base and carries the token in the query', () {
      final uri = PlexThemeKeys.url(
        baseUrl: 'https://plex.example:32400/',
        key: '/library/metadata/1/theme/99',
        token: 'tok',
      );
      expect(uri.toString(), 'https://plex.example:32400/library/metadata/1/theme/99?X-Plex-Token=tok');
    });

    test('keeps an existing query and an absolute key', () {
      final uri = PlexThemeKeys.url(baseUrl: 'https://a', key: 'https://b/theme?x=1', token: 'tok');
      expect(uri.host, 'b');
      expect(uri.queryParameters, {'x': '1', 'X-Plex-Token': 'tok'});
    });

    test('no token, no query', () {
      expect(PlexThemeKeys.url(baseUrl: 'https://a', key: '/t', token: null).toString(), 'https://a/t');
    });
  });
}
