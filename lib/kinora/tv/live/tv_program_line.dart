import '../../../i18n/strings.g.dart';
import '../../../models/livetv_program.dart';
import '../../../utils/formatters.dart';

/// What a programme is, in one line: the guide cell's second one and the end of the preview's time line.
///
/// A live airing "En vivo · 1 h", an episode "T2 E5 · El dique", a film "Película · 1 h 30 min", anything else its
/// length. Where the times are already written ([withLength] false) the length goes and a film says its year. Empty
/// when there is nothing to say.
String kTvProgramLine(LiveTvProgram program, {bool withLength = true}) {
  final minutes = program.durationMinutes;
  final length = withLength && minutes > 0 ? formatDurationTextual(minutes * Duration.millisecondsPerMinute) : null;
  if (program.live == true) return [t.liveTv.airingLive, ?length].join(' · ');
  if (program.grandparentTitle != null || program.type == 'episode') {
    final season = program.parentIndex, episode = program.index;
    final code = episode == null ? null : (season == null ? 'E$episode' : seasonEpisodeCode(season, episode));
    // Without a series name the title is the cell's first line already.
    final title = program.grandparentTitle == null || program.title == program.grandparentTitle ? null : program.title;
    final parts = [?code, if (title != null && title.isNotEmpty) title];
    return parts.isEmpty ? length ?? '' : parts.join(' · ');
  }
  if (program.type == 'movie') {
    final year = withLength ? null : program.year?.toString();
    return [t.common.mediaKind.movie, ?length, ?year].join(' · ');
  }
  return length ?? '';
}
