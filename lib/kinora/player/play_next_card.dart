import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focus_theme.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/video_controls/player_chrome_controller.dart';
import '../glass.dart';
import '../motion.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../tokens.dart';
import '../tv/tv_layout.dart';
import 'player_glass.dart';
import 'player_metrics.dart';
import '../../utils/formatters.dart';

/// The light fill that grows across the primary pill of a prompt while its
/// countdown runs (same colour as the skip pill's auto-skip fill).
@visibleForTesting
const Color kPromptCountdownFill = Color(0x33FFFFFF);

/// Whether the Kinora touch / desktop prompt look applies (phone, tablet and
/// desktop app; never TV, which has its own cards, and never Plezy's layout).
bool kinoraPromptLook(BuildContext context) => kinoraPhoneLayout(context) && !kinoraTvLayout(context);

/// Places a prompt card bottom right of the player, inside the safe area
/// (desktop: the chrome's window margins), lifting above the chrome while it
/// is up.
class KPlayerPromptPosition extends StatelessWidget {
  const KPlayerPromptPosition({super.key, required this.chromeController, required this.child});

  final PlayerChromeController chromeController;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final desktop = kinoraDesktop(context);
    final pad = MediaQuery.paddingOf(context);
    final side = desktop ? KPlayerMetrics.desktopSide : 16.0;
    final bottomRest = desktop ? 40.0 : 16.0;
    final bottomRaised = desktop ? 150.0 : 92.0;
    final reduced = KMotion.reduced(context);
    return ValueListenableBuilder<bool>(
      valueListenable: chromeController,
      builder: (context, controlsShown, child) => AnimatedPositioned(
        duration: reduced ? Duration.zero : KMotion.normal,
        curve: KMotion.easeOut,
        right: pad.right + side,
        bottom: pad.bottom + (controlsShown ? bottomRaised : bottomRest),
        child: child!,
      ),
      child: child,
    );
  }
}

/// Drives a prompt's countdown fill. [countdown] holds whole seconds left
/// (<= 0: no countdown running); [total] is the configured length. The fill
/// runs linearly between ticks (it jumps per second under reduced motion), so
/// it reaches the end as the countdown does. [builder] gets the fill (null
/// while nothing counts down) and the whole seconds left.
class KCountdownFill extends StatefulWidget {
  const KCountdownFill({super.key, required this.countdown, required this.total, required this.builder});

  final ValueListenable<int> countdown;
  final int total;
  final Widget Function(BuildContext context, Animation<double>? fill, int seconds) builder;

  @override
  State<KCountdownFill> createState() => _KCountdownFillState();
}

class _KCountdownFillState extends State<KCountdownFill> with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(vsync: this);
  late int _total = math.max(widget.total, 1);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.countdown.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _sync();
    }
  }

  @override
  void didUpdateWidget(KCountdownFill old) {
    super.didUpdateWidget(old);
    if (old.countdown != widget.countdown) {
      old.countdown.removeListener(_sync);
      widget.countdown.addListener(_sync);
    }
    if (widget.total > _total) _total = widget.total;
  }

  void _sync() {
    if (!mounted) return;
    final c = widget.countdown.value;
    if (c <= 0) {
      _fill.stop();
      return;
    }
    // A countdown that starts above the configured length (a retry uses its
    // own) widens the scale instead of overflowing the pill.
    if (c > _total) _total = c;
    final from = (_total - c) / _total;
    final to = (_total - c + 1) / _total;
    _fill.value = from;
    if (!KMotion.reduced(context)) {
      _fill.animateTo(to, duration: const Duration(seconds: 1), curve: Curves.linear);
    }
  }

  @override
  void dispose() {
    widget.countdown.removeListener(_sync);
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.countdown,
      builder: (context, seconds, _) => widget.builder(context, seconds > 0 ? _fill : null, seconds),
    );
  }
}

/// The glass card both prompts share: [content] row on top, [actions] below.
class _PromptCard extends StatelessWidget {
  const _PromptCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final desktop = kinoraDesktop(context);
    final reduced = KMotion.reduced(context);
    final card = SizedBox(
      width: desktop ? 440 : 344,
      child: GlassSurface(
        blur: kPlayerGlassBlur,
        backdrop: kPlayerGlassReadsVideo,
        borderRadius: BorderRadius.all(Radius.circular(desktop ? 24 : 22)),
        padding: EdgeInsets.all(desktop ? 14 : 12),
        child: child,
      ),
    );
    if (reduced) return card;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.normal,
      curve: KMotion.easeOut,
      child: card,
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child),
      ),
    );
  }
}

/// Glass pill of the prompts: the skip pill's glass, white Inter label
/// centred, [fill] growing left to right across it when set.
class _PromptPill extends StatelessWidget {
  const _PromptPill({
    required this.label,
    required this.semanticLabel,
    required this.focusNode,
    required this.onTap,
    this.icon,
    this.fill,
    this.onNavigateLeft,
    this.onNavigateRight,
  });

  final String label;
  final String semanticLabel;
  final IconData? icon;
  final Animation<double>? fill;
  final FocusNode focusNode;
  final VoidCallback onTap;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateRight;

  @override
  Widget build(BuildContext context) {
    final desktop = kinoraDesktop(context);
    final height = desktop ? KPlayerMetrics.desktopWindow.pillHeight : 44.0;
    final fontSize = desktop ? KPlayerMetrics.desktopWindow.pillFont : 15.0;
    final fill = this.fill;
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: onTap,
      borderRadius: KRadii.capsule,
      useBackgroundFocus: true,
      focusColor: FocusTheme.onMediaFocusFill,
      autoScroll: false,
      onNavigateLeft: onNavigateLeft,
      onNavigateRight: onNavigateRight,
      onNavigateUp: () {},
      onNavigateDown: () {},
      onKeyEvent: (node, event) {
        // Keep the arrows on the card, whichever way they point.
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.arrowUp || event.logicalKey == LogicalKeyboardKey.arrowDown)) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        button: true,
        label: semanticLabel,
        onTap: onTap,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          hoverScale: 1.03,
          child: GlassSurface(
            blur: kPlayerGlassBlur,
            backdrop: kPlayerGlassReadsVideo,
            tint: kPromptPillTint,
            shadow: false,
            child: SizedBox(
              height: height,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Clipped here: without a backdrop pass (Android) the glass
                  // does not clip its child to the capsule.
                  if (fill != null)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.all(Radius.circular(KRadii.capsule)),
                        child: AnimatedBuilder(
                          animation: fill,
                          builder: (context, _) => FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: fill.value.clamp(0.0, 1.0),
                            child: const ColoredBox(color: kPromptCountdownFill),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              color: Colors.white,
                              fontSize: fontSize,
                              fontWeight: FontWeight.w600,
                              height: 1,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                          ),
                        ),
                        if (icon != null) ...[
                          const SizedBox(width: 8),
                          AppIcon(icon, fill: 1, color: Colors.white, size: desktop ? 16.0 : 18.0),
                        ],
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

/// Same tint as the skip pill's glass.
@visibleForTesting
const Color kPromptPillTint = Color(0x94181A1C);

class _Actions extends StatelessWidget {
  const _Actions({required this.primary, required this.secondary});

  final Widget primary;
  final Widget secondary;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: primary),
        const SizedBox(width: 8),
        secondary,
      ],
    );
  }
}

TextStyle _text(double size, FontWeight weight, Color color) =>
    TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color, height: 1.25);

/// End-of-episode prompt of the Kinora phone / tablet / desktop player: a
/// glass card with the next episode's still, its title and two glass pills.
/// The primary pill is the skip pill's look; its auto-play countdown is only
/// the fill growing across it (the seconds are in its semantics label).
///
/// Behaviour is the player's: [countdown] is its auto-play seconds
/// (<= 0: waiting for a press), [onPlayNext] / [onCancel] its callbacks and
/// the two focus nodes the ones it focuses.
class KPlayNextCard extends StatelessWidget {
  const KPlayNextCard({
    super.key,
    required this.episode,
    required this.countdown,
    required this.totalSeconds,
    required this.thumbnail,
    required this.confirmFocusNode,
    required this.cancelFocusNode,
    required this.onPlayNext,
    required this.onCancel,
  });

  final MediaItem episode;
  final ValueListenable<int> countdown;

  /// The configured countdown length (`SettingsService.playNextCountdown`).
  final int totalSeconds;
  final Widget? thumbnail;
  final FocusNode confirmFocusNode;
  final FocusNode cancelFocusNode;
  final VoidCallback onPlayNext;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final desktop = kinoraDesktop(context);
    final thumbWidth = desktop ? 168.0 : 128.0;
    final season = episode.parentIndex;
    final number = episode.index;
    final eyebrow = season != null && number != null
        ? '${t.kinoraPlayer.nextEpisode} · ${seasonEpisodeCode(season, number)}'
        : t.kinoraPlayer.nextEpisode;
    return _PromptCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: thumbWidth,
                height: thumbWidth * 9 / 16,
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(
                  color: Color(0x33FFFFFF),
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
                child: thumbnail,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(12, FontWeight.w500, const Color(0xB3FFFFFF)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      episode.title ?? '',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: _text(desktop ? 16 : 14.5, FontWeight.w600, Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          KCountdownFill(
            countdown: countdown,
            total: totalSeconds,
            builder: (context, fill, seconds) => _Actions(
              primary: _PromptPill(
                label: t.videoControls.nextEpisode,
                // Seconds only for assistive tech.
                semanticLabel: seconds > 0 ? '${t.videoControls.nextEpisode} ($seconds)' : t.videoControls.nextEpisode,
                icon: Symbols.skip_next_rounded,
                fill: fill,
                focusNode: confirmFocusNode,
                onTap: onPlayNext,
                onNavigateLeft: cancelFocusNode.requestFocus,
              ),
              secondary: _PromptPill(
                label: t.common.cancel,
                semanticLabel: t.common.cancel,
                focusNode: cancelFocusNode,
                onTap: onCancel,
                onNavigateRight: confirmFocusNode.requestFocus,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Are you still watching?" prompt in the same look: [countdown] (seconds
/// until playback pauses) grows as a fill across the continue pill.
class KStillWatchingCard extends StatelessWidget {
  const KStillWatchingCard({
    super.key,
    required this.countdown,
    required this.totalSeconds,
    required this.continueFocusNode,
    required this.pauseFocusNode,
    required this.onContinue,
    required this.onPause,
  });

  final ValueListenable<int> countdown;
  final int totalSeconds;
  final FocusNode continueFocusNode;
  final FocusNode pauseFocusNode;
  final VoidCallback onContinue;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) {
    final desktop = kinoraDesktop(context);
    return _PromptCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(t.videoControls.stillWatching, style: _text(desktop ? 17 : 16, FontWeight.w600, Colors.white)),
          ),
          const SizedBox(height: 12),
          KCountdownFill(
            countdown: countdown,
            total: totalSeconds,
            builder: (context, fill, seconds) => _Actions(
              primary: _PromptPill(
                label: t.videoControls.continueWatching,
                semanticLabel: seconds > 0
                    ? '${t.videoControls.continueWatching} (${t.videoControls.pausingIn(seconds: '$seconds')})'
                    : t.videoControls.continueWatching,
                fill: fill,
                focusNode: continueFocusNode,
                onTap: onContinue,
                onNavigateLeft: pauseFocusNode.requestFocus,
              ),
              secondary: _PromptPill(
                label: t.videoControls.pauseButton,
                semanticLabel: t.videoControls.pauseButton,
                focusNode: pauseFocusNode,
                onTap: onPause,
                onNavigateRight: continueFocusNode.requestFocus,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
