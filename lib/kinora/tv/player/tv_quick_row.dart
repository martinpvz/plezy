import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../providers/account_preferences_controller.dart';
import '../../../utils/language_codes.dart';
import '../../../widgets/video_controls/models/track_controls_state.dart';
import '../tv_button.dart';
import '../tv_tokens.dart';
import 'tv_quick_tracks.dart';
import 'tv_track_options.dart';

/// Widest the row may be: the canvas less its side margins.
const double kTvQuickRowMaxWidth = KTv.designWidth - 2 * KTv.padH;

/// The order first offered for a file, kept while its languages stay the same so
/// picking an option only moves the check. Outside the OSD's state: the OSD is
/// unmounted every time it hides.
final Expando<Map<String, List<KTvQuickCombo>>> _orders = Expando('ktvQuickOrder');

/// One pill of the row.
class KTvQuickChoice {
  const KTvQuickChoice(this.label, {required this.selected, required this.apply});

  final String label;
  final bool selected;
  final Future<void> Function() apply;
}

/// The quick choices for what is playing; empty when there is nothing to switch to.
///
/// [remember] is false while the file is still opening, so a selection that has
/// not been applied yet does not fix the order.
List<KTvQuickChoice> ktvQuickChoices(
  BuildContext context, {
  required Player player,
  required TrackControlsState state,
  required Tracks tracks,
  required TrackSelection selection,
  required String fileKey,
  required bool remember,
}) {
  final audioOptions = ktvAudioOptions(player, state, tracks, selection);
  final subtitleOptions = ktvSubtitleOptions(
    player,
    state,
    tracks,
    selection,
  ).where((o) => !o.isOff).toList(growable: false);
  final audio = [for (final o in audioOptions) _facts(o)];
  final subtitles = [for (final o in subtitleOptions) _facts(o)];
  if (audio.isEmpty) return const [];

  final profile = context.read<AccountPreferencesController?>()?.activePreferences;
  final appLanguage = LocaleSettings.currentLocale.languageCode;
  final audioLanguage = _nonEmpty(profile?.defaultAudioLanguage) ?? appLanguage;
  final subtitleLanguage = _nonEmpty(profile?.defaultSubtitleLanguage) ?? appLanguage;

  final signature = [
    fileKey,
    audioLanguage,
    subtitleLanguage,
    _languages(audio.where((a) => !a.isCommentary)),
    _languages(subtitles.where((s) => !s.forced)),
  ].join('|');
  final orders = _orders[player] ??= {};
  var combos = orders[signature];
  if (combos == null) {
    combos = ktvQuickCombos(
      audio: audio,
      subtitles: subtitles,
      audioLanguage: audioLanguage,
      subtitleLanguage: subtitleLanguage,
    );
    if (remember && audio.any((a) => a.selected)) orders[signature] = combos;
  }

  final current = ktvCurrentCombo(audio, subtitles);
  if (combos.every((c) => c == current)) return const [];

  return [
    for (final combo in combos)
      KTvQuickChoice(
        _label(combo, audioOptions, audio),
        selected: combo == current,
        apply: () => _apply(combo, audioOptions, audio, subtitleOptions, subtitles, state, player, tracks, selection),
      ),
  ];
}

String? _nonEmpty(String? value) => value == null || value.isEmpty ? null : value;

KTvQuickTrack _facts(KTvTrackOption option) => KTvQuickTrack(
  language: ktvLanguageKey(option.languageCodes),
  titles: option.titles,
  isDefault: option.isDefault,
  forced: option.forced,
  channels: option.channels,
  selected: option.selected,
);

String _languages(Iterable<KTvQuickTrack> tracks) => ({for (final t in tracks) t.language}.toList()..sort()).join(',');

String _name(String language) => LanguageCodes.getLanguageName(language) ?? language.toUpperCase();

String _label(KTvQuickCombo combo, List<KTvTrackOption> options, List<KTvQuickTrack> audio) {
  final audioName = combo.audio == kTvUnknownLanguage ? _untaggedName(options, audio) : _name(combo.audio);
  final subtitle = combo.subtitle;
  if (subtitle == null) return audioName;
  if (subtitle == kTvUnknownLanguage) return t.kinoraPlayer.withSubtitles(audio: audioName);
  // Spanish writes language names in lowercase inside a sentence.
  final name = LocaleSettings.currentLocale == AppLocale.es ? _name(subtitle).toLowerCase() : _name(subtitle);
  return t.kinoraPlayer.withSubtitlesIn(audio: audioName, subtitles: name);
}

/// An untagged track goes by the panel's name for it. The pill stays after switching away, so it is the track the pill
/// would play, not the one playing.
String _untaggedName(List<KTvTrackOption> options, List<KTvQuickTrack> audio) {
  final track = ktvPickAudio(audio, kTvUnknownLanguage);
  return track == null ? t.videoControls.audioLabel : options[audio.indexOf(track)].label.primary;
}

/// Applies [combo] through the panel's own callbacks, one after the other: a
/// server switch reopens the file.
Future<void> _apply(
  KTvQuickCombo combo,
  List<KTvTrackOption> audioOptions,
  List<KTvQuickTrack> audio,
  List<KTvTrackOption> subtitleOptions,
  List<KTvQuickTrack> subtitles,
  TrackControlsState state,
  Player player,
  Tracks tracks,
  TrackSelection selection,
) async {
  KTvTrackOption? audioPick;
  final region = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
  final audioTrack = ktvPickAudio(audio, combo.audio, region: region);
  if (audioTrack != null && !audioTrack.selected) audioPick = audioOptions[audio.indexOf(audioTrack)];

  KTvTrackOption? subtitlePick;
  final language = combo.subtitle;
  if (language != null) {
    final track = ktvPickSubtitle(subtitles, language, region: region);
    if (track != null && !track.selected) subtitlePick = subtitleOptions[subtitles.indexOf(track)];
  } else if (subtitles.any((s) => s.selected && !s.forced)) {
    // A forced track stays: it is what the app keeps across an audio change.
    subtitlePick = ktvSubtitleOptions(player, state, tracks, selection).where((o) => o.isOff).firstOrNull;
  }

  // A local subtitle goes in before the file reopens, so the reload carries it.
  if (subtitlePick != null && subtitlePick.local && audioPick?.local == false) {
    await subtitlePick.onSelect();
    await audioPick!.onSelect();
  } else {
    await audioPick?.onSelect();
    await subtitlePick?.onSelect();
  }
}

/// The centred row of quick choices plus "More…".
class KTvQuickRow extends StatelessWidget {
  const KTvQuickRow({
    super.key,
    required this.choices,
    required this.nodes,
    required this.onSelect,
    required this.onMore,
    required this.onKey,
  });

  final List<KTvQuickChoice> choices;

  /// One per pill, "More…" included.
  final List<FocusNode> nodes;
  final ValueChanged<KTvQuickChoice> onSelect;
  final VoidCallback onMore;
  final FocusOnKeyEventCallback onKey;

  /// The check icon and its gap.
  static const double _checkWidth = 46;

  /// Drops the last choices (never the one in use) until the row fits.
  static List<KTvQuickChoice> fit(BuildContext context, List<KTvQuickChoice> choices) {
    final fitted = [...choices];
    while (fitted.length > 1 && _width(context, fitted) > kTvQuickRowMaxWidth) {
      fitted.removeAt(fitted.lastIndexWhere((c) => !c.selected));
    }
    return fitted;
  }

  static double _width(BuildContext context, List<KTvQuickChoice> choices) {
    double of(String label) => KTvButtonSize.regular.widthFor(context, label);
    var width = of(t.kinoraPlayer.moreTracks) + _checkWidth;
    for (final c in choices) {
      width += of(c.label) + KTv.buttonGap;
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    // Only a single choice can still be too wide after [fit]: ellipsize it.
    final tight = _width(context, choices) > kTvQuickRowMaxWidth;
    Widget pill(int i, KTvQuickChoice choice) {
      final button = KTvButton(
        key: ValueKey('ktv-quick-$i'),
        label: choice.label,
        icon: choice.selected ? Symbols.check_rounded : null,
        glass: true,
        focusNode: nodes[i],
        onSelect: () => onSelect(choice),
        onKeyEvent: onKey,
      );
      return tight ? Flexible(child: button) : button;
    }

    return SizedBox(
      height: KTvButtonSize.regular.height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final (i, choice) in choices.indexed) ...[pill(i, choice), const SizedBox(width: KTv.buttonGap)],
          KTvButton(
            key: const ValueKey('ktv-quick-more'),
            label: t.kinoraPlayer.moreTracks,
            glass: true,
            focusNode: nodes[choices.length],
            onSelect: onMore,
            onKeyEvent: onKey,
          ),
        ],
      ),
    );
  }
}
