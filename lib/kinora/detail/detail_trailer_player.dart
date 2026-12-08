import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'detail_trailer.dart';

/// [KTrailerPlayer] on the `video_player` plugin (ExoPlayer on Android,
/// AVPlayer on iOS): it decodes into a Flutter texture, which is what lets
/// the trailer live inside the scrolling hero.
///
/// It mixes with other audio, so a muted preview never takes audio focus
/// from music the user is listening to, and it does not hold the screen on.
class VideoPlayerTrailerPlayer implements KTrailerPlayer {
  VideoPlayerTrailerPlayer(KTrailerSource source)
    : _controller = VideoPlayerController.networkUrl(
        source.uri,
        httpHeaders: source.headers,
        formatHint: source.isHls ? VideoFormat.hls : null,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true, preventsDisplaySleepDuringVideoPlayback: false),
      );

  static KTrailerPlayer create(KTrailerSource source) => VideoPlayerTrailerPlayer(source);

  final VideoPlayerController _controller;
  final ValueNotifier<KTrailerPlayback> _playback = ValueNotifier<KTrailerPlayback>(const KTrailerPlayback());
  bool _disposed = false;

  @override
  ValueListenable<KTrailerPlayback> get playback => _playback;

  @override
  Future<void> prepare() async {
    _controller.addListener(_onValue);
    await _controller.initialize();
    _onValue();
  }

  void _onValue() {
    if (_disposed) return;
    final value = _controller.value;
    final next = KTrailerPlayback(
      size: value.isInitialized ? value.size : Size.zero,
      position: value.position,
      playing: value.isPlaying,
      ended: value.isInitialized && value.isCompleted,
      failed: value.hasError,
    );
    final last = _playback.value;
    if (last.size == next.size &&
        last.position == next.position &&
        last.playing == next.playing &&
        last.ended == next.ended &&
        last.failed == next.failed) {
      return;
    }
    _playback.value = next;
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);

  @override
  Widget buildView() => VideoPlayer(_controller);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_onValue);
    await _controller.dispose();
    _playback.dispose();
  }
}
