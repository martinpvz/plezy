import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../models/transcode_quality_preset.dart';
import '../../../mpv/mpv.dart';
import '../../../utils/route_lookup.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/video_controls/player_chrome_controller.dart';
import '../../motion.dart';
import '../home/tv_title_block.dart';
import '../tv_glass.dart';
import '../tv_tokens.dart';
import 'tv_osd_button.dart';
import 'tv_player_title.dart';

/// What a paused film shows once nobody touches the remote: the controls leave and what is playing stays, over a
/// darker picture.
///
/// Any key takes it away and does what it does with the controls hidden (OK plays, the arrows bring the controls);
/// Back only takes it away. It does not come over a picture the viewer cleared with Back, nor over a prompt, a panel
/// or a sheet.
class KTvPauseCard extends StatefulWidget {
  const KTvPauseCard({
    super.key,
    required this.player,
    required this.item,
    this.versionIndex = 0,
    this.convertedTo,
    required this.chrome,
    required this.canShow,
    this.hasFirstFrame,
  });

  final Player player;
  final MediaItem item;

  /// See [KTvPlayerTitle].
  final int versionIndex;
  final TranscodeQualityPreset? convertedTo;
  final PlayerChromeController chrome;

  /// False while something else asks for the viewer: the next episode, "are you still watching?"…
  final bool Function() canShow;
  final ValueListenable<bool>? hasFirstFrame;

  static const Duration idle = Duration(seconds: 6);

  @override
  State<KTvPauseCard> createState() => KTvPauseCardState();
}

class KTvPauseCardState extends State<KTvPauseCard> {
  StreamSubscription<bool>? _playing;
  Timer? _timer;
  bool _shown = false;

  /// The viewer took the controls (or this) away to see the paused picture.
  bool _cleared = false;
  bool _controlsUp = true;

  bool get isShown => _shown;

  @override
  void initState() {
    super.initState();
    _controlsUp = widget.chrome.controlsVisible;
    _listen();
    widget.chrome.addListener(_onChrome);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void _listen() {
    _playing = widget.player.streams.playing.distinct().listen((playing) {
      if (playing) {
        _timer?.cancel();
        _hide();
      } else {
        _cleared = false;
        _wait();
      }
    });
    // The stream only tells what changes from here on.
    widget.player.state.playing ? _hide() : _wait();
  }

  @override
  void didUpdateWidget(KTvPauseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) {
      unawaited(_playing?.cancel());
      _listen();
    }
    if (!identical(oldWidget.chrome, widget.chrome)) {
      oldWidget.chrome.removeListener(_onChrome);
      widget.chrome.addListener(_onChrome);
    }
    if (oldWidget.item.id != widget.item.id) _hide();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.chrome.removeListener(_onChrome);
    unawaited(_playing?.cancel());
    _timer?.cancel();
    super.dispose();
  }

  /// Back. The picture stays clear until the controls are up again.
  void dismiss() {
    _cleared = true;
    _hide();
  }

  void _hide() {
    if (_shown && mounted) setState(() => _shown = false);
  }

  void _wait() {
    _timer?.cancel();
    if (!widget.player.state.playing) _timer = Timer(KTvPauseCard.idle, _onIdle);
  }

  void _onChrome() {
    final up = widget.chrome.controlsVisible;
    if (up == _controlsUp) return;
    _controlsUp = up;
    if (up) {
      _cleared = false;
      _hide();
      _wait();
    } else if (!_shown) {
      _cleared = true;
    }
  }

  /// Runs before the key reaches the player, and leaves it to it.
  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey.isBackKey) return false;
    _hide();
    _wait();
    return false;
  }

  void _onIdle() {
    if (!mounted || _shown || _cleared) return;
    final state = widget.player.state;
    if (state.playing || state.completed) return;
    final busy =
        !(widget.hasFirstFrame?.value ?? true) ||
        !widget.canShow() ||
        PlayerChromeHold.values.any(widget.chrome.isHeld) ||
        (OverlaySheetController.maybeOf(context)?.isOpen ?? false) ||
        routeOf(context)?.isCurrent == false;
    if (busy) {
      _wait();
      return;
    }
    // Before hiding the controls, so the listener knows who did it.
    setState(() => _shown = true);
    widget.chrome.hide();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: KMotion.d(context, const Duration(milliseconds: 450)),
        reverseDuration: KMotion.d(context, const Duration(milliseconds: 180)),
        child: _shown ? _Card(widget) : const SizedBox.shrink(),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.of);

  final KTvPauseCard of;

  /// Above where a line of subtitles would be on the paused picture.
  static const double _bottom = 150;

  @override
  Widget build(BuildContext context) {
    return KTvCanvas(
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0x66000000)),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xBF000000), Color(0x66000000), Color(0x00000000)],
              stops: [0, 0.45, 1],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: KTv.padV,
                right: KTv.padH,
                child: KTvOsdClock(player: of.player),
              ),
              Positioned(
                left: KTv.padH,
                bottom: _bottom,
                width: 1100,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.kinoraPlayer.watching,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: Color(0xA6FFFFFF),
                      ),
                    ),
                    const SizedBox(height: 18),
                    KTvPlayerTitle(
                      item: of.item,
                      versionIndex: of.versionIndex,
                      convertedTo: of.convertedTo,
                      logoWidth: 720,
                      logoHeight: 130,
                      fontSize: 92,
                      lineSize: 30,
                    ),
                    const SizedBox(height: 22),
                    KTvSynopsis(item: of.item, width: 960, fontSize: 28),
                  ],
                ),
              ),
              const Positioned(
                right: KTv.padH,
                bottom: _bottom,
                child: DecoratedBox(
                  decoration: KTvGlassDecoration(),
                  child: SizedBox.square(
                    dimension: 112,
                    child: Center(
                      child: IconTheme(
                        data: IconThemeData(color: Colors.white),
                        child: KTvPlayPauseGlyph(playing: true),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
