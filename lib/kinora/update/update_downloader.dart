import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../utils/app_logger.dart';
import 'update_manifest.dart';

enum KDownloadError { network, noSpace, corrupt }

class KDownloadFailure implements Exception {
  const KDownloadFailure(this.error, {this.missingBytes = 0});

  final KDownloadError error;

  /// With [KDownloadError.noSpace]: how much has to be freed.
  final int missingBytes;

  @override
  String toString() => 'KDownloadFailure(${error.name})';
}

class KDownloadCancelled implements Exception {}

class KCancelToken {
  final _done = Completer<void>();

  bool get isCancelled => _done.isCompleted;
  Future<void> get cancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

Future<String> _sha256Of(String path) async => (await sha256.bind(File(path).openRead()).first).toString();

/// Hashes off the UI isolate.
Future<String> _sha256Isolated(String path) => Isolate.run(() => _sha256Of(path));

/// Downloads an APK to `kinora-<versionCode>.apk` through a `.part` file that a
/// later attempt resumes, and checks its size and SHA-256.
class KUpdateDownloader {
  KUpdateDownloader({
    http.Client Function()? client,
    Future<String> Function(String path)? hash,
    DateTime Function()? now,
    this.stall = const Duration(seconds: 30),
  }) : _client = client ?? http.Client.new,
       _hash = hash ?? _sha256Isolated,
       _now = now ?? DateTime.now;

  final http.Client Function() _client;
  final Future<String> Function(String path) _hash;
  final DateTime Function() _now;
  final Duration stall;

  static const _progressEvery = Duration(milliseconds: 250);
  static final _fileName = RegExp(r'^kinora-(\d+)\.apk(\.part)?$');

  /// The APK plus the installer's own copy of it, with some air.
  static const _spaceFactor = 2.2;

  String _name(int versionCode) => 'kinora-$versionCode.apk';

  /// Removes downloads that are no newer than [installedCode] or not ours.
  Future<void> cleanOld(String directory, int installedCode) async {
    await _delete(directory, (name) {
      final code = int.tryParse(_fileName.firstMatch(name)?.group(1) ?? '');
      return code == null || code <= installedCode;
    });
  }

  Future<void> _delete(String directory, bool Function(String name) which) async {
    final dir = Directory(directory);
    try {
      if (!await dir.exists()) return;
      await for (final entry in dir.list()) {
        if (which(entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty))) await entry.delete(recursive: true);
      }
    } on FileSystemException catch (e) {
      appLogger.d('Could not clean old updates', error: e);
    }
  }

  /// The verified APK of [info] in [directory], downloading what is missing.
  /// Throws [KDownloadFailure] or [KDownloadCancelled].
  Future<File> download(
    KUpdateInfo info, {
    required String directory,
    required Future<int> Function() freeSpace,
    required void Function(int received) onProgress,
    required KCancelToken cancel,
  }) async {
    try {
      final name = _name(info.versionCode);
      final target = File('$directory/$name');
      final part = File('$directory/$name.part');
      await Directory(directory).create(recursive: true);
      await _delete(directory, (other) => other != name && other != '$name.part');

      if (await target.exists()) {
        if (await target.length() == info.size && await _hash(target.path) == info.sha256) {
          onProgress(info.size);
          return target;
        }
        await target.delete();
      }

      var have = await part.exists() ? await part.length() : 0;
      if (have > info.size) {
        await part.delete();
        have = 0;
      }
      final missing = _spaceNeeded(info, have) - await freeSpace();
      if (missing > 0) throw KDownloadFailure(KDownloadError.noSpace, missingBytes: missing);

      if (have < info.size) await _fetch(info, part, have, onProgress, cancel);
      if (cancel.isCancelled) throw KDownloadCancelled();

      // A short file stays for the next attempt to finish.
      if (await part.length() < info.size) throw const KDownloadFailure(KDownloadError.network);
      if (await part.length() != info.size || await _hash(part.path) != info.sha256) {
        await part.delete();
        throw const KDownloadFailure(KDownloadError.corrupt);
      }
      if (cancel.isCancelled) throw KDownloadCancelled();
      return await part.rename(target.path);
    } on KDownloadFailure {
      rethrow;
    } on KDownloadCancelled {
      rethrow;
    } catch (e) {
      appLogger.d('Update download failed', error: e);
      if (cancel.isCancelled) throw KDownloadCancelled();
      final full = e is FileSystemException && e.osError?.errorCode == 28; // ENOSPC
      if (!full) throw const KDownloadFailure(KDownloadError.network);
      throw KDownloadFailure(
        KDownloadError.noSpace,
        missingBytes: await _missingNow(info, File('$directory/${_name(info.versionCode)}.part'), freeSpace),
      );
    }
  }

  int _spaceNeeded(KUpdateInfo info, int have) => (info.size * _spaceFactor).ceil() - have;

  /// What a disk that filled up halfway is short of. Never 0: it did not fit.
  Future<int> _missingNow(KUpdateInfo info, File part, Future<int> Function() freeSpace) async {
    try {
      final needed = _spaceNeeded(info, await part.exists() ? await part.length() : 0);
      return math.max(needed - await freeSpace(), 1);
    } catch (e) {
      appLogger.d('Could not measure the free space', error: e);
      return _spaceNeeded(info, 0);
    }
  }

  Future<void> _fetch(
    KUpdateInfo info,
    File part,
    int have,
    void Function(int received) onProgress,
    KCancelToken cancel,
  ) async {
    final client = _client();
    // Closing the client aborts a connection that is waiting for bytes.
    unawaited(cancel.cancelled.then((_) => client.close()));
    try {
      var from = have;
      var response = await _get(client, info.url, from, cancel);
      if (from > 0 && response.statusCode == 416) {
        await response.stream.listen(null).cancel();
        from = 0;
        response = await _get(client, info.url, from, cancel);
      }
      final resumed =
          from > 0 &&
          response.statusCode == 206 &&
          (response.headers['content-range']?.startsWith('bytes $from-') ?? false);
      if (!resumed && response.statusCode != 200) throw const KDownloadFailure(KDownloadError.network);

      var received = resumed ? from : 0;
      onProgress(received);
      var reported = _now();
      final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
      final done = Completer<void>();
      var flushing = Future<void>.value();
      late final StreamSubscription<List<int>> chunks;
      chunks = response.stream
          .timeout(stall)
          .listen(
            (chunk) {
              received += chunk.length;
              if (received > info.size) {
                if (!done.isCompleted) done.completeError(const KDownloadFailure(KDownloadError.corrupt));
                return;
              }
              sink.add(chunk);
              final now = _now();
              if (now.difference(reported) >= _progressEvery || received == info.size) {
                reported = now;
                onProgress(received);
              }
              // Hold the socket while the disk catches up. A disk that fills up
              // ends the download here.
              flushing = sink.flush().then<void>(
                (_) {},
                onError: (Object e) {
                  if (!done.isCompleted) done.completeError(e);
                },
              );
              chunks.pause(flushing);
            },
            onError: (Object e) {
              if (!done.isCompleted) done.completeError(e);
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      try {
        await Future.any([done.future, cancel.cancelled]);
        if (cancel.isCancelled) throw KDownloadCancelled();
      } finally {
        unawaited(chunks.cancel());
        // The sink refuses to close in the middle of a flush.
        await flushing;
        try {
          await sink.close();
        } on FileSystemException catch (e) {
          // The first error is the one to report; the size and the hash are
          // checked either way.
          appLogger.d('Could not close the update file', error: e);
        }
      }
    } on KDownloadFailure catch (e) {
      if (e.error == KDownloadError.corrupt && await part.exists()) await part.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<http.StreamedResponse> _get(http.Client client, Uri url, int from, KCancelToken cancel) {
    final request = http.Request('GET', url);
    if (from > 0) request.headers['Range'] = 'bytes=$from-';
    return Future.any([
      client.send(request).timeout(stall),
      cancel.cancelled.then<http.StreamedResponse>((_) => throw KDownloadCancelled()),
    ]);
  }
}
