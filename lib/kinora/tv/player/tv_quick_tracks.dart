/// Which audio + subtitle combinations the TV player offers under its
/// controls. Pure: no widgets, no player.
library;

import '../../../utils/language_codes.dart';

/// Language key of a track that names none.
const String kTvUnknownLanguage = 'und';

/// What a choice needs to know about a track.
class KTvQuickTrack {
  const KTvQuickTrack({
    this.language = kTvUnknownLanguage,
    this.titles = const [],
    this.isDefault = false,
    this.forced = false,
    this.channels,
    this.selected = false,
  });

  /// [ktvLanguageKey] of the track.
  final String language;
  final List<String?> titles;
  final bool isDefault;
  final bool forced;
  final int? channels;
  final bool selected;

  bool get isUnknown => language == kTvUnknownLanguage;

  bool get isCommentary => titles.any((title) => title != null && _commentary.hasMatch(title));

  bool get isSdh => titles.any((title) => title != null && _sdh.hasMatch(title));
}

/// Commentary and audio description, by the words files use in titles.
final _commentary = RegExp(
  r'comment|comentari|kommentar|descripti|descripci|descrição|audiodesc|\bAD\b|visual(ly)? impaired',
  caseSensitive: false,
);

final _sdh = RegExp(r'\bSDH\b|\bCC\b|hearing|sordos|sourds|hörgeschädigte', caseSensitive: false);

/// One audio language plus an optional subtitle language.
class KTvQuickCombo {
  const KTvQuickCombo(this.audio, [this.subtitle]);

  final String audio;
  final String? subtitle;

  @override
  bool operator ==(Object other) => other is KTvQuickCombo && other.audio == audio && other.subtitle == subtitle;

  @override
  int get hashCode => Object.hash(audio, subtitle);

  @override
  String toString() => subtitle == null ? audio : '$audio+$subtitle';
}

/// ISO 639-1 where there is one, so `spa`, `es` and `es-MX` are one language.
String ktvLanguageKey(Iterable<String?> codes) {
  String? unmapped;
  for (final code in codes) {
    final base = code?.trim().toLowerCase().split(RegExp('[-_]')).first;
    if (base == null || const ['', 'und', 'mis', 'mul', 'zxx', 'unknown'].contains(base)) continue;
    final iso = LanguageCodes.getIso6391Code(base);
    if (iso != null) return iso;
    unmapped ??= base;
  }
  return unmapped ?? kTvUnknownLanguage;
}

/// The track that stands for [language]: the one in use, else the default, else
/// the one with most channels. Never commentary.
KTvQuickTrack? ktvPickAudio(List<KTvQuickTrack> audio, String language) {
  final options = audio.where((a) => a.language == language && !a.isCommentary).toList();
  if (options.isEmpty) return null;
  for (final a in options) {
    if (a.selected) return a;
  }
  for (final a in options) {
    if (a.isDefault) return a;
  }
  return options.reduce((best, a) => (a.channels ?? 0) > (best.channels ?? 0) ? a : best);
}

/// Never a forced track; SDH only when there is no regular one.
KTvQuickTrack? ktvPickSubtitle(List<KTvQuickTrack> subtitles, String language) {
  final options = subtitles.where((s) => s.language == language && !s.forced && !s.isCommentary).toList();
  if (options.isEmpty) return null;
  for (final s in options) {
    if (s.selected) return s;
  }
  final regular = options.where((s) => !s.isSdh).toList();
  final pool = regular.isEmpty ? options : regular;
  return pool.firstWhere((s) => s.isDefault, orElse: () => pool.first);
}

/// What is playing, or null when audio + subtitle cannot say it (commentary,
/// nothing selected). A forced subtitle counts as none.
KTvQuickCombo? ktvCurrentCombo(List<KTvQuickTrack> audio, List<KTvQuickTrack> subtitles) {
  final a = audio.where((a) => a.selected).firstOrNull;
  if (a == null || a.isCommentary) return null;
  final s = subtitles.where((s) => s.selected).firstOrNull;
  if (s != null && s.isCommentary) return null;
  return KTvQuickCombo(a.language, s == null || s.forced ? null : s.language);
}

/// Up to [limit] combinations of this file, in the order they are offered:
/// the user's language; the original audio with the user's subtitles; the
/// original audio alone. What is playing goes first when it is none of those.
List<KTvQuickCombo> ktvQuickCombos({
  required List<KTvQuickTrack> audio,
  required List<KTvQuickTrack> subtitles,
  String? audioLanguage,
  String? subtitleLanguage,
  int limit = 3,
}) {
  final user = ktvLanguageKey([audioLanguage]);
  var userSubtitle = ktvLanguageKey([subtitleLanguage]);
  if (userSubtitle == kTvUnknownLanguage) userSubtitle = user;

  final foreign = audio.where((a) => !a.isUnknown && a.language != user && !a.isCommentary).toList();
  final original = foreign.where((a) => a.isDefault).firstOrNull ?? foreign.firstOrNull;

  final combos = <KTvQuickCombo>[
    if (user != kTvUnknownLanguage && ktvPickAudio(audio, user) != null) KTvQuickCombo(user),
    if (original != null) ...[
      if (userSubtitle != kTvUnknownLanguage && ktvPickSubtitle(subtitles, userSubtitle) != null)
        KTvQuickCombo(original.language, userSubtitle),
      KTvQuickCombo(original.language),
    ],
  ];
  final current = ktvCurrentCombo(audio, subtitles);
  if (current != null && !combos.contains(current)) combos.insert(0, current);
  return combos.take(limit).toList();
}
