import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// One trending title for the welcome poster wall, from the build-time list
/// in `assets/kinora/tmdb_posters.json` (see tool/kinora/fetch_tmdb_posters.dart).
class TmdbPoster {
  const TmdbPoster({required this.title, required this.isSeries, required this.posterPath});

  final String title;
  final bool isSeries;

  /// TMDB poster path, e.g. `/abc123.jpg`.
  final String posterPath;

  @override
  bool operator ==(Object other) =>
      other is TmdbPoster && other.title == title && other.isSeries == isSeries && other.posterPath == posterPath;

  @override
  int get hashCode => Object.hash(title, isSeries, posterPath);

  @override
  String toString() => 'TmdbPoster($title, ${isSeries ? 'tv' : 'movie'}, $posterPath)';
}

/// Loads, parses and lays out the bundled TMDB poster list. The app never
/// calls the TMDB API: images come from the public, keyless image CDN.
abstract final class TmdbPosters {
  static const String asset = 'assets/kinora/tmdb_posters.json';
  static const String imageBase = 'https://image.tmdb.org/t/p/';

  /// Parses the bundled JSON. Malformed entries are skipped; malformed input
  /// yields an empty list (the wall then shows its gradient frames).
  static List<TmdbPoster> parse(String source) {
    try {
      final root = jsonDecode(source);
      if (root is! Map) return const [];
      final items = root['items'];
      if (items is! List) return const [];
      final seen = <String>{};
      return [
        for (final item in items)
          if (item is Map &&
              item['poster'] is String &&
              (item['poster'] as String).startsWith('/') &&
              (item['type'] == 'movie' || item['type'] == 'tv') &&
              seen.add(item['poster'] as String))
            TmdbPoster(
              title: item['title'] is String ? item['title'] as String : '',
              isSeries: item['type'] == 'tv',
              posterPath: item['poster'] as String,
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// Reads the bundled list; any failure yields an empty list.
  static Future<List<TmdbPoster>> load([AssetBundle? bundle]) async {
    try {
      return parse(await (bundle ?? rootBundle).loadString(asset));
    } catch (_) {
      return const [];
    }
  }

  /// CDN size bucket for a tile [logicalWidth] wide at [devicePixelRatio]:
  /// `w185` while that covers the tile's physical pixels, else `w342`.
  static String sizeFor(double logicalWidth, double devicePixelRatio) =>
      logicalWidth * devicePixelRatio <= 200 ? 'w185' : 'w342';

  /// Public image URL (no key needed) for [poster] shown in a tile
  /// [logicalWidth] wide at [devicePixelRatio].
  static String imageUrl(String posterPath, {required double logicalWidth, required double devicePixelRatio}) =>
      '$imageBase${sizeFor(logicalWidth, devicePixelRatio)}$posterPath';

  /// Shuffles [posters] with [random] and deals them into [columns] lists so
  /// every column alternates movies and series (where both exist), starting
  /// on a different kind in neighbouring columns.
  static List<List<TmdbPoster>> dealColumns(List<TmdbPoster> posters, int columns, math.Random random) {
    final movies = posters.where((p) => !p.isSeries).toList()..shuffle(random);
    final shows = posters.where((p) => p.isSeries).toList()..shuffle(random);
    final result = List.generate(columns, (_) => <TmdbPoster>[]);
    if (columns <= 0) return result;
    final flip = random.nextBool() ? 1 : 0;
    var row = 0;
    while (movies.isNotEmpty || shows.isNotEmpty) {
      for (var c = 0; c < columns && (movies.isNotEmpty || shows.isNotEmpty); c++) {
        final wantSeries = (c + row + flip).isOdd;
        final source = (wantSeries ? shows : movies).isNotEmpty
            ? (wantSeries ? shows : movies)
            : (wantSeries ? movies : shows);
        result[c].add(source.removeLast());
      }
      row++;
    }
    return result;
  }
}
