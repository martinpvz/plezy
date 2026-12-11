import '../../media/media_item.dart';
import '../../media/media_kind.dart';

/// Reads the theme-tune key (`/library/metadata/{id}/theme/{timestamp}`) off a
/// Plex item. Shows carry `theme`; seasons carry the show's as `parentTheme`;
/// episodes carry it as `grandparentTheme`. The keys are kept in
/// [MediaItem.raw] by `PlexMappers`.
class PlexThemeKeys {
  PlexThemeKeys._();

  /// The key for the theme of the series [item] belongs to (or is), null when
  /// the record names none. Movies and everything else have no theme.
  static String? of(MediaItem item) {
    final raw = item.raw;
    if (raw == null) return null;
    final keys = switch (item.kind) {
      MediaKind.show => const ['theme'],
      MediaKind.season => const ['theme', 'parentTheme'],
      MediaKind.episode => const ['grandparentTheme'],
      _ => const <String>[],
    };
    for (final key in keys) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  /// [key] as an absolute, authenticated URL on [baseUrl]. A key that is
  /// already absolute is kept; the token is appended to the query.
  static Uri url({required String baseUrl, required String key, required String? token}) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final absolute = Uri.tryParse(key)?.hasScheme == true ? key : '$base${key.startsWith('/') ? '' : '/'}$key';
    final uri = Uri.parse(absolute);
    if (token == null || token.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, 'X-Plex-Token': token});
  }
}
