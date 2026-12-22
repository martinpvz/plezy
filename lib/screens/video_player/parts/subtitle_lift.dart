part of '../../video_player_screen.dart';

/// Keeps subtitles above the controls: while they are visible the subtitle
/// position is raised clear of them, and the viewer's own position comes back
/// when they hide, are locked away, or the window goes to picture in picture.
///
/// mpv: `sub-pos` (text subtitles, and styled and image ones too, see the
/// `sub-ass-override` note at startup). ExoPlayer: the native style's
/// position, which moves text cues only; its image (PGS/VOB) and ASS layers
/// stay where they are. The viewer's own position wins when it is already
/// higher, and a `sub-pos` line in their mpv.conf switches the lift off.
extension _VideoPlayerSubtitleLift on VideoPlayerScreenState {
  void _syncSubtitleLift() {
    final currentPlayer = player;
    if (!mounted || currentPlayer == null || _shuttingDown) return;
    final surface = _lastVideoLayoutSize;
    final active =
        _chromeController.controlsVisible &&
        !PipService().isPipActive.value &&
        !_isExiting.value &&
        surface != null &&
        !_appliedCustomMpvConfig.containsKey('sub-pos');
    final family = PlatformDetector.isTV()
        ? ControlsFamily.tv
        : (kinoraDesktop(context) ? ControlsFamily.desktop : ControlsFamily.touch);
    _subtitleLift.sync(
      active: active,
      userPosition: SettingsService.instance.read(SettingsService.subtitlePosition),
      coverPercent: controlsCoverPercent(family: family, surfaceHeight: surface?.height ?? 0),
    );
  }

  Future<void> _writeSubtitleLiftPosition(int position) async {
    final currentPlayer = player;
    if (currentPlayer == null) return;
    try {
      await currentPlayer.setProperty('sub-pos', position.toString());
    } catch (e) {
      appLogger.d('VideoPlayerScreen: subtitle lift not applied', error: e);
    }
    if (currentPlayer.playerType == 'exoplayer') {
      try {
        await _applyNativeSubtitleStyle(currentPlayer, SettingsService.instance, positionOverride: position);
      } catch (e) {
        appLogger.d('VideoPlayerScreen: native subtitle lift not applied', error: e);
      }
    }
  }
}
