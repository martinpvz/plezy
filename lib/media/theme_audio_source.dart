import 'package:flutter/foundation.dart';

/// Where a series' theme tune streams from: the audio file the user's own
/// media server stores for a show (Plex `theme`, Jellyfin `ThemeSongs`).
@immutable
class ThemeAudioSource {
  const ThemeAudioSource({required this.uri, this.headers = const {}});

  /// Authenticated: the token is part of the URL (Plex `X-Plex-Token`,
  /// Jellyfin `api_key`/`ApiKey`).
  final Uri uri;
  final Map<String, String> headers;
}
