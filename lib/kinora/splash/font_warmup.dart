import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../theme/kinora_look.dart';

/// Loads the fonts Kinora draws with while the launch screen is still up.
///
/// The engine opens a font file the first time a paragraph is laid out with
/// it, and builds one instance of a variable font per weight (or per icon
/// fill and weight) the first time that one is asked for. Both happen
/// synchronously inside the layout that needed them. The fallback family
/// alone is a 14 MB file; left to chance, each of these lands in whichever
/// frame first shows a bold title, an icon or a CJK name: the first page of
/// Home, the first detail page, the first sheet.
///
/// Laying out one short paragraph per family, weight and icon variation here
/// moves that work under the still launch mark. Nothing is painted, so no
/// glyph is rasterised: this is about font files and shaping, not the glyph
/// atlas.
abstract final class KFontWarmup {
  static bool _done = false;

  /// Weights the text styles use (Inter is a variable font: one instance each).
  static const List<FontWeight> _weights = [
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w600,
    FontWeight.w700,
    FontWeight.w800,
  ];

  /// Icon variations in use: [AppIcon]'s default (filled, 700), the plain
  /// [Icon] default (outlined, 400) and the weights passed explicitly.
  static const List<(double fill, double weight)> _iconVariations = [
    (1, 700),
    (0, 700),
    (1, 400),
    (0, 400),
    (1, 600),
    (1, 500),
    (1, 300),
  ];

  /// Latin with the accents of the app's languages, and one character of each
  /// script the fallback families are there for, so that they are opened too.
  static const String _sample = 'Kinora ÁÉÍÓÚÑ áéíóúñü 0123 · 漢 한';

  /// The text styles laid out for the Inter weights. Themed text (with the
  /// fallback families) and the styles that name Inter alone are different
  /// font lists to the engine. On TV the theme never lists the bundled Go Noto
  /// families (they are the phone look's and Linux's), so no TV text can reach
  /// them: warming them would only inflate 16.7 MB of fonts into the native
  /// heap, on the UI thread, under the launch mark. TV text with CJK is
  /// resolved by the system fallback, which the Inter-only style still opens.
  @visibleForTesting
  static List<TextStyle> textStyles({required bool tv}) => [
    for (final weight in _weights) ...[
      if (!tv)
        TextStyle(
          fontFamily: kinoraFontFamily,
          fontFamilyFallback: kinoraFontFamilyFallback,
          fontWeight: weight,
          fontSize: 16,
        ),
      TextStyle(fontFamily: kinoraFontFamily, fontWeight: weight, fontSize: 16),
    ],
  ];

  /// Runs once per process; later calls do nothing. [tv]: the Kinora TV look.
  static void run({bool tv = false}) {
    if (_done) return;
    _done = true;
    void layout(InlineSpan span) {
      final painter = TextPainter(text: span, textDirection: TextDirection.ltr)..layout();
      painter.dispose();
    }

    try {
      for (final style in textStyles(tv: tv)) {
        layout(TextSpan(text: _sample, style: style));
      }
      layout(
        const TextSpan(
          text: 'Kinora',
          style: TextStyle(fontFamily: 'Playfair Display', fontStyle: FontStyle.italic, fontSize: 42),
        ),
      );
      const icon = Symbols.home_rounded;
      for (final (fill, weight) in _iconVariations) {
        layout(
          TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 24,
              inherit: false,
              fontVariations: [
                FontVariation('FILL', fill),
                FontVariation('wght', weight),
                const FontVariation('GRAD', 0),
                const FontVariation('opsz', 48),
              ],
            ),
          ),
        );
      }
    } catch (_) {
      // Best effort: a font that cannot be laid out here is loaded on first use.
    }
  }

  @visibleForTesting
  static void debugReset() => _done = false;
}
