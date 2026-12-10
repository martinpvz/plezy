import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

/// Runs [computation] in a background isolate via [Isolate.run].
///
/// Falls back to synchronous execution when the isolate infrastructure is
/// unavailable (e.g. iOS killed background isolates while the app was
/// suspended).
Future<R> tryIsolateRun<R>(R Function() computation) async {
  try {
    return await Isolate.run(computation);
  } on StateError {
    return computation();
  } on ArgumentError catch (e) {
    if (!e.toString().contains('Illegal argument in isolate message')) rethrow;
    return computation();
  }
}

/// Bodies smaller than this are processed inline on the calling isolate.
///
/// Spawning an isolate costs ~1 ms plus scheduling, while decoding + mapping a
/// 64 KB JSON body costs well under that, so the hop only pays off above it.
const int kInlineJsonProcessLimit = 64 * 1024;

/// Decodes UTF-8 [bytes] as JSON, leniently like the HTTP client does.
dynamic decodeJsonBytes(Uint8List bytes) => jsonDecode(utf8.decode(bytes, allowMalformed: true));

/// Maps one JSON response body to a result without ever sending a decoded JSON
/// graph through an isolate port (a deep copy on the calling isolate).
///
/// * Large raw body: [bytes] (a cheap memcpy) goes into ONE isolate that
///   decodes and runs [process]; only the result comes back, by move.
/// * Small body, or no raw bytes available: [process] runs inline on [data].
/// * [data] null with [bytes] set (a body the HTTP client left undecoded):
///   always the isolate, whatever its size.
///
/// [process] MUST be a top-level or static function (or a closure capturing
/// only sendable values) so the isolate closure never captures `this` or the
/// decoded graph.
Future<R> processJsonOffThread<R, A>({
  required Uint8List? bytes,
  required dynamic data,
  required A args,
  required R Function(dynamic decoded, A args) process,
}) async {
  if (bytes == null || (data != null && bytes.length < kInlineJsonProcessLimit)) {
    return process(data, args);
  }
  return _decodeAndProcessIsolate(bytes, args, process);
}

// Separate scope so the isolate closure can only capture [bytes], [args] and
// [process], never the decoded graph or an enclosing `this`.
Future<R> _decodeAndProcessIsolate<R, A>(Uint8List bytes, A args, R Function(dynamic, A) process) {
  return tryIsolateRun(() => process(decodeJsonBytes(bytes), args));
}
