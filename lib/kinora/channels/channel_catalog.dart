/// Kinora "Canales": the user's library grouped by the service or studio a
/// title comes from. Pure Dart (no Flutter), so matching is unit-testable.
library;

/// One name a server may give a channel's studio or network.
class KChannelAlias {
  const KChannelAlias(this.name) : streamer = false;

  /// A streaming service's own name ("Netflix", "HBO"), as opposed to a
  /// production company that belongs to the group ("Warner Bros.").
  const KChannelAlias.streamer(this.name) : streamer = true;

  final String name;
  final bool streamer;
}

/// A canonical channel: brand colours, logo and the studio/network names
/// that belong to it.
class KChannel {
  const KChannel({
    required this.id,
    required this.name,
    required this.background,
    required this.foreground,
    required this.aliases,
    required this.logoAsset,
  });

  /// Stable identifier (cache keys, routes). Never rename.
  final String id;

  /// Brand name, never translated.
  final String name;

  /// Brand band colour, `0xAARRGGBB`.
  final int background;

  /// Logo colour over [background], `0xAARRGGBB`.
  final int foreground;

  /// The brand's logo, tinted with [foreground]: a monochrome SVG (24×24,
  /// single path) or a white-on-transparent PNG cropped to the mark.
  final String logoAsset;

  /// Whether [logoAsset] is a bitmap (decoded at display size).
  bool get logoIsBitmap => logoAsset.endsWith('.png');

  final List<KChannelAlias> aliases;

  @override
  String toString() => 'KChannel($id)';
}

/// A studio name resolved to its channel.
class KChannelMatch {
  const KChannelMatch(this.channel, {required this.streamer});
  final KChannel channel;

  /// Whether the name was the service's own (see [KChannelAlias.streamer]).
  final bool streamer;
}

abstract final class KChannelCatalog {
  static const String _brands = 'assets/kinora/brands';

  /// Display order of the Home row when title counts tie.
  static const List<KChannel> channels = [
    KChannel(
      id: 'netflix',
      name: 'Netflix',
      background: 0xFF000000,
      foreground: 0xFFE50914,
      logoAsset: '$_brands/netflix.svg',
      aliases: [
        KChannelAlias.streamer('Netflix'),
        KChannelAlias('Netflix Animation'),
        KChannelAlias('Netflix Studios'),
      ],
    ),
    KChannel(
      id: 'primevideo',
      name: 'Prime Video',
      background: 0xFF0F79AF,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/primevideo.png',
      aliases: [
        KChannelAlias.streamer('Amazon'),
        KChannelAlias.streamer('Amazon Prime Video'),
        KChannelAlias.streamer('Prime Video'),
        KChannelAlias('Amazon Studios'),
        KChannelAlias('Amazon MGM Studios'),
        KChannelAlias('MGM'),
        KChannelAlias('Metro-Goldwyn-Mayer'),
        KChannelAlias('MGM+'),
      ],
    ),
    KChannel(
      id: 'disneyplus',
      name: 'Disney+',
      background: 0xFF0E1B4D,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/disneyplus.png',
      aliases: [
        KChannelAlias.streamer('Disney+'),
        KChannelAlias('Walt Disney Pictures'),
        KChannelAlias('Walt Disney Animation Studios'),
        KChannelAlias('Disney'),
        KChannelAlias('Pixar'),
        KChannelAlias('Marvel Studios'),
        KChannelAlias('Marvel Entertainment'),
        KChannelAlias('Lucasfilm'),
        KChannelAlias('20th Century Studios'),
        KChannelAlias('20th Century Fox'),
        KChannelAlias('Twentieth Century Fox'),
        KChannelAlias('Searchlight Pictures'),
        KChannelAlias('Fox Searchlight Pictures'),
        KChannelAlias('FX'),
        KChannelAlias('FX Productions'),
        KChannelAlias('FXX'),
        KChannelAlias('Hulu'),
        KChannelAlias('National Geographic'),
        KChannelAlias('Disney Channel'),
        KChannelAlias('Disney Junior'),
        KChannelAlias('Disney XD'),
        KChannelAlias('ABC'),
        KChannelAlias('ABC Signature'),
        KChannelAlias('Star+'),
        KChannelAlias('Touchstone Pictures'),
      ],
    ),
    KChannel(
      id: 'max',
      name: 'Max',
      background: 0xFF002BE7,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/max.png',
      aliases: [
        KChannelAlias.streamer('HBO'),
        KChannelAlias.streamer('HBO Max'),
        KChannelAlias.streamer('Max'),
        KChannelAlias('HBO Films'),
        KChannelAlias('Warner Bros.'),
        KChannelAlias('Warner Bros. Pictures'),
        KChannelAlias('Warner Bros. Television'),
        KChannelAlias('Warner Bros. Animation'),
        KChannelAlias('New Line Cinema'),
        KChannelAlias('DC Studios'),
        KChannelAlias('DC Entertainment'),
        KChannelAlias('DC Films'),
        KChannelAlias('Cartoon Network'),
        KChannelAlias('Adult Swim'),
        KChannelAlias('TNT'),
        KChannelAlias('TBS'),
        KChannelAlias('Discovery'),
        KChannelAlias('Discovery+'),
        KChannelAlias('TLC'),
        KChannelAlias('HGTV'),
        KChannelAlias('Food Network'),
        KChannelAlias('Investigation Discovery'),
        KChannelAlias('Castle Rock Entertainment'),
      ],
    ),
    KChannel(
      id: 'appletv',
      name: 'Apple TV+',
      background: 0xFF1C1C1E,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/appletv.svg',
      aliases: [
        KChannelAlias.streamer('Apple TV+'),
        KChannelAlias.streamer('Apple TV'),
        KChannelAlias('Apple Original Films'),
        KChannelAlias('Apple Studios'),
      ],
    ),
    KChannel(
      id: 'paramountplus',
      name: 'Paramount+',
      background: 0xFF0064FF,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/paramountplus.svg',
      aliases: [
        KChannelAlias.streamer('Paramount+'),
        KChannelAlias('Paramount Pictures'),
        KChannelAlias('Paramount Network'),
        KChannelAlias('Paramount Animation'),
        KChannelAlias('Paramount Television Studios'),
        KChannelAlias('CBS'),
        KChannelAlias('CBS Studios'),
        KChannelAlias('CBS Television Studios'),
        KChannelAlias('Showtime'),
        KChannelAlias('Nickelodeon'),
        KChannelAlias('Nickelodeon Animation Studio'),
        KChannelAlias('Nickelodeon Movies'),
        KChannelAlias('MTV'),
        KChannelAlias('Comedy Central'),
        KChannelAlias('BET'),
      ],
    ),
    KChannel(
      id: 'universal',
      name: 'Universal',
      background: 0xFF0A0A0A,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/universal.png',
      aliases: [
        KChannelAlias.streamer('Peacock'),
        KChannelAlias('Universal Pictures'),
        KChannelAlias('Universal Television'),
        KChannelAlias('Universal Content Productions'),
        KChannelAlias('NBC'),
        KChannelAlias('NBCUniversal'),
        KChannelAlias('Focus Features'),
        KChannelAlias('Illumination'),
        KChannelAlias('Illumination Entertainment'),
        KChannelAlias('DreamWorks Animation'),
        KChannelAlias('DreamWorks Pictures'),
        KChannelAlias('USA Network'),
        KChannelAlias('Syfy'),
        KChannelAlias('Bravo'),
      ],
    ),
    KChannel(
      id: 'lionsgate',
      name: 'Lionsgate+',
      background: 0xFF1A1A1A,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/lionsgate.png',
      aliases: [
        KChannelAlias('Lionsgate'),
        KChannelAlias('Lions Gate Films'),
        KChannelAlias('Lionsgate Television'),
        KChannelAlias('Summit Entertainment'),
        KChannelAlias('Starz'),
      ],
    ),
    KChannel(
      id: 'vix',
      name: 'ViX',
      background: 0xFFFF5A00,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/vix.png',
      aliases: [
        KChannelAlias.streamer('ViX'),
        KChannelAlias('Televisa'),
        KChannelAlias('TelevisaUnivision'),
        KChannelAlias('Univision'),
        KChannelAlias('Videocine'),
        KChannelAlias('Las Estrellas'),
        KChannelAlias('Canal 5'),
        KChannelAlias('Telemundo'),
      ],
    ),
    KChannel(
      id: 'crunchyroll',
      name: 'Crunchyroll',
      background: 0xFFFF5E00,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/crunchyroll.svg',
      aliases: [KChannelAlias.streamer('Crunchyroll'), KChannelAlias('Funimation')],
    ),
    KChannel(
      id: 'sonypictures',
      name: 'Sony Pictures',
      background: 0xFF111111,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/sony.png',
      aliases: [
        KChannelAlias('Columbia Pictures'),
        KChannelAlias('Sony Pictures'),
        KChannelAlias('Sony Pictures Animation'),
        KChannelAlias('Sony Pictures Television'),
        KChannelAlias('Sony Pictures Classics'),
        KChannelAlias('TriStar Pictures'),
        KChannelAlias('Screen Gems'),
      ],
    ),
    KChannel(
      id: 'a24',
      name: 'A24',
      background: 0xFF000000,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/a24.png',
      aliases: [KChannelAlias('A24')],
    ),
    KChannel(
      id: 'mubi',
      name: 'MUBI',
      background: 0xFF001489,
      foreground: 0xFFFFFFFF,
      logoAsset: '$_brands/mubi.svg',
      aliases: [KChannelAlias.streamer('MUBI')],
    ),
  ];

  static final Map<String, KChannel> _byId = {for (final channel in channels) channel.id: channel};

  static final Map<String, KChannelMatch> _byAlias = _indexAliases();

  static Map<String, KChannelMatch> _indexAliases() {
    final index = <String, KChannelMatch>{};
    for (final channel in channels) {
      for (final alias in channel.aliases) {
        final key = normalize(alias.name);
        final existing = index[key];
        if (existing != null && !identical(existing.channel, channel)) {
          throw StateError('Channel alias "${alias.name}" belongs to ${existing.channel.id} and ${channel.id}');
        }
        index[key] = KChannelMatch(channel, streamer: alias.streamer || (existing?.streamer ?? false));
      }
    }
    return index;
  }

  static KChannel? byId(String id) => _byId[id];

  /// Comparison form of a studio name: case, spacing and punctuation are
  /// dropped ("Warner Bros." = "warner bros" = "WARNER BROS"), while `+` and
  /// `&` survive as words so "Disney+" and "Disney" stay distinct names.
  static String normalize(String name) {
    final buffer = StringBuffer();
    for (final unit in name.toLowerCase().codeUnits) {
      if ((unit >= 0x30 && unit <= 0x39) || (unit >= 0x61 && unit <= 0x7A)) {
        buffer.writeCharCode(unit);
      } else if (unit == 0x2B) {
        buffer.write('plus');
      } else if (unit == 0x26) {
        buffer.write('and');
      } else {
        final folded = _foldedLetters[unit];
        if (folded != null) buffer.write(folded);
      }
    }
    return buffer.toString();
  }

  /// Accented Latin letters servers use in studio names ("Pathé").
  static const Map<int, String> _foldedLetters = {
    0xE0: 'a', 0xE1: 'a', 0xE2: 'a', 0xE3: 'a', 0xE4: 'a', 0xE5: 'a', //
    0xE7: 'c', 0xE8: 'e', 0xE9: 'e', 0xEA: 'e', 0xEB: 'e',
    0xEC: 'i', 0xED: 'i', 0xEE: 'i', 0xEF: 'i', 0xF1: 'n',
    0xF2: 'o', 0xF3: 'o', 0xF4: 'o', 0xF5: 'o', 0xF6: 'o',
    0xF9: 'u', 0xFA: 'u', 0xFB: 'u', 0xFC: 'u',
  };

  /// The channel a single studio or network name belongs to, if any.
  static KChannelMatch? match(String? studio) {
    if (studio == null || studio.isEmpty) return null;
    final key = normalize(studio);
    return key.isEmpty ? null : _byAlias[key];
  }

  /// The channel of a title that lists [studios] (server order).
  ///
  /// A streaming service's own name beats a production company's, wherever
  /// it sits in the list: a film by Sony Pictures that Netflix released is a
  /// Netflix title. Otherwise the first name that matches wins.
  static KChannel? resolve(Iterable<String?> studios) {
    KChannel? first;
    for (final studio in studios) {
      final found = match(studio);
      if (found == null) continue;
      if (found.streamer) return found.channel;
      first ??= found.channel;
    }
    return first;
  }
}
