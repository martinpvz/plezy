import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../i18n/strings.g.dart';
import '../../media/library_query.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_library.dart';
import '../../utils/app_logger.dart';
import '../channels/channel_availability.dart';
import '../channels/channel_source.dart';
import 'k_library_browse_controller.dart' show withoutHiddenLibraries;

/// When and how the Home "Canales" row asks for its channels, the same on the
/// phone and the TV: one controller behind both rows.
///
/// A view hands it what it currently sees ([sync]: the libraries, the keys
/// the profile hid, the active profile) and it decides whether anything has
/// to be asked: it binds the [repository] to the profile (so the previous
/// profile's channels are gone before the new one's are requested), drops the
/// hidden libraries by the one shared rule ([withoutHiddenLibraries]), waits
/// [startDelay] on the first ask so Home paints first, and loads again only
/// when the set changed. Nothing asks by itself after a failure: [retry] is
/// the one explicit ask.
///
/// The channels themselves stay in the repository ([channels]); the row
/// listens to them there.
class KChannelsHomeController {
  KChannelsHomeController({required this.repository, this.startDelay = const Duration(milliseconds: 600)});

  final KChannelsRepository repository;

  /// Home paints and settles before the first channel request goes out.
  final Duration startDelay;

  /// The user's channels; null while unknown (and right after a profile
  /// switch), empty when there are none.
  ValueListenable<List<KChannelSummary>?> get channels => repository.channels;

  String? _signature;
  Timer? _start;
  bool _disposed = false;
  bool _asking = false;
  ({List<MediaLibrary> libraries, KChannelClientFor clientFor, KAvailabilitySourceFactory? availability})? _last;

  /// Loads the channels for what the view sees now; a no-op when it is what
  /// was last asked for. [libraries] is every library of the user, hidden
  /// ones included: they are dropped here. [fromBuild] when called inside a
  /// widget's build.
  void sync({
    required List<MediaLibrary> libraries,
    required Set<String> hiddenLibraryKeys,
    required String? profileId,
    required KChannelClientFor clientFor,
    KAvailabilitySourceFactory? availability,
    bool fromBuild = false,
  }) {
    // The repository's state is the active profile's alone (a kids profile
    // sees other titles and other progress): it is emptied before the new
    // profile's libraries are asked.
    repository.adoptProfile(profileId, fromBuild: fromBuild);
    final signature = [
      profileId ?? '',
      libraries.map((l) => '${l.globalKey}@${l.updatedAt ?? 0}').join('|'),
      (hiddenLibraryKeys.toList()..sort()).join('|'),
    ].join('#');
    // Kept up to date even when nothing is asked: [retry] uses the clients
    // of the latest build.
    _last = (
      libraries: withoutHiddenLibraries(libraries, hiddenLibraryKeys),
      clientFor: clientFor,
      availability: availability,
    );
    if (signature == _signature) return;
    final first = _signature == null;
    _signature = signature;
    _start?.cancel();
    if (first && startDelay > Duration.zero) {
      _start = Timer(startDelay, _load);
    } else {
      // Not from inside build: the repository notifies as it starts.
      scheduleMicrotask(_load);
    }
  }

  void _load({bool force = false}) {
    final last = _last;
    if (_disposed || last == null) return;
    unawaited(
      repository
          .load(libraries: last.libraries, clientFor: last.clientFor, availability: last.availability, force: force)
          .catchError((Object e) => appLogger.d('Channels: load failed', error: e)),
    );
  }

  /// Asks again, past the caches: one load however often it is called while
  /// one runs.
  void retry() {
    if (_disposed || _asking || _last == null) return;
    _asking = true;
    final last = _last!;
    unawaited(
      repository
          .load(libraries: last.libraries, clientFor: last.clientFor, availability: last.availability, force: true)
          .catchError((Object e) => appLogger.d('Channels: retry failed', error: e))
          .whenComplete(() => _asking = false),
    );
  }

  void dispose() {
    _disposed = true;
    _start?.cancel();
  }
}

/// A channel's page, the same on the phone and the TV: its four shelves
/// (recently added, in progress, movies, shows), each loaded once, the
/// "see all" pager behind each, and what to show while it all arrives.
///
/// A shelf that cannot load is left out, as before, but now it is known to
/// have failed ([failed]) and [retry] asks for it once, past the repository's
/// cache. Nothing asks again by itself. The page belongs to the profile that
/// opened it: when the repository moves to another profile, the shelves are
/// forgotten and nothing more is asked ([isStale]); an answer that was on its
/// way is dropped.
class KChannelPageController extends ChangeNotifier {
  KChannelPageController({required this.summary, required this.repository, required this.clientFor})
    : _epoch = repository.profileEpoch.value {
    repository.profileEpoch.addListener(_onProfile);
  }

  /// The rows of the page, top to bottom.
  static const List<KChannelShelfKind> order = [
    KChannelShelfKind.recentlyAdded,
    KChannelShelfKind.continueWatching,
    KChannelShelfKind.movies,
    KChannelShelfKind.shows,
  ];

  final KChannelSummary summary;
  final KChannelsRepository repository;
  final KChannelClientFor clientFor;

  final int _epoch;
  bool _stale = false;
  bool _disposed = false;
  final Map<KChannelShelfKind, KChannelShelf> _shelves = {};
  final Map<KChannelShelfKind, MediaHub> _hubs = {};
  final Set<KChannelShelfKind> _loading = {};
  final Map<KChannelShelfKind, KChannelPager> _pagers = {};

  /// The repository moved to another profile: this page's shelves are gone.
  bool get isStale => _stale;

  /// [kind]'s answer arrived (an empty or failed one counts).
  bool isLoaded(KChannelShelfKind kind) => _shelves.containsKey(kind);

  /// Every row answered.
  bool get allLoaded => _shelves.length == order.length;

  /// [kind] is being asked for.
  bool isLoading(KChannelShelfKind kind) => _loading.contains(kind);

  /// [kind] answered with something missing (a selection did not answer).
  /// [retry] asks again.
  bool failed(KChannelShelfKind kind) => _shelves[kind]?.failed ?? false;

  /// [kind]'s titles, null until it answered.
  KChannelShelf? shelfOf(KChannelShelfKind kind) => _shelves[kind];

  /// The rows that have titles, in page order.
  List<KChannelShelfKind> get shown => [
    for (final kind in order)
      if (_hubs.containsKey(kind)) kind,
  ];

  /// [kind]'s row as a hub (the same instance until it is loaded again); null
  /// while it has no titles.
  MediaHub? hubOf(KChannelShelfKind kind) => _hubs[kind];

  static String titleOf(KChannelShelfKind kind) => switch (kind) {
    KChannelShelfKind.recentlyAdded => t.kinoraChannels.recentlyAdded,
    KChannelShelfKind.continueWatching => t.kinoraChannels.continueWatching,
    KChannelShelfKind.movies => t.kinoraChannels.movies,
    KChannelShelfKind.shows => t.kinoraChannels.shows,
  };

  /// Asks for [kind] when nothing has and nothing is on its way. Safe to call
  /// from every view that shows the row.
  void ensureLoaded(KChannelShelfKind kind) {
    if (_stale || _disposed || isLoaded(kind) || _loading.contains(kind)) return;
    unawaited(_load(kind));
  }

  /// [ensureLoaded] for every row.
  void ensureAllLoaded() {
    for (final kind in order) {
      ensureLoaded(kind);
    }
  }

  /// Asks again for every row that failed: one request per row, however often
  /// it is called while they run.
  void retry() {
    if (_stale || _disposed) return;
    for (final kind in order) {
      if (failed(kind) && !_loading.contains(kind)) unawaited(_load(kind, force: true));
    }
  }

  Future<void> _load(KChannelShelfKind kind, {bool force = false}) async {
    _loading.add(kind);
    var shelf = const KChannelShelf(items: [], more: false, failed: true);
    try {
      shelf = await repository.shelf(summary, kind, clientFor, force: force);
    } catch (e) {
      // A row that cannot load is left out; the others still show.
      appLogger.d('Channels: ${kind.name} failed for ${summary.channel.id}', error: e);
    }
    if (_disposed || _stale || _epoch != repository.profileEpoch.value) return;
    _loading.remove(kind);
    _shelves[kind] = shelf;
    if (shelf.items.isEmpty) {
      _hubs.remove(kind);
    } else {
      _hubs[kind] = MediaHub(
        id: 'kinora.channel.${summary.channel.id}.${kind.name}',
        title: titleOf(kind),
        type: switch (kind) {
          KChannelShelfKind.movies => 'movie',
          KChannelShelfKind.shows => 'show',
          _ => 'mixed',
        },
        items: shelf.items,
        size: shelf.items.length,
        more: shelf.more,
      );
    }
    notifyListeners();
  }

  /// "See all" of [kind]: titles [start] .. [start] + [size] of the row, read
  /// a page at a time from one pager, so a grid that asks page after page
  /// gets them contiguously and downloads nothing it did not scroll to.
  Future<LibraryPage<MediaItem>> loadPage(KChannelShelfKind kind, int start, int size) =>
      (_pagers[kind] ??= repository.pager(summary, kind, clientFor)).page(start, size);

  void _onProfile() {
    if (_epoch == repository.profileEpoch.value || _stale) return;
    _stale = true;
    _shelves.clear();
    _hubs.clear();
    _loading.clear();
    _pagers.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    repository.profileEpoch.removeListener(_onProfile);
    super.dispose();
  }
}
