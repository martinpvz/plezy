/// Sizes of the Kinora touch player chrome.
///
/// [phone] is the phone / tablet chrome exactly as it always was; [desktopWindow]
/// is the same chrome sized for a big window (Reproductor desktop mockup:
/// 64 px side margins, 68 / 92 / 68 transport circles, 46 px capsules, 26 px
/// title). Every widget of the chrome takes its sizes from here, so a phone
/// never reads a desktop number.
class KPlayerMetrics {
  const KPlayerMetrics({
    required this.desktop,
    required this.topInset,
    required this.closeSize,
    required this.topGap,
    required this.capsuleHeight,
    required this.iconButton,
    required this.iconSize,
    required this.speedButton,
    required this.speedFont,
    required this.chipHeight,
    required this.chipFont,
    required this.seekSize,
    required this.playSize,
    required this.centerGap,
    required this.episodeFont,
    required this.titleFont,
    required this.titleSpacing,
    required this.titleGap,
    required this.bottomPadding,
    required this.pillHeight,
    required this.pillFont,
    required this.pillGap,
    required this.timeFont,
    required this.timeGap,
    required this.knob,
    required this.knobActive,
    required this.previewWidth,
    required this.volumeBar,
    required this.volumeButton,
  });

  /// Phone and tablet. Values are the original chrome's, do not change.
  static const KPlayerMetrics phone = KPlayerMetrics(
    desktop: false,
    topInset: 20,
    closeSize: 42,
    topGap: 10,
    capsuleHeight: 42,
    iconButton: 40,
    iconSize: 21,
    speedButton: 44,
    speedFont: 13,
    chipHeight: 30,
    chipFont: 12,
    seekSize: 58,
    playSize: 78,
    centerGap: 44,
    episodeFont: 13,
    titleFont: 20,
    titleSpacing: -0.3,
    titleGap: 2,
    bottomPadding: 14,
    pillHeight: 32,
    pillFont: 13,
    pillGap: 8,
    timeFont: 12,
    timeGap: 12,
    knob: 7,
    knobActive: 11,
    previewWidth: 176,
    volumeBar: 90,
    volumeButton: 36,
  );

  /// macOS / Windows / Linux window.
  static const KPlayerMetrics desktopWindow = KPlayerMetrics(
    desktop: true,
    topInset: 28,
    closeSize: 46,
    topGap: 12,
    capsuleHeight: 46,
    iconButton: 42,
    iconSize: 21,
    speedButton: 48,
    speedFont: 14,
    chipHeight: 32,
    chipFont: 13,
    seekSize: 68,
    playSize: 92,
    centerGap: 60,
    episodeFont: 14,
    titleFont: 26,
    titleSpacing: -0.4,
    titleGap: 3,
    bottomPadding: 28,
    pillHeight: 36,
    pillFont: 14,
    pillGap: 10,
    timeFont: 13,
    timeGap: 14,
    knob: 7.5,
    knobActive: 12,
    previewWidth: 192,
    volumeBar: 110,
    volumeButton: 38,
  );

  /// Desktop window side margin of the chrome.
  static const double desktopSide = 64;

  /// Extra start inset of the top-left group on a windowed macOS player: the
  /// traffic lights go back to the system place (x 20-74, y 21-35) while the
  /// player covers the shell, right where the close button would sit. Zero in
  /// fullscreen (the lights auto-hide) and off macOS.
  static double lightsInset({required bool macOS, required bool fullscreen}) => macOS && !fullscreen ? 24 : 0;

  final bool desktop;
  final double topInset;
  final double closeSize;
  final double topGap;
  final double capsuleHeight;
  final double iconButton;
  final double iconSize;
  final double speedButton;
  final double speedFont;
  final double chipHeight;
  final double chipFont;
  final double seekSize;
  final double playSize;
  final double centerGap;
  final double episodeFont;
  final double titleFont;
  final double titleSpacing;
  final double titleGap;
  final double bottomPadding;
  final double pillHeight;
  final double pillFont;
  final double pillGap;
  final double timeFont;
  final double timeGap;
  final double knob;
  final double knobActive;
  final double previewWidth;
  final double volumeBar;
  final double volumeButton;
}
