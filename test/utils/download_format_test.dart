import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/download_free_space.dart';
import 'package:plezy/utils/download_format.dart';

void main() {
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));

  test('sizes use the locale decimal mark and fewer decimals as they grow', () async {
    await LocaleSettings.setLocale(AppLocale.es);
    expect(formatDownloadBytes((3.24 * 1024 * 1024 * 1024).round()), '3,24 GB');
    expect(formatDownloadBytes(14 * 1024 * 1024 * 1024), '14,0 GB');
    expect(formatDownloadBytes(81 * 1024 * 1024), '81 MB');
    expect(formatDownloadBytes(512), '512 B');
    LocaleSettings.setLocaleSync(AppLocale.en);
    expect(formatDownloadBytes((3.24 * 1024 * 1024 * 1024).round()), '3.24 GB');
  });

  test('runtime and time left', () async {
    await LocaleSettings.setLocale(AppLocale.es);
    expect(formatDownloadRuntime(const Duration(minutes: 111)), '1 h 51 min');
    expect(formatDownloadRuntime(const Duration(minutes: 120)), '2 h');
    expect(formatDownloadRuntime(const Duration(seconds: 10)), '1 min');
    expect(formatDownloadTimeLeft(const Duration(minutes: 13)), 'Quedan 13 min');
  });

  test('df output parses to free bytes, anything else to null', () {
    const out = 'Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/sda1 100 40 60 40% /data\n';
    expect(parseDfAvailableBytes(out), 60 * 1024);
    expect(parseDfAvailableBytes(''), isNull);
    expect(parseDfAvailableBytes('garbage'), isNull);
  });
}
