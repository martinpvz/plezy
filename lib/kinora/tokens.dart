import 'package:flutter/widgets.dart';

/// Kinora design tokens (Apple TV / iOS 26 look). Mirrors the design canvas.
/// Monochrome: white on black. The active tab, progress bars, toggles and
/// primary buttons are white; the only colour is the red [live] label.
class KColors {
  KColors._();
  static const Color bg = Color(0xFF000000);
  static const Color surface = Color(0xFF111113);

  /// Formerly Kinora's orange; the UI has no colour accent any more, so it is
  /// white. Prefer [tabActive] / [text].
  static const Color accent = Color(0xFFFFFFFF);

  /// Active tab icon and label (on the lighter glass pill).
  static const Color tabActive = Color(0xFFFFFFFF);

  /// Idle tab icons and labels: white at 55 %.
  static const Color tabIdle = Color(0x8CFFFFFF);
  static const Color text = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xB3FFFFFF); // .70
  static const Color textTertiary = Color(0x8CFFFFFF); // .55
  static const Color hairline = Color(0x1FFFFFFF); // .12
  static const Color progressTrack = Color(0x40FFFFFF);
  static const Color progressFill = Color(0xFFFFFFFF);
  static const Color live = Color(0xFFFF3B30);

  /// Glass tints (rgba(34,34,38,.30) in the canvas `.g` class).
  static const Color glassTint = Color(0x4D222226);
  static const Color glassTintNav = Color(0x33222226);
  static const Color glassFallback = Color(0xD91C1C1F); // no-blur fallback
  static const Color glassBorder = Color(0x21FFFFFF);
}

class KRadii {
  KRadii._();
  static const double card = 12;
  static const double poster = 10;
  static const double sheet = 38;
  static const double button = 14;
  static const double capsule = 999;
}

class KSpace {
  KSpace._();
  static const double screenH = 20; // horizontal page padding
  static const double rowGap = 12; // gap between cards in a row
  static const double sectionGap = 28;
  static const double tabBarHeight = 62;
  static const double tabBarBottom = 18;
}

class KText {
  KText._();
  static const String _font = 'Inter';
  static const TextStyle largeTitle = TextStyle(
    fontFamily: _font,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: KColors.text,
    height: 1.1,
  );
  static const TextStyle title = TextStyle(
    fontFamily: _font,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: KColors.text,
  );
  static const TextStyle section = TextStyle(
    fontFamily: _font,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: KColors.text,
  );
  static const TextStyle body = TextStyle(
    fontFamily: _font,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: KColors.text,
    height: 1.35,
  );
  static const TextStyle callout = TextStyle(
    fontFamily: _font,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: KColors.textSecondary,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: _font,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: KColors.textTertiary,
  );
  static const TextStyle button = TextStyle(
    fontFamily: _font,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: KColors.text,
  );
}
