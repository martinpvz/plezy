import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/kinora/update/update_downloader.dart';
import 'package:plezy/kinora/update/update_manifest.dart';

final _bytes = List<int>.generate(1000, (i) => i % 251);

KUpdateInfo _info({String? sha}) => KUpdateInfo(
  versionName: '2.26.0',
  versionCode: 161,
  url: Uri.parse('https://github.com/martinpvz/plezy/releases/download/t/kinora-tv.apk'),
  size: _bytes.length,
  sha256: sha ?? sha256.convert(_bytes).toString(),
);

/// Serves [_bytes] in pieces of 100, honouring Range unless [ranges] is false.
/// [cutAt] ends the body early; [hold] leaves it open.
class _Server {
  _Server({this.ranges = true});

  final bool ranges;
  int? cutAt;
  bool hold = false;
  final requested = <String?>[];

  http.Client client() => MockClient.streaming((request, _) async {
    final range = request.headers['Range'];
    requested.add(range);
    final from = ranges && range != null ? int.parse(RegExp(r'\d+').firstMatch(range)!.group(0)!) : 0;
    final end = cutAt ?? _bytes.length;
    final body = StreamController<List<int>>();
    for (var i = from; i < end; i += 100) {
      body.add(_bytes.sublist(i, i + 100 > end ? end : i + 100));
    }
    if (!hold) unawaited(body.close());
    return http.StreamedResponse(
      body.stream,
      from > 0 ? 206 : 200,
      headers: {if (from > 0) 'content-range': 'bytes $from-999/1000'},
    );
  });
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('kupdate_'));
  tearDown(() => dir.delete(recursive: true));

  File file(String name) => File('${dir.path}/$name');

  Future<File> run(
    _Server server, {
    KUpdateInfo? info,
    int free = 1 << 30,
    List<int>? progress,
    KCancelToken? cancel,
    void Function(int)? onProgress,
    DateTime Function()? now,
  }) => KUpdateDownloader(client: server.client, now: now).download(
    info ?? _info(),
    directory: dir.path,
    freeSpace: () async => free,
    onProgress: (bytes) {
      progress?.add(bytes);
      onProgress?.call(bytes);
    },
    cancel: cancel ?? KCancelToken(),
  );

  test('downloads, verifies with the real isolated hash and renames', () async {
    final progress = <int>[];
    var clock = DateTime(2026);
    final apk = await run(
      _Server(),
      progress: progress,
      now: () => clock = clock.add(const Duration(milliseconds: 100)),
    );
    expect(apk.path, '${dir.path}/kinora-161.apk');
    expect(await apk.readAsBytes(), _bytes);
    expect(await file('kinora-161.apk.part').exists(), isFalse);
    expect(progress.first, 0);
    expect(progress.last, 1000);
    // Throttled: one report every 250 ms, not one per piece.
    expect(progress.length, lessThan(7));
  });

  test('a verified file is not downloaded again; other versions are removed', () async {
    await file('kinora-161.apk').writeAsBytes(_bytes);
    await file('kinora-150.apk').writeAsBytes([1]);
    final server = _Server();
    await run(server, free: 0);
    expect(server.requested, isEmpty);
    expect(await file('kinora-150.apk').exists(), isFalse);
  });

  test('resumes a .part with Range', () async {
    await file('kinora-161.apk.part').writeAsBytes(_bytes.sublist(0, 400));
    final server = _Server();
    expect(await (await run(server)).readAsBytes(), _bytes);
    expect(server.requested, ['bytes=400-']);
  });

  test('starts over when the server ignores Range', () async {
    await file('kinora-161.apk.part').writeAsBytes([9, 9, 9]);
    final server = _Server(ranges: false);
    expect(await (await run(server)).readAsBytes(), _bytes);
  });

  test('a short download fails and is finished by the next attempt', () async {
    final server = _Server()..cutAt = 300;
    await expectLater(run(server), throwsA(isA<KDownloadFailure>()));
    expect(await file('kinora-161.apk.part').length(), 300);
    server.cutAt = null;
    expect(await (await run(server)).readAsBytes(), _bytes);
    expect(server.requested.last, 'bytes=300-');
  });

  test('a wrong hash deletes the file', () async {
    await expectLater(
      run(_Server(), info: _info(sha: 'b' * 64)),
      throwsA(isA<KDownloadFailure>().having((e) => e.error, 'error', KDownloadError.corrupt)),
    );
    expect(dir.listSync(), isEmpty);
  });

  test('no space: nothing is requested', () async {
    final server = _Server();
    await expectLater(
      run(server, free: 2199),
      throwsA(
        isA<KDownloadFailure>()
            .having((e) => e.error, 'error', KDownloadError.noSpace)
            .having((e) => e.missingBytes, 'missing', 1),
      ),
    );
    expect(server.requested, isEmpty);
  });

  test('a disk that fills up ends the download at once and says so', () async {
    await Link('${dir.path}/kinora-161.apk.part').create('/dev/full');
    final server = _Server()..hold = true;
    await expectLater(
      run(server, free: 2300),
      throwsA(
        isA<KDownloadFailure>()
            .having((e) => e.error, 'error', KDownloadError.noSpace)
            .having((e) => e.missingBytes, 'missing', greaterThan(0)),
      ),
    );
  }, skip: !File('/dev/full').existsSync());

  test('cancel stops at once and keeps the .part', () async {
    final server = _Server()
      ..hold = true
      ..cutAt = 500;
    final cancel = KCancelToken();
    var clock = DateTime(2026);
    await expectLater(
      run(
        server,
        cancel: cancel,
        now: () => clock = clock.add(const Duration(seconds: 1)),
        onProgress: (bytes) {
          if (bytes == 500) cancel.cancel();
        },
      ),
      throwsA(isA<KDownloadCancelled>()),
    );
    expect(await file('kinora-161.apk.part').length(), 500);
    expect(await file('kinora-161.apk').exists(), isFalse);
  });

  test('startup cleaning removes what is installed or older', () async {
    for (final name in ['kinora-159.apk', 'kinora-160.apk.part', 'kinora-161.apk', 'junk']) {
      await file(name).writeAsBytes([1]);
    }
    await KUpdateDownloader().cleanOld(dir.path, 160);
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['kinora-161.apk']);
  });
}
