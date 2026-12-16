import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../phone_layout.dart';
import '../../focus/focusable_wrapper.dart';
import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../reveal_alpha.dart';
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

  static const double _padH = 16;
  static const double _iconSlot = 22 + 6;
  static const double _progressSlot = 10 + 34;
  static const double _trailingSlot = 1 + 44;

  static const TextStyle _labelStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  );

  /// The pill is a fixed 48 pt tall: past 1.5x the label would outgrow it.
  static TextScaler _labelScaler(BuildContext context) => MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  /// Width the pill needs to show [label] in full (at the ambient text scale),
  /// with the resume bar ([progress]) and the version segment ([trailing]).
  /// Rows use it to decide which secondary pieces to drop first.
  static double preferredWidth(BuildContext context, String label, {bool progress = false, bool trailing = false}) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _labelStyle),
      textDirection: Directionality.of(context),
      textScaler: _labelScaler(context),
      maxLines: 1,
    )..layout();
    final labelWidth = painter.width;
    painter.dispose();
    return _padH * 2 + _iconSlot + labelWidth + (progress ? _progressSlot : 0) + (trailing ? _trailingSlot : 0);
  }

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final reveal = KRevealAlpha.of(context);
    final black = Colors.black.faded(reveal);
    final main = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, fill: 1, size: 22, color: black),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: _labelScaler(context),
            style: _labelStyle.copyWith(color: black),
          ),
        ),
        if (p != null && p > 0) ...[
          const SizedBox(width: 10),
          Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0x33000000).faded(reveal),
              borderRadius: const BorderRadius.all(Radius.circular(2)),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: p.clamp(0.06, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(color: black, borderRadius: const BorderRadius.all(Radius.circular(2))),
                child: const SizedBox.expand(),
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
        decoration: BoxDecoration(
          color: const Color(0xF5FFFFFF).faded(reveal),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: trailingTap == null
            ? body
            : Row(
                children: [
                  Expanded(child: body),
                  Container(width: 1, height: height * 0.5, color: const Color(0x26000000).faded(reveal)),
                  Tooltip(
                    message: trailingTooltip ?? '',
                    child: Pressable(
                      onTap: trailingTap,
                      child: SizedBox(
                        width: 44,
                        height: height,
                        child: Center(child: AppIcon(Symbols.keyboard_arrow_down_rounded, size: 22, color: black)),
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
          AppIcon(
            icon,
            size: iconSize,
            fill: fill,
            color: (enabled ? iconColor : iconColor.withValues(alpha: 0.4)).faded(KRevealAlpha.of(context)),
          ),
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
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.26,
                    color: Colors.white.faded(KRevealAlpha.of(context)),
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
    final reveal = KRevealAlpha.of(context);
    final span = TextSpan(
      style: reveal >= 1.0 ? style : style.copyWith(color: style.color?.faded(reveal)),
      children: [
        if (lead != null)
          TextSpan(
            text: lead,
            style: TextStyle(color: Colors.white.faded(reveal), fontWeight: FontWeight.w600),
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
/// [clearWidth] + [rampWidth] px from the end.
///
/// The paragraph is painted once into one layer and only the band of the last
/// line is multiplied by a horizontal gradient (dstIn): no second copy of the
/// text, no clips. It stays a mask rather than a gradient painted over the
/// line because the synopsis sits over the hero artwork, not a solid colour.
/// The [RepaintBoundary] keeps the layer from being drawn again while the page
/// scrolls.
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
    return RepaintBoundary(
      child: _LastLineFade(
        lineHeight: lineHeight,
        clearWidth: clearWidth,
        rampWidth: rampWidth,
        rtl: Directionality.of(context) == TextDirection.rtl,
        child: child,
      ),
    );
  }
}

class _LastLineFade extends SingleChildRenderObjectWidget {
  const _LastLineFade({
    required this.lineHeight,
    required this.clearWidth,
    required this.rampWidth,
    required this.rtl,
    required super.child,
  });

  final double lineHeight;
  final double clearWidth;
  final double rampWidth;
  final bool rtl;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLastLineFade(lineHeight, clearWidth, rampWidth, rtl);

  @override
  void updateRenderObject(BuildContext context, _RenderLastLineFade renderObject) {
    renderObject
      ..lineHeight = lineHeight
      ..clearWidth = clearWidth
      ..rampWidth = rampWidth
      ..rtl = rtl;
  }
}

class _RenderLastLineFade extends RenderProxyBox {
  _RenderLastLineFade(this._lineHeight, this._clearWidth, this._rampWidth, this._rtl);

  double _lineHeight;
  double _clearWidth;
  double _rampWidth;
  bool _rtl;

  set lineHeight(double v) {
    if (v == _lineHeight) return;
    _lineHeight = v;
    markNeedsPaint();
  }

  set clearWidth(double v) {
    if (v == _clearWidth) return;
    _clearWidth = v;
    markNeedsPaint();
  }

  set rampWidth(double v) {
    if (v == _rampWidth) return;
    _rampWidth = v;
    markNeedsPaint();
  }

  set rtl(bool v) {
    if (v == _rtl) return;
    _rtl = v;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || size.isEmpty) return;
    final bounds = offset & size;
    final canvas = context.canvas;
    canvas.saveLayer(bounds, Paint());
    context.paintChild(child, offset);
    final w = size.width <= 0 ? 1.0 : size.width;
    final band = Rect.fromLTRB(
      bounds.left,
      (bounds.bottom - _lineHeight).clamp(bounds.top, bounds.bottom),
      bounds.right,
      bounds.bottom,
    );
    canvas.drawRect(
      band,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          _rtl ? bounds.centerRight : bounds.centerLeft,
          _rtl ? bounds.centerLeft : bounds.centerRight,
          const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
          [0, ((w - _clearWidth - _rampWidth) / w).clamp(0.0, 1.0), ((w - _clearWidth) / w).clamp(0.0, 1.0)],
        ),
    );
    canvas.restore();
  }
}

/// Capsule label over artwork ("Película", "Nuevo"): dark translucent fill,
/// hairline border, 13/600 — no blur (it sits on the already-blurred hero).
class KHeroCapsule extends StatelessWidget {
  const KHeroCapsule(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final reveal = KRevealAlpha.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x66000000).faded(reveal),
        borderRadius: const BorderRadius.all(Radius.circular(9)),
        border: Border.all(color: const Color(0x4DFFFFFF).faded(reveal)),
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
          // Header scrim: only exists once revealed.
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: revealed,
              // Fades by strength (tint + title alpha), not with an opacity
              // layer.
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
            // macOS desktop: the page covers the sidebar, so the traffic
            // lights are back at the window corner: the button clears them.
            start: 18 + (Platform.isMacOS && kinoraDesktop(context) ? 64 : 0),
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

  /// 0..1 fade: scales the tint and the title.
  final double strength;

  @override
  Widget build(BuildContext context) {
    // Gradient only, alpha scaled by [strength]: this strip spans the full
    // width over the scrolling page, so it must not read the backdrop (a
    // full-width blur re-runs on every scroll frame) nor fade through an
    // opacity layer.
    final glass = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.fromRGBO(0, 0, 0, 0.85 * strength),
            Color.fromRGBO(0, 0, 0, 0.55 * strength),
            const Color(0x00000000),
          ],
          stops: const [0, 0.6, 1],
        ),
      ),
      child: const SizedBox.expand(),
    );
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
