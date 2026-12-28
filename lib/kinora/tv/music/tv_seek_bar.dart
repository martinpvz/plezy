import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../media/stepped_seek.dart';
import '../../../services/music/music_playback_service.dart';
import '../tv_tokens.dart';
import 'tv_music_widgets.dart';

/// The progress line of the TV player: a white line over a grey track, the
/// time played on its left and the time left (with a minus) on its right.
///
/// It is its own repaint boundary and it shows whole seconds, so it repaints
/// once a second at most however often the position stream ticks. Focused (Up
/// from the controls) it grows a little with a round marker, and Left / Right
/// seek 10 s with the same accelerating key repeat as the video timeline
/// ([DebouncedSeekAccumulator]).
class KTvSeekBar extends StatefulWidget {
  const KTvSeekBar({
    super.key,
    required this.trackKey,
    required this.focusNode,
    this.onUp,
    this.onDown,
    this.onBack,
    this.width = 940,
  });

  final String trackKey;
  final FocusNode focusNode;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback? onBack;
  final double width;

  @override
  State<KTvSeekBar> createState() => _KTvSeekBarState();
}

class _KTvSeekBarState extends State<KTvSeekBar> {
  static const int _baseStepMs = 10000;

  /// What the bar shows: whole seconds played and the track length.
  final ValueNotifier<(Duration, Duration)> _view = ValueNotifier((Duration.zero, Duration.zero));
  StreamSubscription<Duration>? _sub;
  late final DebouncedSeekAccumulator _keySeek;
  int _repeat = 0;
  LogicalKeyboardKey? _direction;
  late bool _focused = widget.focusNode.hasFocus;

  @override
  void initState() {
    super.initState();
    final service = context.read<MusicPlaybackService>();
    _keySeek = DebouncedSeekAccumulator(
      currentPosition: () => context.read<MusicPlaybackService>().position,
      duration: () => context.read<MusicPlaybackService>().duration ?? Duration.zero,
      seek: (target) {
        final service = context.read<MusicPlaybackService>();
        if (service.currentTrack?.globalKey == widget.trackKey) unawaited(service.seek(target));
      },
      playheadJumps: service.playheadJumpStream,
      onChanged: () {
        if (mounted) _publish(service.position);
      },
    );
    _sub = service.positionStream.listen(_publish);
    _publish(service.position);
  }

  @override
  void didUpdateWidget(KTvSeekBar old) {
    super.didUpdateWidget(old);
    if (old.trackKey == widget.trackKey) return;
    _keySeek.cancel();
    _resetRepeat();
    _publish(Duration.zero);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _keySeek.dispose();
    _view.dispose();
    super.dispose();
  }

  void _resetRepeat() {
    _repeat = 0;
    _direction = null;
  }

  /// Shows [position] (or the pending seek target), rounded down to the second.
  void _publish(Duration position) {
    final service = context.read<MusicPlaybackService>();
    final shown = _keySeek.pendingPosition ?? position;
    final length = service.duration ?? Duration.zero;
    final clamped = length > Duration.zero && shown > length ? length : shown;
    final value = (Duration(seconds: clamped.inSeconds), Duration(seconds: length.inSeconds));
    if (_view.value != value) _view.value = value;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent && (key.isLeftKey || key.isRightKey)) {
      _keySeek.flush();
      _resetRepeat();
      return KeyEventResult.handled;
    }
    if (widget.onBack != null) {
      final back = handleBackKeyAction(event, widget.onBack!);
      if (back != KeyEventResult.ignored) return back;
    }
    if (!event.isActionable) return KeyEventResult.ignored;
    if (key.isUpKey) {
      widget.onUp?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      widget.onDown?.call();
      return KeyEventResult.handled;
    }
    if (key.isLeftKey || key.isRightKey) {
      final length = context.read<MusicPlaybackService>().duration;
      if (length == null || length.inMilliseconds <= 0) return KeyEventResult.handled;
      if (_direction != key) {
        _direction = key;
        _repeat = 0;
      }
      if (event is KeyRepeatEvent) _repeat++;
      final multiplier = event is KeyRepeatEvent ? steppedSeekMultiplier(_repeat) : 1.0;
      final step = Duration(milliseconds: (_baseStepMs * multiplier).round());
      _keySeek.seekBy(key.isRightKey ? step : -step);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      descendantsAreFocusable: false,
      onKeyEvent: _onKey,
      onFocusChange: (focused) {
        if (!focused) {
          _keySeek.flush();
          _resetRepeat();
        }
        setState(() => _focused = focused);
      },
      child: Semantics(
        slider: true,
        focusable: true,
        focused: _focused,
        child: RepaintBoundary(
          child: SizedBox(
            width: widget.width,
            child: ValueListenableBuilder<(Duration, Duration)>(
              valueListenable: _view,
              builder: (context, view, _) {
                final (played, length) = view;
                final fraction = length > Duration.zero ? (played.inSeconds / length.inSeconds).clamp(0.0, 1.0) : 0.0;
                final timeStyle = KTvMusic.text(
                  KTv.textSmall,
                  weight: FontWeight.w600,
                  color: _focused ? KTvMusic.white : KTvMusic.quiet,
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 24,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _LinePainter(fraction: fraction, focused: _focused),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(kTvMusicClock(played), style: timeStyle),
                        const Spacer(),
                        if (length > Duration.zero)
                          Text(kTvMusicClock(length - played, remaining: true), style: timeStyle),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter({required this.fraction, required this.focused});

  final double fraction;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final h = focused ? 10.0 : 6.0;
    final y = size.height / 2;
    final track = RRect.fromRectAndRadius(Rect.fromLTWH(0, y - h / 2, size.width, h), Radius.circular(h / 2));
    canvas.drawRRect(track, Paint()..color = const Color(0x40FFFFFF));
    final fillWidth = size.width * fraction;
    if (fillWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, y - h / 2, fillWidth.clamp(h, size.width), h), Radius.circular(h / 2)),
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
    if (focused) {
      canvas.drawCircle(Offset(fillWidth.clamp(0, size.width), y), 11, Paint()..color = const Color(0xFFFFFFFF));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.fraction != fraction || old.focused != focused;
}
