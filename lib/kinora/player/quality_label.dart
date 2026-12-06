import '../../media/media_item.dart';
import '../../media/media_stream.dart';
import '../../models/transcode_quality_preset.dart';
import '../../utils/resolution_label.dart';

/// Short stream-quality text for the player chip: "4K HDR", "1080p",
/// "4K Dolby Vision"… Built from the selected version's metadata; while
/// transcoding it names the delivered resolution instead (dynamic range is
/// not preserved through a transcode). Returns null when nothing is known.
String? playerQualityLabel(
  MediaItem item, {
  int versionIndex = 0,
  bool isTranscoding = false,
  TranscodeQualityPreset? preset,
}) {
  if (isTranscoding && preset != null && !preset.isOriginal) {
    final h = preset.resolutionHeight;
    return h == null ? null : resolutionDisplayLabel('$h');
  }

  final versions = item.mediaVersions;
  if (versions == null || versions.isEmpty) return null;
  final version = versionIndex >= 0 && versionIndex < versions.length ? versions[versionIndex] : versions.first;

  final raw = version.videoResolution?.trim();
  final res = raw != null && raw.isNotEmpty
      ? resolutionDisplayLabel(raw)
      : switch (resolutionLabelFromDimensions(version.width, version.height)) {
          final String label => resolutionDisplayLabel(label),
          null => null,
        };

  MediaStream? video;
  for (final part in version.parts) {
    for (final stream in part.streams) {
      if (stream.kind == MediaStreamKind.video) {
        video = stream;
        break;
      }
    }
    if (video != null) break;
  }

  final range = video == null
      ? null
      : video.dolbyVision
      ? 'Dolby Vision'
      : video.hdr
      ? 'HDR'
      : null;

  final parts = [?res, ?range];
  return parts.isEmpty ? null : parts.join(' ');
}
