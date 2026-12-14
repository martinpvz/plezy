import 'dart:async';

import '../detail/detail_trailer.dart';

/// What looking a card's trailer up came to: the [source] to play (null when
/// there is none), and whether a null [source] is a real answer
/// ([definitive]: the title has no trailer this player can show) rather than
/// a failure (the network was down, the server did not answer), which says
/// nothing about the title.
typedef KTrailerLookup = ({KTrailerSource? source, bool definitive});

/// Trailer sources resolved ahead of time, by item key, so that when a card
/// settles the player can open at once.
///
/// * A source (a transcode URL) is kept for [life], and a genuine "no trailer"
///   answer for as long, so a card without one is not asked twice.
/// * A failed lookup is not remembered as "no trailer": it is kept for the
///   short [errorLife] (so the prefetch, the settle and the visibility
///   measurements of one moment share one attempt) and then asked again.
/// * [allowed] (the "Wi-Fi only" setting and the current link) is asked at
///   every [get], not once at fetch time: a source resolved on Wi-Fi is not
///   handed out after the phone moved to mobile data.
class KTrailerSourceCache {
  KTrailerSourceCache({
    required this.allowed,
    this.life = const Duration(minutes: 4),
    this.errorLife = const Duration(seconds: 15),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Whether a trailer may start right now.
  final Future<bool> Function() allowed;
  final Duration life;
  final Duration errorLife;
  final DateTime Function() _now;

  final Map<String, _Entry> _entries = {};

  /// The source of [key], from the cache or from [lookup]; null when there is
  /// none or a trailer may not start now.
  Future<KTrailerSource?> get(String key, Future<KTrailerLookup> Function() lookup) async {
    if (!await allowed()) return null;
    var entry = _entries[key];
    if (entry != null && _expired(entry)) {
      _entries.remove(key);
      entry = null;
    }
    if (entry == null) {
      final fresh = _Entry();
      fresh.future = lookup().catchError((Object _) => (source: null, definitive: false)).then((result) {
        fresh
          ..result = result
          ..at = _now();
        return result;
      });
      _entries[key] = entry = fresh;
    }
    final result = await entry.future;
    // A source resolved before a switch to mobile data is not handed out.
    if (result.source != null && !await allowed()) return null;
    return result.source;
  }

  bool _expired(_Entry entry) {
    final result = entry.result;
    final at = entry.at;
    if (result == null || at == null) return false;
    final keeps = result.source != null || result.definitive ? life : errorLife;
    return _now().difference(at) >= keeps;
  }

  /// Forgets everything (the cards changed).
  void clear() => _entries.clear();
}

class _Entry {
  late Future<KTrailerLookup> future;
  KTrailerLookup? result;
  DateTime? at;
}
