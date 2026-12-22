import '../database/app_database.dart';
import '../database/download_operations.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../media/media_source_info.dart';
import '../models/download_models.dart';
import '../utils/app_logger.dart';
import '../utils/downloaded_version_match.dart';
import 'download_storage_service.dart';
import 'scrub_preview_source.dart';
import 'stored_scrub_preview.dart';

/// The scrub preview of [item]'s [mediaSource] for the player: the one stored
/// with its download when there is one, else, when [onlineClient] is given
/// (the server is reachable), the server's own, as before.
///
/// Stored previews are read frame by frame from their files, so this answers
/// without loading them; the server's are fetched in full, so a caller keeps
/// this off the path to the first frame.
Future<ScrubPreviewSource?> loadScrubPreviewSource({
  required AppDatabase database,
  required MediaItem item,
  required MediaSourceInfo mediaSource,
  MediaServerClient? onlineClient,
  DownloadStorageService? storage,
}) async {
  try {
    final stored = await _openStored(database, storage ?? DownloadStorageService.instance, item, mediaSource);
    if (stored != null) return stored;
  } catch (e, st) {
    appLogger.w('Stored scrub previews could not be opened', error: e, stackTrace: st);
  }
  return onlineClient?.createScrubPreviewSource(item: item, mediaSource: mediaSource);
}

Future<ScrubPreviewSource?> _openStored(
  AppDatabase database,
  DownloadStorageService storage,
  MediaItem item,
  MediaSourceInfo mediaSource,
) async {
  final serverId = item.serverId;
  if (serverId == null) return null;
  final row = await database.getDownloadedMedia(item.globalKey);
  if (row == null || row.status != DownloadStatus.completed.index) return null;
  // Only the previews of the version being played describe it.
  if (!downloadedVersionMatches(
    row,
    requestedMediaIndex: mediaSource.mediaIndex,
    requestedMediaSourceId: mediaSource.mediaSourceId,
  )) {
    return null;
  }

  Future<ScrubPreviewSource?> openPart(int partIndex) async {
    final stored = row.storedPartPath(partIndex);
    if (stored == null) return null;
    final dir = await storage.getPreviewsDirectory(
      stored,
      serverId: ServerId(serverId),
      ratingKey: row.ratingKey,
      partIndex: partIndex,
    );
    return StoredScrubPreview.open(dir);
  }

  // A stacked version previews every file, as the online one does; a file
  // whose previews were not stored shows no frames.
  final timeline = mediaSource.partTimeline;
  if (timeline != null) {
    final sources = [for (var index = 0; index < timeline.parts.length; index++) await openPart(index)];
    if (sources.every((source) => source == null)) return null;
    return StackedScrubPreviewSource(timeline: timeline, sources: sources);
  }
  return openPart(mediaSource.partIndex ?? 0);
}
