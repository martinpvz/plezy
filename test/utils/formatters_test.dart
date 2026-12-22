import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/app_locale_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/utils/formatters.dart';
import 'package:plezy/utils/rating_utils.dart';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  group('padNumber', () {
    test('pads with leading zeros to given width', () {
      expect(padNumber(5, 3), '005');
      expect(padNumber(42, 2), '42');
      expect(padNumber(7, 1), '7');
    });

    test('does not truncate numbers wider than width', () {
      expect(padNumber(1234, 2), '1234');
    });
  });

  group('formatFileSize', () {
    test('sizes use the locale decimal mark and fewer decimals as they grow', () async {
      await LocaleSettings.setLocale(AppLocale.es);
      expect(formatFileSize((1.87 * 1024 * 1024 * 1024).round()), '1,87 GB');
      expect(formatFileSize(14 * 1024 * 1024 * 1024), '14,0 GB');
      expect(formatFileSize(81 * 1024 * 1024), '81 MB');
      expect(formatFileSize(2048), '2 KB');
      expect(formatFileSize(512), '512 B');
      LocaleSettings.setLocaleSync(AppLocale.en);
      expect(formatFileSize((3.24 * 1024 * 1024 * 1024).round()), '3.24 GB');
      expect(ByteFormatter.formatBytes(1024 * 1024 * 1024), '1.00 GB');
    });
  });

  group('formatRuntime / formatTimeLeft / formatDurationTextual', () {
    test('one "2 h 6 min" form, in Spanish and English', () async {
      for (final locale in [AppLocale.es, AppLocale.en]) {
        await LocaleSettings.setLocale(locale);
        expect(formatRuntime(const Duration(minutes: 111)), '1 h 51 min');
        expect(formatRuntime(const Duration(minutes: 120)), '2 h');
        expect(formatRuntime(const Duration(seconds: 10)), '1 min');
        expect(formatDurationTextual(const Duration(hours: 21, minutes: 18).inMilliseconds), '21 h 18 min');
        expect(formatDurationTextual(const Duration(minutes: 126).inMilliseconds), '2 h 6 min');
        expect(formatDurationTextual(const Duration(minutes: 42).inMilliseconds), '42 min');
      }
      await LocaleSettings.setLocale(AppLocale.es);
      expect(formatTimeLeft(const Duration(minutes: 80)), 'Quedan 1 h 20 min');
      expect(formatTimeLeft(const Duration(minutes: 1)), 'Queda 1 min');
      expect(formatTimeLeft(const Duration(minutes: 60)), 'Queda 1 h');
      LocaleSettings.setLocaleSync(AppLocale.en);
      expect(formatTimeLeft(const Duration(minutes: 80)), '1 h 20 min left');
      await LocaleSettings.setLocale(AppLocale.de);
      expect(formatTimeLeft(const Duration(minutes: 80)), 'Noch 80 Min.');
      await LocaleSettings.setLocale(AppLocale.fr);
      expect(formatTimeLeft(const Duration(seconds: 5)), '1 min restantes');
    });
  });

  group('ByteFormatter.formatSpeed', () {
    test('< 1 KB/s -> bytes per second, no decimals', () {
      expect(ByteFormatter.formatSpeed(0), '0 B/s');
      expect(ByteFormatter.formatSpeed(512), '512 B/s');
    });

    test('KB/s range', () {
      expect(ByteFormatter.formatSpeed(1024), '1.0 KB/s');
      expect(ByteFormatter.formatSpeed(10 * 1024), '10.0 KB/s');
    });

    test('MB/s range', () {
      expect(ByteFormatter.formatSpeed(1024 * 1024.0), '1.0 MB/s');
      expect(ByteFormatter.formatSpeed(5 * 1024 * 1024.0), '5.0 MB/s');
    });
  });

  group('ByteFormatter.formatBitrate', () {
    test('< 1000 kbps', () {
      expect(ByteFormatter.formatBitrate(0), '0 kbps');
      expect(ByteFormatter.formatBitrate(500), '500 kbps');
      expect(ByteFormatter.formatBitrate(999), '999 kbps');
    });

    test('1000 kbps boundary crosses to Mbps', () {
      expect(ByteFormatter.formatBitrate(1000), '1.0 Mbps');
      expect(ByteFormatter.formatBitrate(2500), '2.5 Mbps');
    });
  });

  group('formatDurationTimestamp', () {
    test('zero duration', () {
      expect(formatDurationTimestamp(Duration.zero), '0:00');
    });

    test('M:SS when < 1 hour', () {
      expect(formatDurationTimestamp(const Duration(seconds: 5)), '0:05');
      expect(formatDurationTimestamp(const Duration(minutes: 3, seconds: 7)), '3:07');
      expect(formatDurationTimestamp(const Duration(minutes: 59, seconds: 59)), '59:59');
    });

    test('H:MM:SS when >= 1 hour', () {
      expect(formatDurationTimestamp(const Duration(hours: 1, minutes: 0, seconds: 0)), '1:00:00');
      expect(formatDurationTimestamp(const Duration(hours: 1, minutes: 23, seconds: 45)), '1:23:45');
    });

    test('negative duration is prefixed with -', () {
      expect(formatDurationTimestamp(const Duration(seconds: -7)), '-0:07');
      expect(formatDurationTimestamp(const Duration(hours: -1, minutes: -2, seconds: -3)), '-1:02:03');
    });
  });

  group('Traditional Chinese formatting', () {
    test('uses script-specific compact-number symbols', () async {
      await LocaleSettings.setLocale(AppLocale.zh);
      expect(NumberFormat.compact(locale: LocaleSettings.currentLocale.intlLocaleName).format(10000), '1万');

      await LocaleSettings.setLocale(AppLocale.zhHant);
      expect(NumberFormat.compact(locale: LocaleSettings.currentLocale.intlLocaleName).format(10000), '1萬');
    });

    test('uses script-specific textual duration units', () async {
      const duration = Duration(hours: 1, minutes: 2);

      await LocaleSettings.setLocale(AppLocale.zh);
      expect(formatDurationTextual(duration.inMilliseconds), '1小时 2分');

      await LocaleSettings.setLocale(AppLocale.zhHant);
      expect(formatDurationTextual(duration.inMilliseconds), '1小時 2分鐘');
    });
  });

  group('European Portuguese formatting', () {
    test('uses European date and compact-number formats', () async {
      await initializeDateFormatting();
      await LocaleSettings.setLocale(AppLocale.ptPt);

      expect(formatAbbreviatedDate('2026-11-12'), '12/11/2026');
      expect(NumberFormat.compact(locale: LocaleSettings.currentLocale.intlLocaleName).format(1500000), '1,5\u00A0M');
    });
  });

  group('formatRelativeDayLabel', () {
    test('counts calendar days across a DST change', () {
      // Spring-forward nights in the US (Mar 8) and the EU (Mar 29): in those
      // zones the two local midnights are only 23 hours apart.
      expect(formatRelativeDayLabel(DateTime(2026, 3, 9), now: DateTime(2026, 3, 8, 12)), t.liveTv.tomorrow);
      expect(formatRelativeDayLabel(DateTime(2026, 3, 30), now: DateTime(2026, 3, 29, 12)), t.liveTv.tomorrow);
      expect(formatRelativeDayLabel(DateTime(2026, 11, 2), now: DateTime(2026, 11, 1, 12)), t.liveTv.tomorrow);
      expect(formatRelativeDayLabel(DateTime(2026, 3, 8, 23), now: DateTime(2026, 3, 8, 1)), t.liveTv.today);
    });
  });

  group('toBulletedString', () {
    test('joins with " · " separator', () {
      expect(toBulletedString(['a', 'b', 'c']), 'a · b · c');
    });

    test('single-element list returns the element', () {
      expect(toBulletedString(['only']), 'only');
    });

    test('empty list returns empty string', () {
      expect(toBulletedString([]), '');
    });
  });

  group('formatSeasonEpisodeLabel', () {
    test('formats season and episode numbers', () {
      expect(formatSeasonEpisodeLabel(1, 2), 'S1 E2');
      expect(seasonEpisodeCode(1, 2), 'S1 E2');
      expect(formatSeasonEpisodeLabel(0, 10), 'S0 E10');
    });

    test('follows the language: T1 E2 in Spanish', () async {
      await LocaleSettings.setLocale(AppLocale.es);
      addTearDown(() => LocaleSettings.setLocale(AppLocale.en));
      expect(seasonEpisodeCode(1, 2), 'T1 E2');
    });

    test('requires both season and episode numbers', () {
      expect(formatSeasonEpisodeLabel(null, 2), isNull);
      expect(formatSeasonEpisodeLabel(1, null), isNull);
    });
  });

  group('formatPlaybackRate', () {
    test('1x formats as "1x" without normalAtOne', () {
      expect(formatPlaybackRate(1.0), '1x');
    });

    test('1x formats as "Normal" when normalAtOne is true', () {
      expect(formatPlaybackRate(1.0, normalAtOne: true), 'Normal');
      // Within ±0.005 epsilon.
      expect(formatPlaybackRate(1.004, normalAtOne: true), 'Normal');
      expect(formatPlaybackRate(0.996, normalAtOne: true), 'Normal');
    });

    test('just outside epsilon renders numeric', () {
      expect(formatPlaybackRate(1.006, normalAtOne: true), '1.01x');
      expect(formatPlaybackRate(0.994, normalAtOne: true), '0.99x');
    });

    test('strips trailing zeros after decimal', () {
      expect(formatPlaybackRate(2.0), '2x');
      expect(formatPlaybackRate(1.5), '1.5x');
      expect(formatPlaybackRate(1.25), '1.25x');
      expect(formatPlaybackRate(1.1), '1.1x');
    });

    test('non-1 rate with normalAtOne still renders numeric', () {
      expect(formatPlaybackRate(0.5, normalAtOne: true), '0.5x');
      expect(formatPlaybackRate(2.0, normalAtOne: true), '2x');
    });
  });

  group('season label', () {
    test('is written in the locale (T1 in Spanish)', () async {
      expect(t.tvDetail.seasonShort(season: '1'), 'S1');
      await LocaleSettings.setLocale(AppLocale.es);
      expect(t.tvDetail.seasonShort(season: '1'), 'T1');
      expect(seasonEpisodeCode(1, 3), 'T1 E3');
    });
  });

  group('scores', () {
    test('use the locale decimal mark everywhere', () async {
      expect(formatRating(7.8), '7.8');
      expect(ratingInfoForSource('imdb', 7.8)!.formattedValue, '7.8');
      await LocaleSettings.setLocale(AppLocale.es);
      expect(formatRating(7.8), '7,8');
      expect(formatRating(8), '8');
      expect(ratingInfoForSource('imdb', 7.8)!.formattedValue, '7,8');
      expect(ratingInfoForSource('letterboxd', 7.8)!.formattedValue, '3,9');
      expect(ratingInfoForSource('tmdb', 7.8)!.formattedValue, '78%');
    });
  });

  group('formatSyncOffset', () {
    test('< 10s: milliseconds with sign and a space', () {
      expect(formatSyncOffset(150), '+150 ms');
      expect(formatSyncOffset(-250), '\u2212250 ms');
      expect(formatSyncOffset(0), '0 ms');
      expect(formatSyncOffset(9999), '+9999 ms');
    });

    test('>= 10s: decimal seconds with the locale mark', () async {
      expect(formatSyncOffset(10000), '+10.0 s');
      expect(formatSyncOffset(-15100), '\u221215.1 s');
      await LocaleSettings.setLocale(AppLocale.es);
      expect(formatSyncOffset(12500), '+12,5 s');
    });
  });

  group('formatFullDate', () {
    test('returns input unchanged when unparseable', () {
      expect(formatFullDate('not-a-date'), 'not-a-date');
      expect(formatFullDate(''), '');
    });
  });
}
