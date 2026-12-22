import 'dart:typed_data';

import 'media_item.dart';
import 'media_source_info.dart';

/// The scrub-preview data of one video file, as a server hands it out and a
/// download keeps it: a BIF file (Plex, Emby), or the sprite sheets of one
/// Jellyfin trickplay width with the numbers needed to read them.
class FetchedScrubPreview {
  const FetchedScrubPreview.bif({required Uint8List bytes, this.aspectRatio})
    : bif = bytes,
      trickplay = null,
      sheets = const [];

  const FetchedScrubPreview.trickplay({required TrickplayInfo this.trickplay, required this.sheets, this.aspectRatio})
    : bif = null;

  final Uint8List? bif;
  final TrickplayInfo? trickplay;

  /// Sprite sheets in order, sheet 0 first.
  final List<Uint8List> sheets;

  /// Display aspect ratio of the video (width / height), when the server told.
  final double? aspectRatio;
}

/// A client that can hand out its scrub previews for a download to keep. Kept
/// apart from [MediaServerClient] so a backend without previews, or a test
/// double, need not know about it.
abstract interface class ScrubPreviewDownloadClient {
  /// Fetch the previews of file [partIndex] (0 = the first) of [item]'s
  /// version ([mediaIndex], [mediaSourceId]). Null when the server has none
  /// for it; throws when it could not be asked or answered badly, which says
  /// nothing about whether it has any.
  Future<FetchedScrubPreview?> fetchScrubPreviewForDownload({
    required MediaItem item,
    int mediaIndex = 0,
    String? mediaSourceId,
    int partIndex = 0,
  });
}
