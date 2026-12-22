import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/utils/search_relevance.dart';
import 'package:unorm_dart/unorm_dart.dart';

/// The normalisation as it was before the plain-Latin fast path.
String _reference(String? value) {
  if (value == null) return '';
  return nfkc(value).toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true), ' ').trim();
}

void main() {
  group('normalizeSearchText fast path', () {
    test('matches the full Unicode pass on every ASCII and Latin-1 character, alone and in pairs', () {
      final chars = [for (var c = 0; c < 0x100; c++) String.fromCharCode(c)];
      for (final a in chars) {
        expect(normalizeSearchText(a), _reference(a), reason: 'U+${a.codeUnitAt(0).toRadixString(16)}');
        expect(normalizeSearchText('x$a'), _reference('x$a'));
        expect(normalizeSearchText('${a}x'), _reference('${a}x'));
        expect(normalizeSearchText('x$a y'), _reference('x$a y'));
      }
      for (final a in chars) {
        for (final b in chars) {
          expect(normalizeSearchText('$a$b'), _reference('$a$b'), reason: '$a$b');
        }
      }
    });

    test('matches on real-looking titles, accents and mixed scripts', () {
      const titles = [
        '',
        ' ',
        'Spider-Man: Into the Spider-Verse',
        '  Leading and   trailing  ',
        'Amélie',
        'Ame\u0301lie', // combining accent
        'Ａｍｅｌｉｅ', // full width
        'Spider\u00a0Man', // no-break space
        'Pokémon: El Origen',
        'Año Bisiesto – ¿Qué pasó?',
        'Crème Brûlée & Café',
        'Straße ÄÖÜ äöü ß ÿ Ÿ',
        'Æon Flux œuvre Œ',
        'Mr. Robot (2015) S01E01',
        '24',
        "Ocean's Eleven",
        'Spirited Away 千と千尋の神隠し',
        'Ünïcödé ﬁnd ﬂow',
        'ǅ İstanbul ı',
        'Hello 👋 World',
        'x² ½ µ ª º ©',
        'tab\there\nnewline',
        '---',
        '_under_score_',
        'a_b-c.d,e;f',
        'CamelCase and ALLCAPS',
        'Ⅻ Roman',
        'Å Å', // angstrom sign vs A + ring
        '×÷',
      ];
      for (final title in titles) {
        expect(normalizeSearchText(title), _reference(title), reason: title);
      }
      expect(normalizeSearchText(null), '');
    });

    test('matches on 40,000 random strings drawn from mixed alphabets', () {
      final random = Random(7);
      const pools = <List<int>>[
        // ASCII letters, digits, punctuation, whitespace
        [0x20, 0x7E],
        // Latin-1 supplement
        [0xA0, 0xFF],
        // Latin Extended-A/B, combining marks, Greek, Cyrillic, CJK, full width, symbols, emoji
        [0x100, 0x24F],
        [0x300, 0x36F],
        [0x370, 0x4FF],
        [0x3040, 0x30FF],
        [0xFF01, 0xFF5E],
        [0x2000, 0x2BFF],
        [0x1F300, 0x1F64F],
      ];
      String string(List<List<int>> allowed) {
        final length = random.nextInt(24);
        final buffer = StringBuffer();
        for (var i = 0; i < length; i++) {
          final range = allowed[random.nextInt(allowed.length)];
          buffer.writeCharCode(range[0] + random.nextInt(range[1] - range[0] + 1));
          if (random.nextInt(5) == 0) buffer.write(' ');
        }
        return buffer.toString();
      }

      for (var i = 0; i < 40000; i++) {
        // Mostly Latin text, the rest mixed with everything else.
        final allowed = i.isEven ? [pools[0], pools[1]] : [pools[0], pools[1], pools[random.nextInt(pools.length)]];
        final value = string(allowed);
        expect(
          normalizeSearchText(value),
          _reference(value),
          reason: value.runes.map((r) => r.toRadixString(16)).join(' '),
        );
      }
    });

    test('plain Latin text skips the Unicode pass; anything else still takes it', () {
      final before = debugUnicodeNormalizations;
      for (final value in ['Spider-Man', 'Amélie', 'Año Bisiesto', 'Pokémon 2', 'Crème Brûlée', 'ÄÖÜ ß']) {
        normalizeSearchText(value);
      }
      expect(debugUnicodeNormalizations, before, reason: 'ASCII and Latin-1 letters need no NFKC');

      for (final value in ['Ame\u0301lie', 'Ａｍｅｌｉｅ', 'Spider\u00a0Man', '千と千尋', 'x²']) {
        normalizeSearchText(value);
      }
      expect(debugUnicodeNormalizations, before + 5);
    });
  });
}
