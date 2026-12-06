import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_wrapper.dart';
import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';

/// Wide white "Reproducir" pill (black label). [progress] (0–1) draws a small
/// black resume bar after the label. [trailing] adds a split segment (e.g. the
/// version chooser) separated by a hairline.
class KPlayPill extends StatelessWidget {
  const KPlayPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Symbols.play_arrow_rounded,
    this.progress,
    this.focusNode,
    this.semanticsLabel,
    this.onTrailingTap,
    this.trailingTooltip,
    this.onNavigateUp,
    this.onNavigateDown,
    this.height = 48,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final double? progress;
  final FocusNode? focusNode;
  final String? semanticsLabel;
  final VoidCallback? onTrailingTap;
  final String? trailingTooltip;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final main = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, fill: 1, size: 22, color: Colors.black),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: Colors.black,
            ),
          ),
        ),
        if (p != null && p > 0) ...[
          const SizedBox(width: 10),
          Container(
            width: 34,
            height: 4,
            decoration: const BoxDecoration(
              color: Color(0x33000000),
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: p.clamp(0.06, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.all(Radius.circular(2))),
                child: SizedBox.expand(),
              ),
            ),
          ),
        ],
      ],
    );

    Widget body = Semantics(
      label: semanticsLabel ?? label,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: main),
    );
    body = Pressable(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Center(child: body),
      ),
    );

    final trailingTap = onTrailingTap;
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: onTap,
      onNavigateUp: onNavigateUp,
      onNavigateDown: onNavigateDown,
      borderRadius: height / 2,
      disableScale: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xF5FFFFFF), borderRadius: BorderRadius.circular(height / 2)),
        child: trailingTap == null
            ? body
            : Row(
                children: [
                  Expanded(child: body),
                  Container(width: 1, height: height * 0.5, color: const Color(0x26000000)),
                  Tooltip(
                    message: trailingTooltip ?? '',
                    child: Pressable(
                      onTap: trailingTap,
                      child: SizedBox(
                        width: 44,
                        height: height,
                        child: const Center(
                          child: AppIcon(Symbols.keyboard_arrow_down_rounded, size: 22, color: Colors.black),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Liquid-glass circle button (watchlist, download, ⋯, back, share).
class KGlassIconButton extends StatelessWidget {
  const KGlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 48,
    this.focusNode,
    this.onNavigateUp,
    this.onNavigateDown,
    this.iconColor = Colors.white,
    this.iconSize = 22,
    this.fill = 0,
    this.child,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;
  final Color iconColor;
  final double iconSize;
  final double fill;

  /// Replaces the icon (e.g. a progress ring) when set.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    Widget button = GlassCircle(
      size: size,
      child:
          child ??
          AppIcon(icon, size: iconSize, fill: fill, color: enabled ? iconColor : iconColor.withValues(alpha: 0.4)),
    );
    button = Pressable(onTap: onTap, child: button);
    button = Semantics(button: true, enabled: enabled, label: tooltip, child: button);
    if (tooltip != null) button = Tooltip(message: tooltip!, child: button);
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: onTap,
      onNavigateUp: onNavigateUp,
      onNavigateDown: onNavigateDown,
      borderRadius: size / 2,
      disableScale: true,
      child: button,
    );
  }
}

/// Small glass "MÁS" capsule (23 tall, 13/600).
class KMoreCapsule extends StatelessWidget {
  const KMoreCapsule({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Semantics(
        button: true,
        child: GlassSurface(
          tint: const Color(0x47787880),
          shadow: false,
          child: SizedBox(
            height: 23,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.26,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Synopsis clamped to [maxLines]; when it overflows, the last line fades out
/// under a glass "MÁS" capsule ([onMore]). Short text keeps the capsule at the
/// end of its block so the full sheet stays one tap away.
class KClampedSynopsis extends StatelessWidget {
  const KClampedSynopsis({
    super.key,
    required this.text,
    required this.moreLabel,
    required this.onMore,
    this.lead,
    this.maxLines = 2,
    this.style = const TextStyle(fontFamily: 'Inter', fontSize: 15, height: 1.38, color: Color(0xC7FFFFFF)),
  });

  final String text;

  /// Bold white prefix ("T1, E3 · La casa del lago: ").
  final String? lead;
  final String moreLabel;
  final VoidCallback onMore;
  final int maxLines;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final span = TextSpan(
      style: style,
      children: [
        if (lead != null)
          TextSpan(
            text: lead,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        TextSpan(text: text),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: span,
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        final lineHeight = painter.preferredLineHeight;
        painter.dispose();
        final more = KMoreCapsule(label: moreLabel, onTap: onMore);
        final rich = Text.rich(span, maxLines: maxLines, overflow: TextOverflow.clip);
        if (!overflows) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: rich),
              const SizedBox(width: 10),
              more,
            ],
          );
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            KLastLineFade(lineHeight: lineHeight, child: rich),
            PositionedDirectional(end: 0, bottom: -1, child: more),
          ],
        );
      },
    );
  }
}

/// Paints [child] (a clamped paragraph) with its last line fading out toward
/// the trailing edge: transparent for the last [clearWidth] px, opaque again
/// [clearWidth] + [rampWidth] px from the end. Two cheap copies of the
/// paragraph (one clipped above the last line, one band under a horizontal
/// gradient) instead of a 2D mask.
class KLastLineFade extends StatelessWidget {
  const KLastLineFade({
    super.key,
    required this.lineHeight,
    required this.child,
    this.clearWidth = 58,
    this.rampWidth = 54,
  });

  final double lineHeight;
  final double clearWidth;
  final double rampWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Stack(
      children: [
        ClipRect(
          clipper: _BandClipper(fromBottom: lineHeight, keepTop: true),
          child: child,
        ),
        Positioned.fill(
          child: ClipRect(
            clipper: _BandClipper(fromBottom: lineHeight, keepTop: false),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) {
                final w = rect.width <= 0 ? 1.0 : rect.width;
                return LinearGradient(
                  begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
                  end: rtl ? Alignment.centerLeft : Alignment.centerRight,
                  colors: const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
                  stops: [
                    0,
                    ((w - clearWidth - rampWidth) / w).clamp(0.0, 1.0),
                    ((w - clearWidth) / w).clamp(0.0, 1.0),
                  ],
                ).createShader(rect);
              },
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

/// Clips to everything above the last [fromBottom] px ([keepTop]) or to that
/// bottom band only.
class _BandClipper extends CustomClipper<Rect> {
  const _BandClipper({required this.fromBottom, required this.keepTop});
  final double fromBottom;
  final bool keepTop;

  @override
  Rect getClip(Size size) {
    final split = (size.height - fromBottom).clamp(0.0, size.height);
    return keepTop
        ? Rect.fromLTWH(-20, -20, size.width + 40, split + 20)
        : Rect.fromLTWH(-20, split, size.width + 40, size.height - split + 20);
  }

  @override
  bool shouldReclip(_BandClipper old) => old.fromBottom != fromBottom || old.keepTop != keepTop;
}

/// Capsule label over artwork ("Película", "Nuevo"): dark translucent fill,
/// hairline border, 13/600 — no blur (it sits on the already-blurred hero).
class KHeroCapsule extends StatelessWidget {
  const KHeroCapsule(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: const BorderRadius.all(Radius.circular(9)),
        border: Border.all(color: const Color(0x4DFFFFFF)),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: KColors.text),
      ),
    );
  }
}

/// Fixed chrome over the detail page: glass back (left) and [trailing]
/// (right) circles that never move, plus a compact glass header with the
/// title that fades in once the hero has scrolled away ([revealed]).
class KDetailTopBar extends StatelessWidget {
  const KDetailTopBar({
    super.key,
    required this.revealed,
    required this.title,
    required this.onBack,
    this.backTooltip,
    this.backFocusNode,
    this.trailing,
  });

  final ValueListenable<bool> revealed;
  final String title;
  final VoidCallback onBack;
  final String? backTooltip;
  final FocusNode? backFocusNode;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const buttonSize = 42.0;
    final barHeight = top + 6 + buttonSize + 10;
    return SizedBox(
      height: barHeight,
      child: Stack(
        children: [
          // Header backdrop: only exists once revealed, so the scroll costs no
          // backdrop read while the hero is on screen.
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: revealed,
              // Fades by strength (blur radius + tint + title), not with an
              // opacity layer: a backdrop blur inside one blurs nothing and
              // would pop in when the fade ends.
              builder: (context, on, _) => IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: on ? 1 : 0),
                  duration: KMotion.d(context, KMotion.normal),
                  curve: KMotion.easeOut,
                  builder: (context, strength, _) => strength <= 0
                      ? const SizedBox.expand()
                      : RepaintBoundary(
                          child: _HeaderBackdrop(title: title, top: top, height: barHeight, strength: strength),
                        ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: 18,
            top: top + 6,
            child: KGlassIconButton(
              icon: Symbols.chevron_left_rounded,
              iconSize: 26,
              size: buttonSize,
              tooltip: backTooltip,
              focusNode: backFocusNode,
              onTap: onBack,
            ),
          ),
          if (trailing != null) PositionedDirectional(end: 18, top: top + 6, child: trailing!),
        ],
      ),
    );
  }
}

class _HeaderBackdrop extends StatelessWidget {
  const _HeaderBackdrop({required this.title, required this.top, required this.height, this.strength = 1});
  final String title;
  final double top;
  final double height;

  /// 0..1 fade: scales the blur radius, the tint and the title.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final reduced = KMotion.reduced(context);
    final mask = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF000000), Color(0xD9000000), Color(0x00000000)],
      stops: [0, 0.6, 1],
    );
    Widget glass = Opacity(
      opacity: strength,
      child: const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xB3000000), Color(0x66000000), Color(0x00000000)],
            stops: [0, 0.6, 1],
          ),
        ),
        child: SizedBox.expand(),
      ),
    );
    if (!reduced) {
      // The mask is painted inside the backdrop layer (dstIn cuts the blurred
      // copy); a ShaderMask around a BackdropFilter leaves it nothing to blur.
      glass = ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16 * strength, sigmaY: 16 * strength),
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: mask, backgroundBlendMode: BlendMode.dstIn),
            child: glass,
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        glass,
        Positioned(
          left: 72,
          right: 72,
          top: top + 6,
          height: 42,
          child: Center(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: KColors.text.withValues(alpha: strength),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
