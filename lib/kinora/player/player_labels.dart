import '../../media/media_item.dart';
import '../../utils/formatters.dart';

/// "Serie · T1 E3" above the title in the player, or null for a movie.
String? playerEpisodeLine(MediaItem item) {
  final season = item.parentIndex;
  final episode = item.index;
  final show = item.grandparentTitle;
  final numbers = season != null && episode != null ? seasonEpisodeCode(season, episode) : null;
  final parts = [?show, ?numbers];
  return parts.isEmpty ? null : parts.join(' · ');
}
