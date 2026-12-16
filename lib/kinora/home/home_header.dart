import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../fades.dart';
import '../glass.dart';
import '../motion.dart';
import '../phone_layout.dart';
import '../splash/kinora_logo.dart';

/// Fixed Home header: white Kinora K top-left, the profile avatar in a thick
/// glass ring top-right (canvas `.ring`), over a dark scrim strip that fades
/// in once content starts passing underneath.
///
/// The strip is a plain gradient (no backdrop blur: it spans the full width
/// over scrolling content). Its fade is painted, not built: a [CustomPaint]
/// listening to a clamped 0..1 scroll fraction repaints one small layer, and
/// only while the first 140pt of scroll change that fraction. Nothing else in
/// the header rebuilds or repaints on scroll.
class KinoraHomeHeader extends StatefulWidget {
  const KinoraHomeHeader({super.key, required this.scrollController, this.avatar, required this.logoLabel});

  final ScrollController scrollController;

  /// The avatar control (already wrapped in [KGlassAvatarRing] and its menu).
  ///
  /// Null on the desktop, whose sidebar already holds the profile.
  final Widget? avatar;

  /// Accessibility label for the logo.
  final String logoLabel;

  static const double contentHeight = 64;

  /// Scroll distance over which the strip fades in.
  static const double fadeDistance = 140;

  @override
  State<KinoraHomeHeader> createState() => _KinoraHomeHeaderState();
}

class _KinoraHomeHeaderState extends State<KinoraHomeHeader> {
  late _ScrollFraction _fraction = _ScrollFraction(widget.scrollController, KinoraHomeHeader.fadeDistance);

  @override
  void didUpdateWidget(KinoraHomeHeader old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      _fraction.dispose();
      _fraction = _ScrollFraction(widget.scrollController, KinoraHomeHeader.fadeDistance);
    }
  }

  @override
  void dispose() {
    _fraction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top + KinoraHomeHeader.contentHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + KinoraHomeHeader.contentHeight + 36,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _HeaderScrimPainter(_fraction), child: const SizedBox.expand()),
              ),
            ),
          ),
          // The K is the size of the avatar photo inside the ring (38pt),
          // centred on the ring's centre line and inset like the photo is.
          // Desktop: the K lives in the sidebar.
          if (!kinoraDesktop(context))
            Positioned(
              left: 22,
              top: top + 6 + (KGlassAvatarRing.defaultSize - KGlassAvatarRing.defaultAvatarSize) / 2,
              child: Semantics(label: widget.logoLabel, image: true, child: const _Logo()),
            ),
          if (widget.avatar case final avatar?) Positioned(right: 16, top: top + 6, child: avatar),
        ],
      ),
    );
  }
}

/// `offset / distance` clamped to 0..1; notifies only when that value changes,
/// so scrolling deep in the page costs the header nothing.
class _ScrollFraction extends ChangeNotifier implements ValueListenable<double> {
  _ScrollFraction(this.controller, this.distance) {
    controller.addListener(_update);
    _update();
  }

  final ScrollController controller;
  final double distance;
  double _value = 0;

  @override
  double get value => _value;

  void _update() {
    final offset = controller.hasClients && controller.positions.length == 1 ? controller.offset : 0.0;
    final v = (offset / distance).clamp(0.0, 1.0);
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }

  @override
  void dispose() {
    controller.removeListener(_update);
    super.dispose();
  }
}

/// Top-down scrim: dark at the status bar, clear at the bottom of the strip,
/// its alpha scaled by the scroll fraction.
class _HeaderScrimPainter extends CustomPainter {
  _HeaderScrimPainter(this.fraction) : super(repaint: fraction);

  final ValueListenable<double> fraction;
  static const Color _tint = Color(0xB3000000);

  @override
  void paint(Canvas canvas, Size size) {
    final strength = fraction.value;
    if (strength <= 0 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: ProgressiveBlur.colorsFor(_tint, strength),
        stops: ProgressiveBlur.stops,
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_HeaderScrimPainter old) => old.fraction != fraction;
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => const KinoraLogo(height: KGlassAvatarRing.defaultAvatarSize);
}

/// Real-glass variant of the settings `KAvatarRing` (one floating control, so
/// a backdrop read is fine). The canvas `.ring`: a 52pt glass disc whose 7pt rim frames a 38pt avatar.
class KGlassAvatarRing extends StatelessWidget {
  const KGlassAvatarRing({
    super.key,
    required this.child,
    this.size = defaultSize,
    this.avatarSize = defaultAvatarSize,
  });

  /// The ring's diameter.
  static const double defaultSize = 52;

  /// The photo's diameter; the Home K is drawn at the same height.
  static const double defaultAvatarSize = 38;

  final Widget child;
  final double size;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.lite(context);
    return GlassSurface(
      shape: BoxShape.circle,
      // The tab bar's filter: both are on screen together on Home, and one
      // filter for the group is one blur for the frame. On a 7pt rim the
      // difference from a lighter blur cannot be seen.
      blur: GlassSurface.navBlur,
      saturation: GlassSurface.navSaturation,
      tint: reduced ? const Color(0xD91C1C1F) : const Color(0x59121216),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: Color(0x59000000), spreadRadius: 1),
                BoxShadow(color: Color(0x73000000), blurRadius: 4, offset: Offset(0, 1)),
              ],
            ),
            child: SizedBox.square(
              dimension: avatarSize,
              child: ClipOval(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
