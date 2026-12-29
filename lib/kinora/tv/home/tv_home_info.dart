import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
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
    if (newLabelFor(item, now: now) case final label?) KTvHeroTag(label, rank: false),
    if (rank != null) KTvHeroTag(t.tvHome.tagRank(rank: rank.toString()), rank: true),
  ];

  /// The line under the hero's title: what is worth knowing first, and only when it is true. How much is left of
  /// something started, else that it is new. Null: none.
  static String? highlightFor(MediaItem item, {DateTime? now}) {
    final duration = item.durationMs;
    if (item.hasResumeProgress && duration != null) {
      return formatTimeLeft(_wholeMinutes(duration - (item.viewOffsetMs ?? 0)));
    }
    return newLabelFor(item, now: now);
  }

  /// "Episodio nuevo" / "Recién agregada", or null once it is not new any more.
  static String? newLabelFor(MediaItem item, {DateTime? now}) =>
      !isRecentlyAdded(item, now: now) ? null : (item.isEpisode ? t.tvHome.tagNewEpisode : t.tvHome.tagNew);

  /// The one label a Home card may carry, and only when nothing else on it already says something: started or seen
  /// titles have their bar or their check, a show with episodes left its count.
  /// On a poster ([short]) a film says just "Nueva": the long words would cover it from side to side.
  static String? cardLabelFor(MediaItem item, {bool short = false, DateTime? now}) {
    if (!item.isMovie && !item.isEpisode) return null;
    if (item.hasResumeProgress || item.isWatched) return null;
    final label = newLabelFor(item, now: now);
    return label != null && short && item.isMovie ? t.tvHome.tagNewShort : label;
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
  static KMediaTraits heroTraits(MediaItem item, {int versionIndex = 0}) {
    final all = KMediaTraits.of(item, versionIndex: versionIndex);
    return KMediaTraits(
      is4k: all.is4k,
      hdr: all.hdr,
      dolbyVision: all.dolbyVision,
      atmos: all.atmos,
      channels: all.channels,
    );
  }

  /// Whole minutes, rounded up: 20 min 10 s left reads "21 min".
  static Duration _wholeMinutes(int milliseconds) => Duration(minutes: (milliseconds / 60000).ceil().clamp(1, 1 << 30));

  /// The line under a Continue Watching card: "T1 · E3 · Quedan 21 min" / "Quedan 48 min". The title itself is on the
  /// card. Null when there is nothing true to say.
  static String? continueCaption(MediaItem item) {
    final duration = item.durationMs;
    return _join([
      _episode(item),
      if (item.hasResumeProgress && duration != null)
        formatTimeLeft(_wholeMinutes(duration - (item.viewOffsetMs ?? 0)))
      else if (item.isEpisode)
        t.kinoraHome.nextEpisode
      else
        _length(item),
    ]);
  }

  /// The line under any other wide card: "T1 · E3 · El dique", or a film's length.
  static String? wideCaption(MediaItem item) => _join(item.isEpisode ? [_episode(item), item.title] : [_length(item)]);

  static String? _episode(MediaItem item) {
    final season = item.parentIndex;
    final episode = item.index;
    if (!item.isEpisode || season == null || episode == null) return null;
    return t.tvHome.episodeShort(season: '$season', episode: '$episode');
  }

  static String? _length(MediaItem item) {
    final duration = item.durationMs;
    return duration == null || duration <= 0 ? null : formatRuntime(_wholeMinutes(duration));
  }

  static String? _join(List<String?> parts) {
    final present = [
      for (final part in parts)
        if (part != null && part.isNotEmpty) part,
    ];
    return present.isEmpty ? null : present.join(' · ');
  }

  /// Whether a hub is itself the list of what was just added: "Recién agregada" on each of its cards says nothing.
  static bool isRecentHub(MediaHub hub) {
    final id = (hub.identifier ?? hub.id).toLowerCase();
    return id.contains('recentlyadded') || id.contains('latest') || id.endsWith('.recent');
  }
}
