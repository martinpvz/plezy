import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../../media/theme_audio_source.dart';

/// What a [ThemeMusicPlayer] reports while it plays.
@immutable
class ThemeMusicPlayback {
  const ThemeMusicPlayback({this.ended = false, this.failed = false});

  /// The tune played to its end.
  final bool ended;
  final bool failed;
}

/// The audio-only player behind the series theme music. The controller only
/// talks to this interface; tests hand it a fake.
abstract class ThemeMusicPlayer {
  /// Opens the stream; throws when it cannot be opened.
  Future<void> prepare();
  Future<void> play();
  Future<void> setVolume(double volume);
  ValueListenable<ThemeMusicPlayback> get playback;

  /// Stops playback and frees the decoder.
  Future<void> dispose();
}

typedef ThemeMusicPlayerFactory = ThemeMusicPlayer Function(ThemeAudioSource source);

/// [ThemeMusicPlayer] on the `video_player` plugin (already a dependency, and
/// it plays an audio-only URL). It mixes with other audio, so it never takes
/// audio focus from music the user is listening to, and it plays once.
class VideoPlayerThemeMusicPlayer implements ThemeMusicPlayer {
  VideoPlayerThemeMusicPlayer(ThemeAudioSource source)
    : _controller = VideoPlayerController.networkUrl(
        source.uri,
        httpHeaders: source.headers,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true, preventsDisplaySleepDuringVideoPlayback: false),
      );

  static ThemeMusicPlayer create(ThemeAudioSource source) => VideoPlayerThemeMusicPlayer(source);

  final VideoPlayerController _controller;
  final ValueNotifier<ThemeMusicPlayback> _playback = ValueNotifier<ThemeMusicPlayback>(const ThemeMusicPlayback());
  bool _disposed = false;

  @override
  ValueListenable<ThemeMusicPlayback> get playback => _playback;

  @override
  Future<void> prepare() async {
    _controller.addListener(_onValue);
    await _controller.initialize();
    // Released while it was opening (a timeout, or the page left).
    if (_disposed) return;
    await _controller.setLooping(false);
  }

  void _onValue() {
    if (_disposed) return;
    final value = _controller.value;
    final next = ThemeMusicPlayback(ended: value.isInitialized && value.isCompleted, failed: value.hasError);
    final last = _playback.value;
    if (last.ended == next.ended && last.failed == next.failed) return;
    _playback.value = next;
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_onValue);
    _playback.dispose();
    await _controller.dispose();
  }
}
