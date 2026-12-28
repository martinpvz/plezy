import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Kinora TV design tokens, in the logical pixels of the 1920 x 1080 canvas
/// the mockups are drawn on (see [KTvCanvas], which maps any real screen onto
/// it). Colours and type come from `KColors` / `KText`; only what differs on a
/// TV lives here.
abstract final class KTv {
  /// The design canvas.
  static const double designWidth = 1920;
  static const double designHeight = 1080;

  /// Overscan-safe page padding: content never closer to the edge than this.
  static const double padH = 80;
  static const double padV = 48;

  /// The top bar: logo, tab pills and profile avatar, over the page.
  static const double barTop = 44;
  static const double barHeight = 72;

  /// Space the page above its first row reserves for the bar when the page
  /// has no full-bleed artwork of its own (every tab but Home).
  static const double barReserve = barTop + barHeight + 24;

  /// The Kinora mark in the bar's top left: tall enough to read from the sofa.
  static const double logoSize = 56;

  /// The two button heights ([KTvButton]): actions, and chips / filters.
  static const double buttonHeight = 68;
  static const double pillHeight = 56;

  /// Air between two neighbouring buttons / chips: the focused one grows and must not touch the next.
  static const double buttonGap = 24;
  static const double chipGap = 16;

  /// Solid white is where the D-pad is, and nothing else; everything at rest is grey glass.
  static const Color focusFill = Color(0xFFFFFFFF);
  static const Color onFocus = Color(0xFF000000);
  static const Color glass = Color(0xBF3C3C42);
  static const Color glassPrimary = Color(0x3DFFFFFF);

  /// The chosen option of a group (the open tab, the applied filter) while focus is elsewhere.
  static const Color selectedFill = Color(0x3DFFFFFF);
  static const Color danger = Color(0xFFFF6961);
  static const Color dangerOnWhite = Color(0xFFD70015);

  /// The type scale of the TV pages. Nothing readable is smaller than [textSmall]: Apple's floor for a TV is 23 pt on
  /// this same canvas. The only smaller text is inside a badge (4K, HDR, PG-13).
  static const double textSmall = 23;
  static const double textBody = 26;

  /// A page's name (Películas, Biblioteca, Ajustes): one size, on [padH], with its chips under it.
  static const double pageTitle = 64;
  static const double avatarSize = 56;

  /// Home hero: 820 of the 1080 tall canvas.
  static const double heroHeight = 820;

  /// Row titles and subtitles.
  static const double sectionGap = 56;
  static const double titleToRow = 20;
  static const double cardGap = 28;

  /// Continue watching: 16:9 cards.
  static const double wideCardW = 416;
  static const double wideCardH = 234;
  static const double wideRadius = 16;

  /// Posters (Top 10, Recently added and the other hubs).
  static const double posterW = 180;
  static const double posterH = 270;
  static const double posterRadius = 14;

  /// The Home's and the library pages' rows and grids draw their cards larger
  /// than the mockups' 180 x 270 / 416 x 234: on a real television, from the
  /// sofa, the mockup sizes read as thumbnails. (The detail page keeps the
  /// sizes above.) Cards scale with the canvas, so this holds on any screen.
  static const double rowPosterW = 240;
  static const double rowPosterH = 360;
  static const double rowWideW = 480;
  static const double rowWideH = 270;

  /// Room under a poster for its title (a row's card with a caption): the gap
  /// clears the focused card's scale and ring, then one line of [textSmall] text.
  static const double captionGap = 20;
  static const double captionHeight = captionGap + 32;

  /// Columns of the Explore grids (Películas / Series: 6; Biblioteca: 6 with
  /// titles) and the Top 10 digits at the larger poster.
  static const int gridColumns = 6;
  static const double rowRankFontSize = 280;

  /// Featured trailer row.
  static const double featuredW = 480;
  static const double featuredH = 640;
  static const double featuredRadius = 22;

  /// Top 10 rank digits: Inter 900 at 210, a 3 px outline.
  static const double rankFontSize = 210;

  /// The pitch of the focus: scale 1.06, a 4 px white ring and one fixed
  /// shadow, animated with a transform only.
  ///
  /// It answers at once and settles softly: with [settle] most of the way is done in the first 100 ms, and the rest
  /// is a long, quiet tail. A held key uses the short durations of `KTvKeyRepeat` instead.
  static const double focusScale = 1.06;
  static const double focusRing = 4;
  static const Duration focusDuration = Duration(milliseconds: 340);
  static const Duration scrollDuration = Duration(milliseconds: 420);
  static const Curve settle = Cubic(0.16, 1, 0.3, 1);

  /// Buttons grow less than cards; a button as wide as its panel less still, so it stays inside it.
  static const double buttonFocusScale = 1.05;
  static const double wideButtonFocusScale = 1.03;

  /// OK pressed: the focused element sinks by this much and comes back.
  static const double pressDepth = 0.035;
  static const Duration pressDuration = Duration(milliseconds: 240);
  static const List<BoxShadow> focusShadow = [
    BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, 18)),
  ];

  /// Rows need this much vertical room around their cards for the focus
  /// (scale overshoot + ring + shadow).
  static const double focusBleed = 24;

  /// Focus on a row scrolls the page until the row starts this far from the
  /// top of the screen: just under the bar.
  static const double rowScrollTop = 150;

  /// Hero slides advance this often when nothing is pressed.
  static const Duration heroAdvance = Duration(seconds: 8);

  /// A trailer starts only once focus has rested on its card this long.
  static const Duration trailerRest = Duration(milliseconds: 800);

  /// Scale of the real screen against the canvas (1 on a 1920 wide logical
  /// screen, 0.5 on a 960 wide one).
  static double scaleOf(BuildContext context) => MediaQuery.sizeOf(context).width / designWidth;
}

/// Lays its child out on the 1920 x [KTv.designHeight] design canvas and
/// scales it to the real screen, so every TV screen is drawn with the
/// mockups' numbers whatever the device pixel ratio (TVs report anything from
/// 960 to 1920 logical pixels across).
///
/// Inside, `MediaQuery.size` is the canvas size, text is not scaled by the
/// system font size, and `devicePixelRatio` is the real one times the scale, so image requests (`memCacheWidth`, server
/// transcode size) stay the size of the pixels actually shown. Paint only: a
/// transform, hit testing and focus geometry follow it.
class KTvCanvas extends StatelessWidget {
  const KTvCanvas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    if (size.isEmpty) return const SizedBox.shrink();
    final scale = size.width / KTv.designWidth;
    final canvas = Size(KTv.designWidth, size.height / scale);
    final inner = MediaQuery(
      data: media.copyWith(
        size: canvas,
        devicePixelRatio: media.devicePixelRatio * scale,
        padding: media.padding / scale,
        viewPadding: media.viewPadding / scale,
        viewInsets: media.viewInsets / scale,
        // The canvas is drawn at the mockups' 10-foot sizes and many TV
        // elements have fixed heights (cards with captions, pills, badges):
        // the system font scale would overflow them.
        textScaler: TextScaler.noScaling,
      ),
      child: SizedBox(width: canvas.width, height: canvas.height, child: child),
    );
    if ((scale - 1).abs() < 0.001) return inner;
    return FittedBox(fit: BoxFit.fill, alignment: Alignment.topLeft, clipBehavior: Clip.hardEdge, child: inner);
  }
}

/// How tall a page is, in canvas pixels, for sizing against [KTv.heroHeight].
double kinoraTvHeroHeight(Size viewport) => math.min(KTv.heroHeight, viewport.height * 0.76);
