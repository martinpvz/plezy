import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../search/explore_genres.dart';

/// What the Search empty state shows, the same on the phone and the TV: the
/// genre tiles of the user's libraries and this session's recent queries.
///
/// Genres load once per library set (and again when the set, or the
/// libraries the profile hid, change); a failing library only costs its own
/// genres. Nothing asks again by itself: a view that rebuilds every frame
/// cannot loop; [reload] is the explicit retry. [reset] is the profile
/// switch: it forgets genres and recents and drops a load still in flight,
/// so a late answer for the old profile never shows.
///
/// Recents live in memory only, so they never leak across profiles.
class KSearchExploreController extends ChangeNotifier {
  KSearchExploreController({
    this.maxRecents = 6,
    Future<List<KExploreGenre>> Function({
      required List<MediaLibrary> libraries,
      required Set<String> hiddenLibraryKeys,
      required MediaServerClient? Function(MediaLibrary library) clientFor,
    })?
    loadGenres,
  }) : _loadGenres = loadGenres ?? _defaultLoad;

  static Future<List<KExploreGenre>> _defaultLoad({
    required List<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(MediaLibrary library) clientFor,
  }) => loadExploreGenres(libraries: libraries, hiddenLibraryKeys: hiddenLibraryKeys, clientFor: clientFor);

  final int maxRecents;
  final Future<List<KExploreGenre>> Function({
    required List<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(MediaLibrary library) clientFor,
  })
  _loadGenres;

  final List<String> _recents = [];
  List<KExploreGenre>? _genres;
  String? _signature;
  int _generation = 0;
  bool _loading = false;
  bool _disposed = false;

  ({List<MediaLibrary> libraries, Set<String> hidden, MediaServerClient? Function(MediaLibrary) clientFor})? _last;

  /// The recent queries, newest first.
  List<String> get recents => List.unmodifiable(_recents);

  /// The genre tiles; null until the first load answered.
  List<KExploreGenre>? get genres => _genres;

  bool get isLoadingGenres => _loading;

  // --------------------------------------------------------------- recents ---

  /// Records a query that found something (case-insensitive: the newest
  /// spelling wins, and moves to the front).
  void remember(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _recents.removeWhere((q) => q.toLowerCase() == trimmed.toLowerCase());
    _recents.insert(0, trimmed);
    if (_recents.length > maxRecents) _recents.removeLast();
    notifyListeners();
  }

  void clearRecents() {
    if (_recents.isEmpty) return;
    _recents.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------- genres ---

  /// Loads the genre tiles when the library set ([libraries]) or the hidden
  /// keys differ from what was last loaded; otherwise a no-op. The clients
  /// clients are looked up through [clientFor] at query time, and which
  /// libraries have one is part of the signature: a server that was still
  /// reconnecting loads its genres once it is online.
  void ensureGenres({
    required List<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required MediaServerClient? Function(MediaLibrary library) clientFor,
  }) {
    final signature =
        '${libraries.map((l) => l.globalKey).join('|')}#${(hiddenLibraryKeys.toList()..sort()).join('|')}'
        '#${libraries.map((l) => clientFor(l) == null ? 0 : 1).join()}';
    if (signature == _signature) return;
    _signature = signature;
    _last = (libraries: libraries, hidden: Set.of(hiddenLibraryKeys), clientFor: clientFor);
    unawaited(_load());
  }

  /// Asks again for the genres of the last library set: one load, however
  /// often it is called while one runs.
  void reload() {
    if (_last == null || _loading) return;
    unawaited(_load());
  }

  Future<void> _load() async {
    final last = _last!;
    final generation = ++_generation;
    _loading = true;
    try {
      final genres = await _loadGenres(
        libraries: last.libraries,
        hiddenLibraryKeys: last.hidden,
        clientFor: last.clientFor,
      );
      if (_disposed || generation != _generation) return;
      _genres = genres;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _genres = const [];
    }
    _loading = false;
    notifyListeners();
  }

  // --------------------------------------------------------------- profile ---

  /// The profile is switching: forgets the genres and recents, and drops any
  /// answer still in flight. The next [ensureGenres] loads afresh.
  void reset() {
    _generation++;
    _loading = false;
    _signature = null;
    _last = null;
    _genres = null;
    _recents.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
