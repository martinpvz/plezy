import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/live/tv_live.dart';
import 'package:plezy/kinora/tv/live/tv_program_line.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';

void main() {
  setUp(() => LocaleSettings.setLocale(AppLocale.es));
  tearDown(() => LocaleSettings.setLocale(AppLocale.en));

  LiveTvProgram program({
    String title = 'Título',
    String? type,
    String? show,
    int? season,
    int? episode,
    int? year,
    bool? live,
    int? minutes = 90,
  }) => LiveTvProgram(
    title: title,
    type: type,
    grandparentTitle: show,
    parentIndex: season,
    index: episode,
    year: year,
    live: live,
    beginsAt: minutes == null ? null : 1000,
    endsAt: minutes == null ? null : 1000 + minutes * 60,
  );

  group('kTvProgramLine', () {
    test('a film says so, with its length, or its year where the times are written', () {
      final film = program(type: 'movie', year: 2021);
      expect(kTvProgramLine(film), 'Película · 1 h 30 min');
      expect(kTvProgramLine(film, withLength: false), 'Película · 2021');
    });

    test('an episode gives its code and its own title', () {
      final episode = program(title: 'El dique', type: 'episode', show: 'Las Mareas', season: 2, episode: 5);
      expect(kTvProgramLine(episode), 'T2 E5 · El dique');
      expect(kTvProgramLine(episode, withLength: false), 'T2 E5 · El dique');
      expect(kTvProgramLine(program(title: 'El dique', show: 'Las Mareas')), 'El dique');
      expect(kTvProgramLine(program(title: 'Las Mareas', show: 'Las Mareas')), '1 h 30 min');
      expect(kTvProgramLine(program(type: 'episode', episode: 7)), 'E7');
    });

    test('a live airing, anything else, and nothing to say', () {
      expect(kTvProgramLine(program(type: 'movie', live: true, minutes: 60)), 'En vivo · 1 h');
      expect(kTvProgramLine(program(live: true), withLength: false), 'En vivo');
      expect(kTvProgramLine(program(type: 'clip', minutes: 30)), '30 min');
      expect(kTvProgramLine(program(), withLength: false), '');
      expect(kTvProgramLine(program(minutes: null)), '');
    });
  });

  test('kTvChannelInitials', () {
    String of(String name) => kTvChannelInitials(LiveTvChannel(key: 'k', title: name));
    expect(of('La 1'), 'LA 1');
    expect(of('Serie+'), 'S+');
    expect(of('Doc Planeta'), 'DP');
    expect(of('Deportes'), 'DE');
  });
}
