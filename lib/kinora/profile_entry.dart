import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../profiles/profile.dart';
import '../profiles/profile_avatar.dart';
import 'hero_source.dart';
import 'home/home_header.dart';
import 'motion.dart';
import 'settings/avatar_ring.dart';
import 'tokens.dart';

/// The "profile entry" transition on phones: the profile tapped in the picker
/// flies, inside its ring, to the middle of the screen while the profile is
/// bound and Home loads underneath, then lands in Home's header slot.
///
/// One [ProfileEntryFlight] is alive at a time ([current]). It owns an
/// [OverlayEntry] above the root navigator, so it outlives the picker route.
/// Everything that moves is a transform or an opacity; the ring is the
/// picker's own painted ring (no backdrop read) and the photo is the same
/// image provider the picker uses, so nothing decodes during the flight.
///
/// Who talks to it:
/// * the picker calls [begin] on tap, and listens to [pickerFaded] /
///   [tileHidden] to fade its own content and hide the tapped tile;
/// * the switch screen calls [cancel] if the switch fails or is cancelled
///   (the flyer returns to the picker), or [coverUp] once the profile is bound
///   and the picker may leave without being seen;
/// * the Home screen calls [homeSettled] (and registers a probe, see
///   [registerHome]) when its first rows are on screen;
/// * the Home header avatar is wrapped in [KProfileEntryHeaderAvatar] and the
///   cover this layer paints above Home simply fades out (an opaque rect, no
///   layer over Home: Home is neither scaled nor faded, so its text is not
///   re-rasterised during the reveal).
class ProfileEntryFlight extends ChangeNotifier {
  ProfileEntryFlight._(this.profile, this.avatarUrl, this.fromCentre, this.timeout, this.hold, this.cover);

  /// The flight in progress, if any.
  static ProfileEntryFlight? current;

  /// True from tap until the flyer has landed (or returned): the Home header
  /// avatar is not painted meanwhile.
  static final ValueNotifier<bool> headerAvatarHidden = ValueNotifier<bool>(false);

  /// Ring diameter of the picker tile and of the flyer's base size.
  static const double ringSize = 96;
  static const double ringInset = 9;
  static const double centreScale = 1.45;
  static const double centreY = 0.47;

  /// Header slot (lib/kinora/home/home_header.dart): top = viewPadding.top + 6,
  /// right 16.
  static const double slotTop = 6;
  static const double slotRight = 16;

  /// Longest the flyer waits in the header slot for a header photo that is
  /// still loading (see [headerPictureReady]).
  static const Duration headerWait = Duration(milliseconds: 1500);

  static const Cubic flyCurve = Cubic(.2, .9, .25, 1.06);
  static const Cubic landCurve = Cubic(.3, .85, .3, 1);

  static final Map<Object, (String?, bool Function())> _homes = {};

  /// A Home screen registers a probe so a flight that starts after Home
  /// settled (same profile still bound) does not wait for a change.
  static void registerHome(Object owner, String? profileId, bool Function() settled) {
    _homes[owner] = (profileId, settled);
    current?._probeHomes();
  }

  static void unregisterHome(Object owner) => _homes.remove(owner);

  /// Called by Home once [profileId]'s first pass has settled.
  static void homeSettled(String? profileId) {
    final flight = current;
    if (flight == null || profileId == null || flight.profile.id != profileId) return;
    flight.markHomeReady();
  }

  /// The Home header reports whether [profileId]'s photo is fully on screen
  /// (true) or still loading behind its initials (false). A flyer that has
  /// landed stays in the slot, looking exactly like the header, until the
  /// photo is there, so the header never flashes its initials. No report at
  /// all (no header built) means nothing to wait for.
  static void headerPictureReady(String profileId, bool ready) {
    final flight = current;
    if (flight == null || flight.profile.id != profileId || flight._headerReady == ready) return;
    flight._headerReady = ready;
    flight.notifyListeners();
  }

  @visibleForTesting
  static void debugReset() {
    current?._entry?.remove();
    current?._entry = null;
    current = null;
    headerAvatarHidden.value = false;
    _homes.clear();
  }

  final Profile profile;
  final String? avatarUrl;

  /// Painted by the cover instead of plain black: the picker's own background,
  /// so the picker leaves under it without a visible change.
  final Widget? cover;

  /// Centre of the tapped ring, in root overlay coordinates.
  final Offset fromCentre;
  final Duration timeout;
  final Duration hold;

  /// The picker's other content should be faded out (true) or back in.
  final ValueNotifier<bool> pickerFaded = ValueNotifier<bool>(true);

  /// The tapped tile is hidden in the picker while the flyer stands for it.
  final ValueNotifier<bool> tileHidden = ValueNotifier<bool>(true);

  OverlayEntry? _entry;
  bool _homeReady = false;
  bool _timedOut = false;
  bool _coverRequested = false;
  bool _cancelled = false;
  bool _returnToPicker = true;
  bool _finished = false;
  bool? _headerReady;
  ImageStream? _headerImage;
  ImageStreamListener? _headerImageListener;
  final Completer<void> _coverDone = Completer<void>();

  bool get homeReady => _homeReady;
  bool get finished => _finished;

  /// Starts the flight for [profile] from the ring centred at [fromCentre].
  /// Null (and nothing to clean up) under reduced motion or without an
  /// overlay: the caller then does what it did before.
  static ProfileEntryFlight? begin(
    BuildContext context, {
    required Profile profile,
    required String? avatarUrl,
    required Offset fromCentre,
    Widget? cover,
    Duration timeout = const Duration(seconds: 8),
    Duration hold = const Duration(milliseconds: 250),
  }) {
    if (KMotion.reduced(context)) return null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    current?._finish();
    final flight = ProfileEntryFlight._(profile, avatarUrl, fromCentre, timeout, hold, cover);
    current = flight;
    headerAvatarHidden.value = true;
    flight._holdHeaderImage(context);
    flight._entry = OverlayEntry(builder: (_) => _FlightLayer(flight: flight));
    overlay.insert(flight._entry!);
    flight._probeHomes();
    return flight;
  }

  /// Decodes the header's photo now and keeps it alive (a listener makes it a
  /// live image, which a cache trim cannot drop) until the flight is over.
  void _holdHeaderImage(BuildContext context) {
    // The same provider (avatarKey first, snapped cache bucket) the header's
    // ProfileAvatar resolves, so the decode is the one it paints.
    final size = (KGlassAvatarRing.defaultAvatarSize * MediaQuery.devicePixelRatioOf(context)).round();
    final provider = profileAvatarImageProvider(profile, derivedUrl: avatarUrl, cacheSize: size);
    if (provider == null) return;
    // Each call hands the listener its own handle to free.
    final listener = ImageStreamListener((info, _) => info.dispose(), onError: (_, _) {});
    _headerImage = provider.resolve(createLocalImageConfiguration(context))..addListener(listener);
    _headerImageListener = listener;
  }

  void _releaseHeaderImage() {
    final listener = _headerImageListener;
    if (listener != null) _headerImage?.removeListener(listener);
    _headerImage = null;
    _headerImageListener = null;
  }

  void _probeHomes() {
    for (final home in _homes.values) {
      if (home.$1 == profile.id && home.$2()) {
        markHomeReady();
        return;
      }
    }
  }

  /// Home has what it needs to show.
  void markHomeReady() {
    if (_homeReady || _finished) return;
    _homeReady = true;
    notifyListeners();
  }

  /// The profile is bound and the picker is about to leave: the flyer's layer
  /// paints black over everything (the picker's own background) until Home is
  /// revealed. Completes once that cover is opaque.
  Future<void> coverUp() {
    if (_finished) return Future<void>.value();
    _coverRequested = true;
    notifyListeners();
    return _coverDone.future;
  }

  /// The switch failed or was cancelled. With [returnToPicker] the flyer flies
  /// back into its tile; without (the picker is gone) it fades out.
  void cancel({bool returnToPicker = true}) {
    if (_finished || _cancelled) return;
    _cancelled = true;
    _returnToPicker = returnToPicker;
    pickerFaded.value = false;
    notifyListeners();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    if (identical(current, this)) {
      current = null;
      headerAvatarHidden.value = false;
    }
    tileHidden.value = false;
    pickerFaded.value = false;
    if (!_coverDone.isCompleted) _coverDone.complete();
    final entry = _entry;
    _entry = null;
    if (entry != null) {
      // Out of the frame that is building; the layer already paints nothing.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (entry.mounted) entry.remove();
        // One more frame so the layer's builders have unsubscribed (and the
        // header, painted since, holds its photo itself).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _releaseHeaderImage();
          dispose();
        });
        // remove() schedules that frame; an entry that was never mounted
        // would not, and dispose would wait for an unrelated frame.
        WidgetsBinding.instance.ensureVisualUpdate();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    } else {
      _releaseHeaderImage();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    pickerFaded.dispose();
    tileHidden.dispose();
    super.dispose();
  }
}

enum _Stage { flying, centre, landing, returning, done }

class _FlightLayer extends StatefulWidget {
  const _FlightLayer({required this.flight});
  final ProfileEntryFlight flight;

  @override
  State<_FlightLayer> createState() => _FlightLayerState();
}

class _FlightLayerState extends State<_FlightLayer> with TickerProviderStateMixin {
  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    reverseDuration: const Duration(milliseconds: 380),
  );
  late final AnimationController _land = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final AnimationController _arc = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController _cover = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1,
  );

  ProfileEntryFlight get _flight => widget.flight;

  _Stage _stage = _Stage.flying;
  bool _arrived = false;
  bool _holdDone = false;
  bool _arcWanted = false;
  bool _coverStarted = false;
  bool _landed = false;
  Timer? _holdTimer;
  Timer? _timeoutTimer;
  Timer? _headerTimer;

  @override
  void initState() {
    super.initState();
    _fly.addStatusListener(_onFly);
    _land.addStatusListener(_onLand);
    _flight.addListener(_evaluate);
    _timeoutTimer = Timer(_flight.timeout, () {
      _flight._timedOut = true;
      _evaluate();
    });
    _fly.forward();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _timeoutTimer?.cancel();
    _headerTimer?.cancel();
    _flight.removeListener(_evaluate);
    for (final c in [_fly, _land, _arc, _spin, _cover, _reveal, _fade]) {
      c.dispose();
    }
    if (!_flight._finished) _flight._finish();
    super.dispose();
  }

  void _onFly(AnimationStatus status) {
    if (_stage == _Stage.flying && status == AnimationStatus.completed) {
      _stage = _Stage.centre;
      _arrived = true;
      _arcWanted = !_flight._homeReady && !_flight._timedOut;
      _holdTimer = Timer(_flight.hold, () {
        _holdDone = true;
        _evaluate();
      });
      if (_arcWanted) {
        setState(() {});
        _arc.forward();
        _spin.repeat();
      }
    } else if (_stage == _Stage.returning && status == AnimationStatus.dismissed) {
      _end();
    }
    _evaluate();
  }

  void _onLand(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _landed = true;
    if (_flight._headerReady == false) {
      // The header's photo is still loading: hold the flyer in the slot.
      _headerTimer = Timer(ProfileEntryFlight.headerWait, _end);
    } else {
      _end();
    }
  }

  /// The flyer is where it should end: the header shows its own avatar this
  /// frame and this layer paints nothing from now on.
  void _end() {
    if (_stage == _Stage.done) return;
    _stage = _Stage.done;
    _headerTimer?.cancel();
    _spin.stop();
    _reveal.value = 1;
    _flight._finish();
    if (mounted) setState(() {});
  }

  void _evaluate() {
    if (!mounted) return;
    if (_landed && _stage == _Stage.landing) {
      if (_flight._headerReady != false) _end();
      return;
    }
    if (_stage == _Stage.done || _stage == _Stage.landing || _stage == _Stage.returning) return;
    if (_flight._cancelled) {
      _beginReturn();
      return;
    }
    if (_flight._coverRequested && !_coverStarted) {
      _coverStarted = true;
      setState(() {});
      _cover.forward().whenComplete(() {
        if (!_flight._coverDone.isCompleted) _flight._coverDone.complete();
        _evaluate();
      });
    }
    if (!_arrived || !_holdDone || !_coverStarted || !_cover.isCompleted) return;
    if (!(_flight._homeReady || _flight._timedOut)) return;
    _beginLand();
  }

  void _beginLand() {
    _stage = _Stage.landing;
    _holdTimer?.cancel();
    _timeoutTimer?.cancel();
    _arc.reverse();
    _land.forward();
    _reveal.forward();
  }

  void _beginReturn() {
    _stage = _Stage.returning;
    _holdTimer?.cancel();
    _timeoutTimer?.cancel();
    _arc.reverse();
    if (_coverStarted) _cover.reverse();
    if (_flight._returnToPicker) {
      _fly.reverse();
    } else {
      _fade.reverse().whenComplete(_end);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_stage == _Stage.done) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.viewPaddingOf(context);
    final origin = Rect.fromCenter(
      center: _flight.fromCentre,
      width: ProfileEntryFlight.ringSize,
      height: ProfileEntryFlight.ringSize,
    );
    final centre = Offset(size.width / 2, size.height * ProfileEntryFlight.centreY);
    final slot = Rect.fromLTWH(
      size.width - ProfileEntryFlight.slotRight - KGlassAvatarRing.defaultSize,
      pad.top + ProfileEntryFlight.slotTop,
      KGlassAvatarRing.defaultSize,
      KGlassAvatarRing.defaultSize,
    );
    final landScale = KGlassAvatarRing.defaultSize / ProfileEntryFlight.ringSize;
    // The photo is 78/96 of the ring in the picker and 38/52 in the header.
    final photoLand =
        (KGlassAvatarRing.defaultAvatarSize / KGlassAvatarRing.defaultSize) /
        ((ProfileEntryFlight.ringSize - 2 * ProfileEntryFlight.ringInset) / ProfileEntryFlight.ringSize);

    final ring = RepaintBoundary(
      child: KAvatarRing(
        size: ProfileEntryFlight.ringSize,
        inset: ProfileEntryFlight.ringInset,
        child: AnimatedBuilder(
          animation: _land,
          child: ProfileAvatar(
            profile: _flight.profile,
            size: ProfileEntryFlight.ringSize - 2 * ProfileEntryFlight.ringInset,
            avatarUrl: _flight.avatarUrl,
            showLockBadge: false,
          ),
          builder: (context, photo) => Transform.scale(
            scale: lerpDouble(1, photoLand, ProfileEntryFlight.landCurve.transform(_land.value))!,
            child: photo,
          ),
        ),
      ),
    );

    final arc = IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('profile-entry-arc'),
          size: const Size.square(ProfileEntryFlight.ringSize),
          painter: _ArcPainter(spin: _spin, visible: _arc),
        ),
      ),
    );

    final coverArt = _flight.cover;
    return FadeTransition(
      opacity: _fade,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              // Home takes taps as soon as it is revealed, even while the
              // flyer still waits in the header slot.
              ignoring: !_coverStarted || _stage == _Stage.landing,
              child: AnimatedBuilder(
                animation: Listenable.merge([_cover, _reveal]),
                // The picker's background, so the cover going up over the
                // picker changes nothing on screen; black without one.
                child: coverArt == null ? null : RepaintBoundary(child: coverArt),
                builder: (context, art) {
                  final a = _cover.value * (1 - Curves.easeOut.transform(_reveal.value));
                  if (art == null) return ColoredBox(color: KColors.bg.withValues(alpha: a));
                  if (a <= 0) return const SizedBox.shrink();
                  return Opacity(opacity: a, child: art);
                },
              ),
            ),
          ),
          Positioned.fromRect(
            rect: origin,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_fly, _land]),
                child: SizedBox.square(
                  key: const ValueKey('profile-entry-flyer'),
                  dimension: ProfileEntryFlight.ringSize,
                  child: Stack(fit: StackFit.expand, children: [ring, if (_arcWanted) arc]),
                ),
                builder: (context, child) {
                  final f = ProfileEntryFlight.flyCurve.transform(_fly.value);
                  final l = ProfileEntryFlight.landCurve.transform(_land.value);
                  var c = Offset.lerp(origin.center, centre, f)!;
                  var s = lerpDouble(1, ProfileEntryFlight.centreScale, f)!;
                  if (l > 0) {
                    c = Offset.lerp(centre, slot.center, l)!;
                    s = lerpDouble(ProfileEntryFlight.centreScale, landScale, l)!;
                  }
                  final d = c - origin.center;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.translationValues(d.dx, d.dy, 0)..multiply(Matrix4.diagonal3Values(s, s, 1)),
                    child: child,
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            top: centre.dy + ProfileEntryFlight.ringSize * ProfileEntryFlight.centreScale / 2 + 14,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_fly, _land]),
                child: Text(
                  _flight.profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: KText.body.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                builder: (context, child) {
                  final o = const Interval(0.45, 1, curve: Curves.easeOut).transform(_fly.value) * (1 - _land.value);
                  return Opacity(opacity: o.clamp(0.0, 1.0), child: child);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The thin white arc that spins on the ring itself while Home loads: ~25 % of
/// the circumference, 2.4 px at the centre scale, round caps. Repaints on the
/// spin clock only.
class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.spin, required this.visible}) : super(repaint: Listenable.merge([spin, visible]));

  final Animation<double> spin;
  final Animation<double> visible;

  @override
  void paint(Canvas canvas, Size size) {
    final a = visible.value;
    if (a <= 0) return;
    final radius = size.shortestSide / 2 - ProfileEntryFlight.ringInset / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4 / ProfileEntryFlight.centreScale
      ..color = Color.fromRGBO(255, 255, 255, a);
    final start = spin.value * 6.283185307179586;
    canvas.drawArc(
      Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
      start,
      1.5707963267948966,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.spin != spin || old.visible != visible;
}

/// Hides the Home header avatar (not painted, no layer) while the flight is on.
class KProfileEntryHeaderAvatar extends StatelessWidget {
  const KProfileEntryHeaderAvatar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ProfileEntryFlight.headerAvatarHidden,
    child: child,
    builder: (context, hidden, child) => KPaintHidden(hidden: hidden, child: child),
  );
}
