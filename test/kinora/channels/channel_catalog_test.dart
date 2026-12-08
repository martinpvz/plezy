import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/channels/channel_catalog.dart';

void main() {
  String? channelOf(List<String> studios) => KChannelCatalog.resolve(studios)?.id;

  group('matching a studio name', () {
    test('the examples from the brief', () {
      expect(channelOf(['Warner Bros. Television']), 'max', reason: 'Friends');
      expect(channelOf(['Pixar']), 'disneyplus', reason: 'Toy Story');
      expect(channelOf(['Sony Pictures', 'Netflix']), 'netflix', reason: 'a Netflix film made by Sony');
      expect(channelOf(['Studio Ghibli']), isNull);
    });

    test('case, spacing and punctuation do not matter', () {
      for (final name in ['warner bros', 'WARNER BROS.', 'Warner  Bros', 'Warner-Bros.', ' Warner Bros. ']) {
        expect(KChannelCatalog.match(name)?.channel.id, 'max', reason: name);
      }
      expect(KChannelCatalog.match('metro goldwyn mayer')?.channel.id, 'primevideo');
      expect(KChannelCatalog.match('20TH CENTURY FOX')?.channel.id, 'disneyplus');
      expect(KChannelCatalog.match('STARZ')?.channel.id, 'lionsgate');
      expect(KChannelCatalog.match('Apple TV+')?.channel.id, 'appletv');
      expect(KChannelCatalog.match('AppleTV')?.channel.id, 'appletv');
    });

    test('a plus sign is part of the name', () {
      expect(KChannelCatalog.normalize('Disney+'), 'disneyplus');
      expect(KChannelCatalog.normalize('Disney'), 'disney');
      expect(KChannelCatalog.match('Disney+')!.streamer, isTrue);
      expect(KChannelCatalog.match('Disney')!.streamer, isFalse);
      expect(KChannelCatalog.match('Discovery+')?.channel.id, 'max');
      expect(KChannelCatalog.match('MGM+')?.channel.id, 'primevideo');
    });

    test('only whole names match', () {
      for (final name in ['Maximum Films', 'ABC Australia Pictures', 'Fox', 'Studio', 'Net', '', '   ', '...']) {
        expect(KChannelCatalog.match(name), isNull, reason: name);
      }
      expect(KChannelCatalog.match(null), isNull);
    });
  });

  group('resolving a title with several studios', () {
    test("a streamer's own name beats a production company, wherever it is listed", () {
      expect(channelOf(['Columbia Pictures', 'Warner Bros.', 'Apple TV+']), 'appletv');
      expect(channelOf(['HBO', 'Sony Pictures Television']), 'max');
      expect(channelOf(['Universal Television', 'Peacock']), 'universal');
      expect(channelOf(['Paramount Pictures', 'Amazon']), 'primevideo');
    });

    test("between production companies the server's order wins", () {
      expect(channelOf(['Columbia Pictures', 'Marvel Studios']), 'sonypictures');
      expect(channelOf(['Marvel Studios', 'Columbia Pictures']), 'disneyplus');
      expect(channelOf(['Legendary', 'Warner Bros. Pictures', 'Universal Pictures']), 'max');
    });

    test("between streamers the server's order wins", () {
      expect(channelOf(['Netflix', 'HBO']), 'netflix');
      expect(channelOf(['HBO', 'Netflix']), 'max');
    });

    test('unknown names and gaps are skipped', () {
      expect(channelOf([]), isNull);
      expect(channelOf(['Toho', 'Studio Ghibli']), isNull);
      expect(KChannelCatalog.resolve([null, '', 'A24'])?.id, 'a24');
    });
  });

  group('the catalogue', () {
    test('lists the thirteen channels, each findable by id', () {
      expect(KChannelCatalog.channels.map((c) => c.id), [
        'netflix', 'primevideo', 'disneyplus', 'max', 'appletv', 'paramountplus', 'universal', //
        'lionsgate', 'vix', 'crunchyroll', 'sonypictures', 'a24', 'mubi',
      ]);
      for (final channel in KChannelCatalog.channels) {
        expect(KChannelCatalog.byId(channel.id), same(channel));
      }
      expect(KChannelCatalog.byId('nope'), isNull);
    });

    test('every alias resolves to its own channel (no name is claimed twice)', () {
      for (final channel in KChannelCatalog.channels) {
        expect(channel.aliases, isNotEmpty);
        for (final alias in channel.aliases) {
          expect(KChannelCatalog.match(alias.name)?.channel, same(channel), reason: alias.name);
        }
      }
    });

    test('every logo is a bundled asset; logos are white except the Netflix red', () {
      for (final channel in KChannelCatalog.channels) {
        expect(File(channel.logoAsset).existsSync(), isTrue, reason: channel.logoAsset);
        expect(channel.logoIsBitmap, channel.logoAsset.endsWith('.png'));
        expect(channel.background >> 24, 0xFF, reason: 'opaque band for ${channel.id}');
        expect(channel.foreground, channel.id == 'netflix' ? 0xFFE50914 : 0xFFFFFFFF, reason: channel.id);
      }
    });
  });
}
