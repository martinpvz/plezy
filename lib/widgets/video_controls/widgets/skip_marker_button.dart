import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focus_theme.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_source_info.dart';
import '../../../kinora/kinora.dart';
import '../../../kinora/phone_layout.dart';
import '../../../kinora/player/player_glass.dart';
import '../../../kinora/player/player_metrics.dart';
import '../../../kinora/tv/tv_focus.dart';
import '../../../theme/mono_tokens.dart';
import '../../app_icon.dart';

class SkipMarkerButton extends StatelessWidget {
  final MediaMarker marker;
  final Duration playerDuration;
  final bool hasNextEpisode;
  final bool isAutoSkipActive;
  final bool shouldShowAutoSkip;
  final int autoSkipDelay;
  final double autoSkipProgress;
  final FocusNode focusNode;
  final VoidCallback onActivate;
  final VoidCallback onFocusDown;

  /// Touch (phone/tablet) look: Kinora white pill that sinks on press, with
  /// the auto-skip countdown filling it left to right.
  final bool touchStyle;

  /// Kinora TV look: a 72 px capsule with the TV focus (scale + white ring).
  final bool tvStyle;

  const SkipMarkerButton({
    super.key,
    required this.marker,
    required this.playerDuration,
    required this.hasNextEpisode,
    required this.isAutoSkipActive,
    required this.shouldShowAutoSkip,
    required this.autoSkipDelay,
    required this.autoSkipProgress,
    required this.focusNode,
    required this.onActivate,
    required this.onFocusDown,
    this.touchStyle = false,
    this.tvStyle = false,
  });

  @override
  Widget build(BuildContext context) {
    final isCredits = marker.isCredits;
    final creditsAtEnd =
        isCredits && playerDuration > Duration.zero && (playerDuration - marker.endTime).inMilliseconds <= 1000;
    final showNextEpisode = creditsAtEnd && hasNextEpisode;
    String baseButtonText;
    if (showNextEpisode) {
      baseButtonText = t.videoControls.nextEpisode;
    } else if (isCredits) {
      baseButtonText = t.videoControls.skipCredits;
    } else if (marker.isRecap) {
      baseButtonText = t.videoControls.skipRecap;
    } else {
      baseButtonText = t.videoControls.skipIntro;
    }

    final remainingSeconds = isAutoSkipActive && shouldShowAutoSkip
        ? (autoSkipDelay - (autoSkipProgress * autoSkipDelay)).ceil().clamp(0, autoSkipDelay)
        : 0;

    final showAutoSkipCountdown = isAutoSkipActive && shouldShowAutoSkip;
    final buttonText = showAutoSkipCountdown && remainingSeconds > 0
        ? '$baseButtonText ($remainingSeconds)'
        : baseButtonText;
    final buttonIcon = showNextEpisode ? Symbols.skip_next_rounded : Symbols.fast_forward_rounded;

    if (tvStyle) {
      return _buildTvCapsule(buttonText, buttonIcon, showAutoSkipCountdown);
    }

    if (touchStyle) {
      // The glass pill shows the countdown as its fill alone: the label stays
      // the action ("Saltar intro"), the seconds go to assistive tech.
      return _buildTouchPill(context, baseButtonText, buttonText, buttonIcon, showAutoSkipCountdown);
    }

    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: _activate,
      borderRadius: tokens(context).radiusSm,
      useBackgroundFocus: true,
      focusColor: FocusTheme.onMediaFocusFill,
      autoScroll: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          onFocusDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _activate,
          borderRadius: BorderRadius.circular(tokens(context).radiusSm),
          child: Stack(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 2)),
                  ],
                ),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    Text(
                      buttonText,
                      style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: .w600),
                    ),
                    const SizedBox(width: 8),
                    AppIcon(buttonIcon, fill: 1, color: Colors.black, size: 20),
                  ],
                ),
              ),
              if (isAutoSkipActive && shouldShowAutoSkip)
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                    child: Row(
                      children: [
                        Expanded(
                          flex: (autoSkipProgress * 100).round(),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(tokens(context).radiusSm),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: ((1.0 - autoSkipProgress) * 100).round(),
                          child: Container(decoration: const BoxDecoration(color: Colors.transparent)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _activate() => onActivate();

  Widget _buildTvCapsule(String text, IconData icon, bool showCountdown) {
    return KTvFocusable(
      focusNode: focusNode,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(36)),
      semanticLabel: text,
      onSelect: _activate,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          onFocusDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        height: 72,
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.symmetric(horizontal: 36),
        decoration: const BoxDecoration(color: Color(0xD93C3C42), borderRadius: BorderRadius.all(Radius.circular(36))),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (showCountdown)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: autoSkipProgress.clamp(0.0, 1.0),
                    child: const ColoredBox(color: Color(0x33FFFFFF)),
                  ),
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 14),
                AppIcon(icon, fill: 1, color: Colors.white, size: 26),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTouchPill(BuildContext context, String text, String semanticLabel, IconData icon, bool showCountdown) {
    // Desktop window: the pill row's sizes, like the other pills of the chrome.
    final desktop = kinoraDesktop(context);
    final m = desktop ? KPlayerMetrics.desktopWindow : null;
    final height = m?.pillHeight ?? 44;
    final fontSize = m?.pillFont ?? 15;
    final iconSize = desktop ? 16.0 : 18.0;
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: _activate,
      borderRadius: KRadii.capsule,
      useBackgroundFocus: true,
      focusColor: FocusTheme.onMediaFocusFill,
      autoScroll: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          onFocusDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        button: true,
        label: semanticLabel,
        onTap: _activate,
        excludeSemantics: true,
        child: Pressable(
          onTap: _activate,
          hoverScale: 1.04,
          // The player's glass, a shade darker than the other pills so the
          // label still reads over a bright frame with the chrome hidden.
          child: GlassSurface(
            blur: kPlayerGlassBlur,
            backdrop: kPlayerGlassReadsVideo,
            tint: kSkipPillTint,
            child: SizedBox(
              height: height,
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  // Clipped here: without a backdrop pass (Android) the glass
                  // does not clip its child to the capsule.
                  if (showCountdown)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.all(Radius.circular(KRadii.capsule)),
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: autoSkipProgress.clamp(0.0, 1.0),
                          child: const ColoredBox(color: kSkipPillCountdownFill),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        Text(
                          text,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: Colors.white,
                            fontSize: fontSize,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                        const SizedBox(width: 10),
                        AppIcon(icon, fill: 1, color: Colors.white, size: iconSize),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glass tint of the touch skip pill: darker than the chrome's other pills.
@visibleForTesting
const Color kSkipPillTint = Color(0x94181A1C);

/// The auto-skip countdown fill that grows across the touch skip pill.
@visibleForTesting
const Color kSkipPillCountdownFill = Color(0x33FFFFFF);
