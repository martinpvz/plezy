import 'dart:io' show Platform;

import '../kinora/detail/detail_trailer.dart';
import '../media/media_backend.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../media/media_version.dart';
import '../media/primary_trailer.dart';
import '../models/transcode_quality_preset.dart';
import '../utils/app_logger.dart';
import '../utils/connectivity_link_type.dart';
import '../utils/session_identifier.dart';
import 'connectivity_probe.dart';
import 'playback_initialization_types.dart';
import 'settings_service.dart';

/// The muted trailer the phone detail hero plays over its backdrop: which
/// extra it is and where it streams from.
class TrailerPreview {
  TrailerPreview._();

  /// The ceiling for a preview stream: 1080p at 8 Mbps. A file that fits
  /// under it plays as it is; anything larger is transcoded down to it.
  static const TranscodeQualityPreset quality = TranscodeQualityPreset.p1080_8mbps;

  /// A clip that is not marked as a trailer only stands in for one when it is
  /// short: a 40-minute making-of is not a preview.
  static const Duration longestStandIn = Duration(minutes: 6);

  /// The extra to preview for [parent] (a movie or a show; nothing else has
  /// one): its trailer ([primaryTrailer]), else the first short playable clip.
  static MediaItem? pick(MediaItem parent, List<MediaItem>? extras) {
    if (extras == null || extras.isEmpty || (!parent.isMovie && !parent.isShow)) return null;
    final trailer = primaryTrailer(parent, extras);
    if (trailer != null) return trailer;
    for (final extra in extras) {
      if (!extra.kind.isVideo) continue;
      final duration = extra.durationMs;
      if (duration == null || duration <= longestStandIn.inMilliseconds) return extra;
    }
    return null;
  }

  /// Whether the [TrailerAutoplay] setting lets a trailer start right now.
  /// "Wi-Fi only" asks the platform for the link type; anything it cannot
  /// vouch for (cellular, unknown) reads as no.
  static Future<bool> allowedNow({TrailerAutoplay? setting}) async {
    final mode = setting ?? SettingsService.instanceOrNull?.read(SettingsService.trailerAutoplay);
    switch (mode ?? TrailerAutoplay.always) {
      case TrailerAutoplay.never:
        return false;
      case TrailerAutoplay.always:
        return true;
      case TrailerAutoplay.wifiOnly:
        return (await ConnectivityProbe.check()).hasWifiOrEthernet;
    }
  }

  /// Where [trailer] plays from, through the same negotiation the player
  /// uses ([MediaServerClient.getPlaybackInitialization]) capped at
  /// [quality]: the file itself when it fits and the inline player can take
  /// it ([directPlayable]), otherwise a server transcode (HLS). Null when
  /// there is nothing this player could show; never throws.
  static Future<KTrailerSource?> resolve({
    required MediaServerClient client,
    required MediaItem trailer,
    bool? applePlayer,
  }) async {
    try {
      return await resolveOrThrow(client: client, trailer: trailer, applePlayer: applePlayer);
    } catch (e) {
      appLogger.d('Trailer preview unavailable', error: e);
      return null;
    }
  }

  /// [resolve] that lets a failed request throw, so a caller can tell "the
  /// server could not be asked" from "there is nothing this player could
  /// show" (null).
  static Future<KTrailerSource?> resolveOrThrow({
    required MediaServerClient client,
    required MediaItem trailer,
    bool? applePlayer,
  }) async {
    final apple = applePlayer ?? (Platform.isIOS || Platform.isMacOS);
    var result = await client.getPlaybackInitialization(_options(trailer));
    if (!result.isTranscoding && !directPlayable(result.selectedVersion, applePlayer: apple)) {
      // Only Plex can be told to transcode a file it would hand over as is.
      if (client.backend != MediaBackend.plex) return null;
      result = await client.getPlaybackInitialization(_options(trailer, forceTranscode: true));
      if (!result.isTranscoding) return null;
    }
    final url = result.videoUrl;
    final uri = url == null || url.isEmpty ? null : Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    return KTrailerSource(
      uri: uri,
      headers: Map<String, String>.of(client.streamHeaders),
      isHls: result.isTranscoding && uri.path.toLowerCase().endsWith('.m3u8'),
    );
  }

  static PlaybackInitializationOptions _options(MediaItem trailer, {bool forceTranscode = false}) =>
      PlaybackInitializationOptions(
        metadata: trailer,
        selectedMediaIndex: 0,
        qualityPreset: quality,
        // Plex only transcodes for a caller that names its session.
        sessionIdentifier: generateSessionIdentifier(),
        transcodeSessionId: generateSessionIdentifier(),
        forceTranscode: forceTranscode,
      );

  static const Set<String> _directCodecs = {'h264', 'avc', 'avc1', 'hevc', 'h265'};
  static const Set<String> _directContainers = {'mp4', 'm4v', 'mov'};
  static const Set<String> _androidContainers = {'mkv', 'matroska', 'webm', 'mpegts', 'ts'};

  /// Whether the inline player can be handed [version]'s file as it is: an
  /// ordinary H.264/HEVC file in a container the platform's player reads, no
  /// taller than 1080p. Unknown codec or container is given the benefit of
  /// the doubt (a file that then fails to open leaves the backdrop in place).
  static bool directPlayable(MediaVersion? version, {required bool applePlayer}) {
    if (version == null) return true;
    final height = version.height;
    if (height != null && height > 1088) return false;
    final codec = version.videoCodec?.toLowerCase();
    if (codec != null && codec.isNotEmpty && !_directCodecs.contains(codec)) return false;
    // Jellyfin reports a comma-separated family ("mov,mp4,m4a,3gp,3g2,mj2").
    final containers = (version.container ?? '')
        .toLowerCase()
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty);
    if (containers.isEmpty) return true;
    return containers.any((c) => _directContainers.contains(c) || (!applePlayer && _androidContainers.contains(c)));
  }
}
