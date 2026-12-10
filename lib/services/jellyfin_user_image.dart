import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../connection/connection.dart';
import '../utils/app_version.dart';
import '../utils/device_identity.dart';
import 'jellyfin_auth_header.dart';

/// Sets the Jellyfin user's profile picture from [png] bytes. Throws on any
/// failure; callers keep the local avatar and surface a non-blocking error.
typedef JellyfinAvatarUploader = Future<void> Function(JellyfinConnection connection, Uint8List png);

/// `POST /Users/{userId}/Images/Primary` with the base64 text of the image as
/// the body and the image's own `Content-Type` (Jellyfin's contract for user
/// pictures: the server base64-decodes the stream).
///
/// The legacy route is used rather than 10.9's `/UserImage?userId=` for the
/// same reason [jellyfinUserImageUrl] reads `/Users/{id}/Images/Primary`: the
/// app declares no minimum server version, and upstream still routes the legacy
/// shape on every release through 12.0-dev ("kept for backwards compatibility").
/// It is also the one shape Emby understands, though the avatar screen only
/// offers this for Jellyfin.
///
/// Auth is the same `Authorization: MediaBrowser …, Token="…"` + `X-Emby-Token`
/// pair `JellyfinClient.create` sends. Endpoints are tried in the connection's
/// own order (active one first); an HTTP answer ends the attempt (a rejected
/// upload will be rejected by every endpoint of the same server), only a
/// transport error moves on to the next one.
Future<void> uploadJellyfinUserImage(
  JellyfinConnection connection,
  Uint8List png, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final identity = await DeviceIdentityService.resolve();
  final version = (await AppVersion.current()).versionOrUnknown;
  final headers = {
    'Authorization': buildJellyfinAuthHeader(
      clientName: jellyfinClientName(identity),
      clientVersion: version,
      deviceName: jellyfinDeviceName(identity),
      deviceId: connection.deviceId,
      accessToken: connection.accessToken,
    ),
    'X-Emby-Token': connection.accessToken,
    'Content-Type': 'image/png',
  };
  final body = base64Encode(png);
  final http.Client httpClient = client ?? http.Client();
  try {
    final bases = <String>{connection.baseUrl, ...connection.baseUrls}.where((b) => b.isNotEmpty);
    Object? lastError;
    for (final base in bases) {
      final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
      final uri = Uri.parse('$root/Users/${Uri.encodeComponent(connection.userId)}/Images/Primary');
      final http.Response response;
      try {
        response = await httpClient.post(uri, headers: headers, body: body).timeout(timeout);
      } catch (e) {
        lastError = e;
        continue;
      }
      if (response.statusCode >= 200 && response.statusCode < 300) return;
      throw http.ClientException('Jellyfin rejected the picture (HTTP ${response.statusCode})');
    }
    throw lastError ?? StateError('No Jellyfin endpoint to upload to');
  } finally {
    if (client == null) httpClient.close();
  }
}
