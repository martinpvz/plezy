import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_stream.dart';
import '../../media/media_version.dart';
import '../../utils/codec_utils.dart';
import '../../utils/language_codes.dart';
import '../../utils/media_quality_labels.dart';

/// Everything the Kinora detail page shows about the file behind an item —
/// quality badges, the technical sheet, languages and accessibility — derived
/// from Plezy's own stream info ([MediaItem.mediaVersions]). Nothing here is
/// invented: a flag is set only when a stream says so.
class KMediaTraits {
  const KMediaTraits({
    this.is4k = false,
    this.hdr = false,
    this.dolbyVision = false,
    this.atmos = false,
    this.channels,
    this.cc = false,
    this.sdh = false,
    this.ad = false,
    this.videoLabels = const [],
    this.sizeLabel,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
  });

  static const empty = KMediaTraits();

  final bool is4k;
  final bool hdr;
  final bool dolbyVision;
  final bool atmos;

  /// Surround layout of the main audio track ("5.1", "7.1"); null for stereo/mono.
  final String? channels;
  final bool cc;
  final bool sdh;
  final bool ad;

  /// Resolution, codec and dynamic range of the first version ("4K", "HEVC", "HDR").
  final List<String> videoLabels;
  final String? sizeLabel;

  /// One entry per distinct audio language: "Español (Dolby Atmos, 5.1)".
  final List<String> audioTracks;

  /// One entry per subtitle track: "Inglés (SDH)", "Español (Forzados)".
  final List<String> subtitleTracks;

  bool get hasAccessibility => cc || sdh || ad;

  /// [versionIndex] is the version being played; the first one when it is not there.
  factory KMediaTraits.of(MediaItem? item, {int versionIndex = 0}) {
    final versions = item?.mediaVersions;
    if (item == null || versions == null || versions.isEmpty) return empty;
    final version = versions.elementAtOrNull(versionIndex) ?? versions.first;

    final streams = [for (final part in version.parts) ...part.streams];
    MediaStream? video;
    MediaStream? mainAudio;
    for (final s in streams) {
      if (s.kind == MediaStreamKind.video) video ??= s;
      if (s.kind == MediaStreamKind.audio) {
        if (mainAudio == null || s.selected || (s.isDefault && !mainAudio.selected)) mainAudio = s;
      }
    }

    final res = _resolutionHeight(version);
    final channels = mainAudio?.channels;

    var cc = false, sdh = false, ad = false;
    final audio = <String, List<String>>{};
    final subs = <String>[];
    for (final s in streams) {
      if (s.kind == MediaStreamKind.audio) {
        final details = <String>[];
        if (_isAtmos(s)) {
          details.add('Dolby Atmos');
        } else if (_isDolby(s.codec)) {
          details.add('Dolby');
        }
        final ch = CodecUtils.formatAudioChannels(s.channels);
        if (ch != null && (s.channels ?? 0) > 2) details.add(ch);
        if (_isAudioDescription(s)) {
          ad = true;
          details.add('AD');
        }
        final lang = _language(s);
        final list = audio.putIfAbsent(lang, () => []);
        for (final d in details) {
          if (!list.contains(d)) list.add(d);
        }
      } else if (s.kind == MediaStreamKind.subtitle) {
        final text = '${s.title ?? ''} ${s.displayTitle ?? ''}'.toLowerCase();
        final isSdh = text.contains('sdh') || text.contains('hearing') || text.contains('hoh');
        final isCc = !isSdh && (RegExp(r'\bcc\b').hasMatch(text) || text.contains('closed caption'));
        sdh |= isSdh;
        cc |= isCc;
        final tags = [if (isSdh) 'SDH', if (isCc) 'CC'];
        final lang = _language(s);
        final label = tags.isEmpty ? lang : '$lang (${tags.join(', ')})';
        subs.add(s.forced ? t.videoControls.forcedTrack(label: label) : label);
      }
    }

    return KMediaTraits(
      is4k: res != null && res >= 1800,
      hdr: video?.hdr == true && video?.dolbyVision != true,
      dolbyVision: video?.dolbyVision == true,
      atmos: mainAudio != null && _isAtmos(mainAudio),
      channels: channels != null && channels > 2 ? CodecUtils.formatAudioChannels(channels) : null,
      cc: cc,
      sdh: sdh,
      ad: ad,
      videoLabels: buildMediaVideoLabels(item),
      sizeLabel: buildMediaSizeLabel(item),
      audioTracks: [for (final e in audio.entries) e.value.isEmpty ? e.key : '${e.key} (${e.value.join(', ')})'],
      subtitleTracks: subs.toSet().toList(),
    );
  }

  static int? _resolutionHeight(MediaVersion version) {
    final raw = (version.videoResolution ?? '').trim().toLowerCase();
    if (raw == '4k' || raw == '2160' || raw == 'uhd') return 2160;
    final parsed = int.tryParse(raw.replaceAll('p', ''));
    if (parsed != null) return parsed;
    final w = version.width, h = version.height;
    if (w != null && w >= 3200) return 2160;
    return h;
  }

  static String _language(MediaStream s) {
    final code = s.languageCode?.trim();
    // Servers name the language in English or in itself; the app's own language wins when it has the name.
    final localized = code == null || code.isEmpty ? null : LanguageCodes.localizedName(code);
    if (localized != null) return localized;
    final lang = s.language?.trim();
    if (lang != null && lang.isNotEmpty) return lang;
    if (code != null && code.isNotEmpty) return LanguageCodes.getLanguageName(code) ?? code;
    final title = s.displayTitle?.trim();
    if (title != null && title.isNotEmpty) return title;
    return '—';
  }

  static bool _isAtmos(MediaStream s) =>
      [s.codec, s.title, s.displayTitle].whereType<String>().any((v) => v.toLowerCase().contains('atmos'));

  static bool _isDolby(String? codec) {
    final c = (codec ?? '').toLowerCase();
    return c == 'ac3' || c == 'eac3' || c == 'ec3' || c == 'truehd';
  }

  static bool _isAudioDescription(MediaStream s) {
    final text = '${s.title ?? ''} ${s.displayTitle ?? ''}'.toLowerCase();
    return text.contains('descriptive') ||
        text.contains('audio description') ||
        text.contains('audiodescrip') ||
        RegExp(r'\bad\b').hasMatch(text);
  }
}
