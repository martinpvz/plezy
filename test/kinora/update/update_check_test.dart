import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/kinora/update/app_update.dart';
import 'package:plezy/kinora/update/update_manifest.dart';
import 'package:plezy/kinora/update/update_store.dart';

import '../../test_helpers/prefs.dart';
import 'fakes.dart';

KUpdateInfo? parse(Object? json, {int installed = 160, List<String> abis = const ['arm64-v8a']}) =>
    parseUpdateManifest(json is String ? json : jsonEncode(json), installedCode: installed, abis: abis);

void main() {
  group('manifest', () {
    test('a newer version offers the APK of this device', () {
      final info = parse(manifestJson(), abis: ['armeabi-v7a'])!;
      expect(info.url.path, endsWith('/kinora-tv.apk'));
      expect((info.versionCode, info.size, info.sha256), (161, 100000000, hash));
      expect(info.notesFor('es'), notesEs);
      expect(info.notesFor('fr'), 'Fixes.');
    });

    test('the first supported ABI the release has wins; none means no update', () {
      expect(parse(manifestJson(), abis: ['x86_64', 'armeabi-v7a'])!.url.path, endsWith('/kinora-tv.apk'));
      expect(parse(manifestJson(), abis: ['x86_64', 'x86']), isNull);
    });

    test('the same or a lower versionCode is not an update', () {
      expect(parse(manifestJson(code: 160)), isNull);
      expect(parse(manifestJson(code: 159)), isNull);
    });

    test('split-per-ABI builds compare their own versionCode', () {
      final json = manifestJson();
      (json['apks']! as Map)['arm64-v8a']['versionCode'] = 2161;
      expect(parse(json, installed: 2160)!.versionCode, 2161);
      expect(parse(json, installed: 2161), isNull);
    });

    test('unknown fields are ignored', () {
      final json = manifestJson()..['extra'] = {'a': 1};
      expect(parse(json), isNotNull);
    });

    test('long notes are cut', () {
      final json = manifestJson()..['notes'] = {'es': 'á' * 900};
      expect(parse(json)!.notesFor('es'), '${'á' * 300}…');
    });

    test('only https releases of this repository are trusted', () {
      for (final url in [
        'http://github.com/martinpvz/plezy/releases/download/t/a.apk',
        'https://evil.com/martinpvz/plezy/releases/download/t/a.apk',
        'https://github.com.evil.com/martinpvz/plezy/releases/download/t/a.apk',
        'https://github.com/someone/plezy/releases/download/t/a.apk',
        'https://github.com/martinpvz/plezy/releases/download/../../../../x/y/a.apk',
        'https://user@github.com/martinpvz/plezy/releases/download/t/a.apk',
        'https://github.com:8443/martinpvz/plezy/releases/download/t/a.apk',
      ]) {
        expect(() => parse(manifestJson(url: url)), throwsFormatException, reason: url);
      }
    });

    test('malformed manifests throw', () {
      expect(() => parse('<html>'), throwsFormatException);
      expect(() => parse([1]), throwsFormatException);
      expect(() => parse({'versionCode': '161'}), throwsFormatException);
      expect(() => parse(manifestJson(size: 0)), throwsFormatException);
    });
  });

  group('check', () {
    setUp(resetSharedPreferencesForTest);
    tearDown(KAppUpdate.debugReset);

    test('finds the update, decodes UTF-8 and sends nothing about the user', () async {
      final fakes = installFakes();
      final result = await KAppUpdate.check();
      expect(result.info!.notesFor('es'), notesEs);
      final request = fakes.requests.single;
      expect(request.url.toString(), kUpdateManifestUrl);
      expect(request.url.hasQuery, isFalse);
      expect(request.headers, isEmpty);
    });

    test('404 is "nothing newer"; errors and bad bodies are failures', () async {
      installFakes(status: 404);
      final none = await KAppUpdate.check();
      expect((none.failed, none.info), (false, null));

      installFakes(status: 500);
      expect((await KAppUpdate.check()).failed, isTrue);

      installFakes(body: 'nope');
      expect((await KAppUpdate.check()).failed, isTrue);

      installFakes();
      KAppUpdate.httpClient = () => MockClient((_) async => throw http.ClientException('offline'));
      expect((await KAppUpdate.check()).failed, isTrue);
    });
  });

  group('timing', () {
    setUp(resetSharedPreferencesForTest);
    final now = DateTime(2026, 12, 29, 12);

    test('looks at most once every six hours; a future time does not block', () async {
      expect(await KUpdateStore.checkDue(now), isTrue);
      await KUpdateStore.markChecked(now);
      expect(await KUpdateStore.checkDue(now.add(const Duration(hours: 5, minutes: 59))), isFalse);
      expect(await KUpdateStore.checkDue(now.add(const Duration(hours: 6))), isTrue);
      expect(await KUpdateStore.checkDue(now.subtract(const Duration(days: 1))), isTrue);
      await KUpdateStore.forgetLastCheck();
      expect(await KUpdateStore.checkDue(now), isTrue);
    });

    test('"later" lasts a day, for that version only', () async {
      await KUpdateStore.snooze(161, now);
      expect(await KUpdateStore.isSnoozed(161, now.add(const Duration(hours: 23))), isTrue);
      expect(await KUpdateStore.isSnoozed(161, now.add(const Duration(hours: 24))), isFalse);
      expect(await KUpdateStore.isSnoozed(162, now), isFalse);
    });
  });
}
