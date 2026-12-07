// Refreshes assets/kinora/tmdb_posters.json, the poster list behind the
// drifting wall on Kinora's welcome screen (lib/kinora/onboarding/).
//
// The app never talks to the TMDB API and ships no TMDB credential: this
// script runs at build time, and the app only loads the listed images from
// the public CDN (image.tmdb.org), which needs no key.
//
// To refresh (every few months is plenty), with a TMDB API read access token:
//
//   TMDB_TOKEN=<token> dart run tool/kinora/fetch_tmdb_posters.dart
//
// then commit the regenerated JSON.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const _output = 'assets/kinora/tmdb_posters.json';
const _pages = [1, 2];
const _maxItems = 40;

Future<void> main() async {
  final token = Platform.environment['TMDB_TOKEN'];
  if (token == null || token.trim().isEmpty) {
    stderr.writeln(
      'TMDB_TOKEN is not set. Export a TMDB API read access token, e.g.\n'
      '  TMDB_TOKEN=<token> dart run tool/kinora/fetch_tmdb_posters.dart',
    );
    exit(64);
  }

  final client = http.Client();
  try {
    final movies = <Map<String, String>>[];
    final shows = <Map<String, String>>[];
    for (final page in _pages) {
      movies.addAll(await _trending(client, token, 'movie', page));
      shows.addAll(await _trending(client, token, 'tv', page));
    }

    // Interleave movies and series, dropping repeated posters and titles.
    final items = <Map<String, String>>[];
    final seen = <String>{};
    for (var i = 0; i < movies.length || i < shows.length; i++) {
      for (final list in [movies, shows]) {
        if (i >= list.length || items.length >= _maxItems) continue;
        final item = list[i];
        final titleKey = '${item['type']}:${item['title']!.toLowerCase()}';
        if (seen.contains(item['poster']) || seen.contains(titleKey)) continue;
        seen
          ..add(item['poster']!)
          ..add(titleKey);
        items.add(item);
      }
    }

    final json = const JsonEncoder.withIndent(
      '  ',
    ).convert({'generatedAt': DateTime.now().toUtc().toIso8601String(), 'items': items});
    await File(_output).writeAsString('$json\n');
    final movieCount = items.where((i) => i['type'] == 'movie').length;
    stdout.writeln(
      'Wrote ${items.length} posters ($movieCount movies, ${items.length - movieCount} series) to $_output',
    );
  } finally {
    client.close();
  }
}

Future<List<Map<String, String>>> _trending(http.Client client, String token, String type, int page) async {
  final uri = Uri.https('api.themoviedb.org', '/3/trending/$type/week', {'language': 'es-MX', 'page': '$page'});
  final res = await client.get(uri, headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'});
  if (res.statusCode != 200) {
    stderr.writeln('GET $uri failed: HTTP ${res.statusCode}\n${res.body}');
    exit(1);
  }
  final results = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['results'] as List<dynamic>? ?? [];
  return [
    for (final r in results.cast<Map<String, dynamic>>())
      if (r['poster_path'] is String && (r['poster_path'] as String).isNotEmpty)
        {
          'title':
              (r[type == 'movie' ? 'title' : 'name'] ?? r[type == 'movie' ? 'original_title' : 'original_name'] ?? '')
                  .toString(),
          'type': type,
          'poster': r['poster_path'] as String,
        },
  ];
}
