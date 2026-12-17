import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../utils/formatters.dart';
import '../../detail/detail_traits.dart';
import '../../resume_progress.dart';

/// A small label over the TV hero while the top bar has focus ("Recién
/// agregada", "N.º 2 en tu servidor"), derived from real data only.
class KTvHeroTag {
  const KTvHeroTag(this.label, {required this.rank});

  final String label;

  /// The Top 10 rank (a star glyph) rather than the "new" plus.
  final bool rank;
}

/// What the TV Home shows about a title, and how it words it. Pure: every
/// clock and server value is passed in, so it is testable without a screen.
abstract final class KTvHomeInfo {
  /// How long an item counts as "recently added".
  static const Duration recent = Duration(days: 14);

  /// Whether [item] was added to the server within [recent]. Plex and Jellyfin
  /// both report `addedAt` in epoch seconds (a millisecond value is accepted).
  static bool isRecentlyAdded(MediaItem item, {DateTime? now}) {
    var added = item.addedAt;
    if (added == null || added <= 0) return false;
    if (added > 100000000000) added ~/= 1000;
    final age = (now ?? DateTime.now()).difference(DateTime.fromMillisecondsSinceEpoch(added * 1000));
    // A little clock skew into the future still counts.
    return age <= recent && age > const Duration(days: -1);
  }

  /// The rank of [item] in the Top 10 ([top10] in order), 1-based; an episode
  /// ranks as its series. Null when it is not in it.
  static int? rankIn(MediaItem item, Iterable<MediaItem> top10) {
    final series = item.seriesGlobalKey;
    var rank = 1;
    for (final candidate in top10) {
      final key = candidate.globalKey;
      if (key == item.globalKey || (series != null && key == series)) return rank;
      rank++;
    }
    return null;
  }

  /// The tags of the hero, in order: new, then the Top 10 rank.
  static List<KTvHeroTag> tagsFor(MediaItem item, {int? rank, DateTime? now}) => [
    if (isRecentlyAdded(item, now: now))
      KTvHeroTag(item.isEpisode ? t.tvHome.tagNewEpisode : t.tvHome.tagNew, rank: false),
    if (rank != null) KTvHeroTag(t.tvHome.tagRank(rank: rank.toString()), rank: true),
  ];

  /// The small caps line over the title: only what is true. Null: none.
  static String? eyebrowFor(MediaItem item, {DateTime? now}) {
    if (isRecentlyAdded(item, now: now)) {
      return item.isEpisode ? t.tvHome.eyebrowNewEpisode : t.tvHome.eyebrowNew;
    }
    if (item.hasResumeProgress) return t.tvHome.eyebrowContinue;
    return null;
  }

  /// Type, genre, year and length: "Película · Misterio · 2024 · 2h 8m". The
  /// rating and the quality badges follow it as widgets.
  static List<String> metaParts(MediaItem item) {
    final duration = item.durationMs;
    final length = duration == null || duration <= 0 ? null : formatDurationTextual(duration);
    if (item.isEpisode) {
      final season = item.parentIndex;
      final episode = item.index;
      return [
        t.discover.tvShow,
        if (season != null && episode != null) t.tvHome.episodeShort(season: '$season', episode: '$episode'),
        if (item.title case final title? when title.isNotEmpty) title,
        ?length,
      ];
    }
    final seasons = item.isShow ? item.childCount : null;
    return [
      item.isMovie ? t.discover.movie : t.discover.tvShow,
      ...?item.genres?.take(1),
      if (item.year case final year?) '$year',
      if (seasons != null && seasons > 0) t.kinoraDetail.seasonCount(n: seasons) else ?length,
    ];
  }

  /// The quality flags of the file behind [item] that the hero shows: 4K, HDR
  /// or Dolby Vision and Atmos / surround. Subtitles and accessibility flags
  /// stay on the detail page.
  static KMediaTraits heroTraits(MediaItem item) {
    final all = KMediaTraits.of(item);
    return KMediaTraits(
      is4k: all.is4k,
      hdr: all.hdr,
      dolbyVision: all.dolbyVision,
      atmos: all.atmos,
      channels: all.channels,
    );
  }

  /// "21 min" / "1 h 05 min".
  static String timeLabel(int milliseconds) {
    final minutes = (milliseconds / 60000).ceil().clamp(1, 1 << 30);
    if (minutes < 60) return t.tvHome.minutes(minutes: '$minutes');
    return t.tvHome.hoursMinutes(hours: '${minutes ~/ 60}', minutes: (minutes % 60).toString().padLeft(2, '0'));
  }

  /// The two lines under a Continue Watching card: the show (or movie) title
  /// and "T1 · E3 · Quedan 21 min" / "Quedan 48 min". The second is null when
  /// there is nothing true to say.
  static ({String title, String? detail}) continueCaption(MediaItem item) {
    final parts = <String>[];
    final season = item.parentIndex;
    final episode = item.index;
    if (item.isEpisode && season != null && episode != null) {
      parts.add(t.tvHome.episodeShort(season: '$season', episode: '$episode'));
    }
    final duration = item.durationMs;
    if (item.hasResumeProgress && duration != null) {
      parts.add(t.tvHome.timeLeft(time: timeLabel(duration - (item.viewOffsetMs ?? 0))));
    } else if (item.isEpisode) {
      parts.add(t.kinoraHome.nextEpisode);
    } else if (duration != null && duration > 0) {
      parts.add(timeLabel(duration));
    }
    return (title: item.displayTitle, detail: parts.isEmpty ? null : parts.join(' · '));
  }
}
