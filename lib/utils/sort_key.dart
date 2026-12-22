/// A title in the form titles are compared in: lower case and without Latin
/// accents, so "Élite" sorts with the E's and "Ángel" with the A's instead of
/// after Z (a plain code-unit comparison puts every accented letter last).
String foldedSortKey(String text) {
  final lower = text.toLowerCase();
  StringBuffer? out;
  for (var i = 0; i < lower.length; i++) {
    final unit = lower.codeUnitAt(i);
    final folded = unit < 0xC0 ? null : _fold[unit];
    if (folded == null) {
      out?.writeCharCode(unit);
      continue;
    }
    out ??= StringBuffer(lower.substring(0, i));
    out.write(folded);
  }
  return out?.toString() ?? lower;
}

// Already lower case: toLowerCase ran first. Latin-1 Supplement and Latin
// Extended-A cover Spanish, Portuguese, French, German, Italian and the
// Nordic/Central European titles servers carry.
final Map<int, String> _fold = () {
  const groups = <String, String>{
    'a': 'àáâãäåāăąǎ',
    'c': 'çćĉċč',
    'd': 'ďđ',
    'e': 'èéêëēĕėęěȩ',
    'g': 'ĝğġģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįı',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņň',
    'o': 'òóôõöøōŏőǒ',
    'r': 'ŕŗř',
    's': 'śŝşš',
    't': 'ţťŧ',
    'u': 'ùúûüũūŭůűųǔ',
    'w': 'ŵ',
    'y': 'ýÿŷ',
    'z': 'źżž',
    'ss': 'ß',
    'ae': 'æ',
    'oe': 'œ',
  };
  return {
    for (final entry in groups.entries)
      for (final rune in entry.value.runes) rune: entry.key,
  };
}();
