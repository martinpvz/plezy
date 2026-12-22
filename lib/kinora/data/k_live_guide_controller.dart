import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../providers/multi_server_provider.dart';
import '../../utils/live_tv_grouping.dart';
import '../livetv/live_clock.dart';
import '../livetv/live_schedule.dart';

/// The chips of the Live TV page: which channels the guide lists.
enum KLiveCategory { all, favorites, movies, series, source }

/// A channel with the programme airing on it.
typedef KLiveAiring = ({LiveTvChannel channel, LiveTvProgram program});

/// What the Live TV page knows and when it asks, the same on the phone, the
/// tablet and the TV: one controller behind both views, which only render it.
///
/// It owns
/// - the schedule window ([schedule]: one window of the next hours, indexed per
///   channel, plus the DVR's grabs) and its loading: one load at a time however
///   often it is asked, an explicit [retry] that asks once, and nothing that
///   asks again by itself after a failure;
/// - the one clock ([now], in epoch seconds, read from the injectable
///   `clock`) and the one periodic tick that moves it: the hero, the preview
///   and the "live now" cards follow the airing programme because the tick (and
///   the arrival of late data) tells the views, and the window moves forward
///   when the clock drifts past it. The timer runs only while a view listens
///   and the page is [active] (visible, app in the foreground);
/// - the airing resolution ([airingOn], the shared pure [liveTvAiringAt]), and
///   the filters over it ([category], [visibleChannels]);
/// - the profile: when it changes ([adoptProfile]) everything loaded is dropped
///   and an answer that was on its way never shows.
///
/// The channel list itself (and the favourites) is loaded by `LiveTvScreen`,
/// once, for both layouts; the views hand it here ([setChannels]).
class KLiveGuideController extends ChangeNotifier {
  KLiveGuideController({
    required this.multiServer,
    DateTime Function()? clock,
    this.tickInterval = const Duration(seconds: 30),
  }) : _clock = clock ?? kLiveNow {
    schedule = KLiveSchedule(clock: _clock);
    _now = ValueNotifier<int>(_epoch());
    schedule.addListener(_onSchedule);
  }

  final MultiServerProvider multiServer;

  /// The period of the one timer behind the clock.
  final Duration tickInterval;
  final DateTime Function() _clock;

  /// The window of programmes and the DVR's grabs.
  late final KLiveSchedule schedule;
  late final ValueNotifier<int> _now;

  List<LiveTvChannel> _channels = const [];
  List<LiveTvChannel>? _given;
  String? _profileId;
  bool _profileKnown = false;
  Timer? _timer;
  bool _active = true;
  bool _disposed = false;
  int _airing = 0;
  Future<void>? _load;
  KLiveCategory _category = KLiveCategory.all;
  String? _sourceKey;

  int _epoch() => _clock().millisecondsSinceEpoch ~/ 1000;

  // ----------------------------------------------------------------- clock ---

  /// The current time in epoch seconds; moves on the tick, on [refresh] and
  /// when the page resumes.
  ValueListenable<int> get now => _now;
  int get nowEpoch => _now.value;

  /// Whether the periodic timer is running (tests).
  @visibleForTesting
  bool get ticking => _timer != null;

  /// Whether the page is on screen and the app in the foreground. The timer
  /// stops while it is not.
  bool get active => _active;

  /// Opens or closes the page's gates (a hidden tab, a backgrounded app).
  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    _syncTimer();
  }

  /// The page came back (tab selected, app resumed): catches the clock up,
  /// and, unless it is only a tab switch, re-reads the DVR's grabs.
  void resume({bool refreshGrabs = true}) {
    setActive(true);
    tick();
    if (refreshGrabs) unawaited(this.refreshGrabs());
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _syncTimer();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _syncTimer();
  }

  void _syncTimer() {
    final want = !_disposed && _active && hasListeners;
    if (want && _timer == null) {
      _timer = Timer.periodic(tickInterval, (_) => tick());
    } else if (!want && _timer != null) {
      _timer!.cancel();
      _timer = null;
    }
  }

  /// One step of the clock: moves [now], tells the views when a channel's
  /// airing programme changed, and moves the schedule window forward when the
  /// clock drifted past it. Runs on the timer; public for a page that
  /// resumes.
  void tick() {
    if (_disposed) return;
    _now.value = _epoch();
    _syncAiring(notify: true);
    if (!schedule.loading && _channels.isNotEmpty && schedule.needsReanchor()) {
      unawaited(_ask(reanchor: true));
    }
  }

  // --------------------------------------------------------------- airing ---

  /// The programme airing on [channel] now, null when none (or when its
  /// programmes have no times).
  LiveTvProgram? airingOn(LiveTvChannel channel) => liveTvAiringAt(schedule.programsFor(channel), nowEpoch);

  /// The next programme to begin on [channel].
  LiveTvProgram? nextOn(LiveTvChannel channel) => liveTvNextAfter(schedule.programsFor(channel), nowEpoch);

  /// [channels] that have a programme airing, with it, in order.
  List<KLiveAiring> airingNow(Iterable<LiveTvChannel> channels) => [
    for (final channel in channels)
      if (airingOn(channel) case final program?) (channel: channel, program: program),
  ];

  int _airingSignature() => Object.hashAll([for (final c in _channels) identityHashCode(airingOn(c))]);

  /// Remembers which programme airs on each channel; true when it changed.
  bool _syncAiring({bool notify = false}) {
    final signature = _airingSignature();
    if (signature == _airing) return false;
    _airing = signature;
    if (notify) notifyListeners();
    return true;
  }

  void _onSchedule() {
    if (_disposed) return;
    _syncAiring();
    notifyListeners();
  }

  // -------------------------------------------------------------- channels ---

  /// The channels the page lists (every loaded one): the first time there are
  /// some the schedule is asked; after that the loaded programmes are only
  /// re-indexed for the new list.
  void setChannels(List<LiveTvChannel> channels) {
    if (_disposed || identical(channels, _given)) return;
    _given = channels;
    _channels = channels;
    if (channels.isNotEmpty && !schedule.loadedOnce && _load == null) {
      unawaited(_ask());
    } else {
      schedule.reindex(channels);
      _syncAiring();
    }
  }

  /// The active profile; when it changes, what was loaded is dropped (the old
  /// profile's programmes never show, and its answers in flight are ignored)
  /// and the channels are forgotten until the page hands over the new ones.
  void adoptProfile(String? profileId) {
    if (_disposed) return;
    final first = !_profileKnown;
    final changed = _profileId != profileId;
    _profileKnown = true;
    _profileId = profileId;
    if (first || !changed) return;
    _load = null;
    _given = null;
    _channels = const [];
    _category = KLiveCategory.all;
    _sourceKey = null;
    schedule.reset();
  }

  // --------------------------------------------------------------- loading ---

  Future<void> _ask({bool reanchor = false}) {
    final inFlight = _load;
    if (inFlight != null) return inFlight;
    late final Future<void> load;
    load = schedule.load(multiServer, _channels, reanchor: reanchor).whenComplete(() {
      if (identical(_load, load)) _load = null;
    });
    _load = load;
    return load;
  }

  /// Whether the last load found every server down.
  bool get failed => schedule.failed;

  /// The load failed and there is no guide to fall back on: the page shows
  /// the error with Retry ([retry]) instead of channels with no programmes. A
  /// failed refresh of a loaded guide keeps showing it.
  bool get guideFailed => schedule.failed && !schedule.hasPrograms;

  /// Asks again, once: the one explicit ask after a failure (and the page's
  /// pull to refresh). However often it is called while a load runs, one load
  /// runs. The window moves to now.
  Future<void> retry() async {
    await _ask(reanchor: true);
    if (_disposed) return;
    _now.value = _epoch();
    _syncAiring(notify: true);
  }

  /// Re-reads only the DVR's grabs (after scheduling or cancelling one, and
  /// when the page resumes).
  Future<void> refreshGrabs() => schedule.refreshGrabs(multiServer);

  // ------------------------------------------------------------- categories ---

  /// The chip the user picked (favourites is the screen's own filter: see
  /// [effectiveCategory]).
  KLiveCategory get category => _category;
  String? get sourceKey => _sourceKey;

  /// The chip that shows as selected: [KLiveCategory.favorites] while the
  /// screen's favourites filter is on.
  KLiveCategory effectiveCategory({required bool favoritesOnly}) => favoritesOnly ? KLiveCategory.favorites : _category;

  void select(KLiveCategory category, {String? sourceKey}) {
    if (_category == category && _sourceKey == sourceKey) return;
    _category = category;
    _sourceKey = sourceKey;
    notifyListeners();
  }

  /// Back to every channel (a guide search jumped to a channel the chip hides).
  void showAll() => select(KLiveCategory.all);

  static bool isMovie(LiveTvProgram? p) => p != null && p.type == 'movie';
  static bool isSeries(LiveTvProgram? p) =>
      p != null && (p.grandparentTitle != null || p.type == 'episode' || p.type == 'show');

  /// Whether a channel of [base] is airing a movie / a series.
  bool anyAiringMovie(Iterable<LiveTvChannel> base) => base.any((c) => isMovie(airingOn(c)));
  bool anyAiringSeries(Iterable<LiveTvChannel> base) => base.any((c) => isSeries(airingOn(c)));

  /// The channels the guide lists: [base] (already narrowed by the favourites
  /// filter) cut by the chip.
  List<LiveTvChannel> visibleChannels(List<LiveTvChannel> base, {required bool favoritesOnly}) {
    return switch (effectiveCategory(favoritesOnly: favoritesOnly)) {
      KLiveCategory.all || KLiveCategory.favorites => base,
      KLiveCategory.movies => [
        for (final c in base)
          if (isMovie(airingOn(c))) c,
      ],
      KLiveCategory.series => [
        for (final c in base)
          if (isSeries(airingOn(c))) c,
      ],
      KLiveCategory.source => [
        for (final c in base)
          if (liveTvChannelSourceKey(c) == _sourceKey) c,
      ],
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    schedule.removeListener(_onSchedule);
    schedule.dispose();
    _now.dispose();
    super.dispose();
  }
}
