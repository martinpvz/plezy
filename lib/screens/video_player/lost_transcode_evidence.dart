import '../../mpv/models.dart';

/// Tells a transcode whose server session ended from any other 404 in the log.
///
/// mpv's log is shared by everything it fetches: a sidecar subtitle the server
/// no longer has logs "HTTP error 404" too, and reloading the video for that
/// would stop the film. The video stream names itself: ffmpeg's hls demuxer
/// logs "Failed to open segment N of playlist M" or "Failed to reload
/// playlist M" for the stream it plays, and the http layer's "keepalive
/// request failed for `url` ... 404" is a 404 on a stream already open. A 404
/// counts only together with one of those, in either order, within [window]
/// and within one open ([reset]).
class LostTranscodeEvidence {
  LostTranscodeEvidence({this.window = const Duration(seconds: 15), DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Duration window;
  final DateTime Function() _now;

  DateTime? _saw404;
  DateTime? _sawStreamFailure;

  static final _hlsStreamFailure = RegExp(r'Failed to (?:open segment|reload playlist)', caseSensitive: false);
  // AVERROR_HTTP_NOT_FOUND, which ffmpeg prints as a number in this message.
  static final _keepalive404 = RegExp(r'keepalive request failed for .*(?:404|-875574520)', caseSensitive: false);

  /// Feeds one log line; true when this line completes a 404 + stream failure
  /// pair. The evidence is spent then, so one session loss starts one recovery.
  bool add(String logText) {
    final now = _now();
    var is404 = PlayerError.httpStatusFromLog(logText) == 404;
    var isStream = _hlsStreamFailure.hasMatch(logText);
    if (_keepalive404.hasMatch(logText)) {
      is404 = true;
      isStream = true;
    }
    if (is404) _saw404 = now;
    if (isStream) _sawStreamFailure = now;
    final a = _saw404;
    final b = _sawStreamFailure;
    if (a == null || b == null) return false;
    if (a.difference(b).abs() > window || now.difference(a) > window || now.difference(b) > window) return false;
    reset();
    return true;
  }

  void reset() {
    _saw404 = null;
    _sawStreamFailure = null;
  }
}
