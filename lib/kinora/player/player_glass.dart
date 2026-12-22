import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../widgets/app_icon.dart';
import '../kinora.dart';
import '../phone_layout.dart';

/// Blur used by every glass surface of the player. The video texture changes
/// every frame, so the shared backdrop read is re-sampled every frame while
/// the chrome is up; a lower sigma keeps that pass cheap on mid-range GPUs.
const double kPlayerGlassBlur = 9;

/// Whether the player's glass has anything to blur.
///
/// On Android the video is not in Flutter's scene: it plays on a native
/// surface underneath a transparent Flutter view. A backdrop filter over it
/// reads transparent pixels, so it shows the tint alone, yet each one costs a
/// backdrop pass (a nested offscreen layer inside the chrome's fade) on a GPU
/// that is busy with the video. There the glass is its tint, rim and shadow:
/// the same picture, without the passes.
bool get kPlayerGlassReadsVideo => defaultTargetPlatform != TargetPlatform.android;

/// Glass circle for the player (close, ±seek, play/pause).
class PlayerGlassCircle extends StatelessWidget {
  const PlayerGlassCircle({super.key, required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      shape: BoxShape.circle,
      blur: kPlayerGlassBlur,
      backdrop: kPlayerGlassReadsVideo,
      child: SizedBox.square(
        dimension: size,
        child: Center(child: child),
      ),
    );
  }
}

/// Glass capsule holding a row of [PlayerIconButton]s or a label.
class PlayerGlassCapsule extends StatelessWidget {
  const PlayerGlassCapsule({
    super.key,
    required this.child,
    this.height = 42,
    this.padding = const EdgeInsets.symmetric(horizontal: 4),
  });

  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      blur: kPlayerGlassBlur,
      backdrop: kPlayerGlassReadsVideo,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: padding,
          child: Center(widthFactor: 1, child: child),
        ),
      ),
    );
  }
}

/// 40×40 icon button used inside player capsules. Sinks on press (Pressable),
/// exposes a tooltip (long-press on touch) and one semantics node.
class PlayerIconButton extends StatelessWidget {
  const PlayerIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.semanticLabel,
    this.semanticValue,
    this.checked,
    this.active = false,
    this.open = false,
    this.size = 40,
    this.iconSize = 21,
    this.child,
  });

  final IconData icon;
  final String tooltip;
  final String? semanticLabel;
  final String? semanticValue;
  final bool? checked;

  /// Draws a small white dot under the icon (a setting is on).
  final bool active;

  /// Its panel is open (desktop): the button is a white disc with a dark icon.
  final bool open;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  /// Replaces the icon (e.g. the "1×" speed label).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = open ? Colors.black : (enabled ? Colors.white : Colors.white.withValues(alpha: 0.35));
    final content = child ?? AppIcon(icon, fill: 0, weight: 500, color: color, size: iconSize);
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: semanticLabel ?? tooltip,
        value: semanticValue,
        checked: checked,
        onTap: onPressed,
        excludeSemantics: true,
        child: Pressable(
          onTap: onPressed,
          pressedScale: 0.88,
          hoverScale: 1.08,
          child: _HoverFill(
            enabled: enabled,
            child: SizedBox.square(
              dimension: size,
              child: DecoratedBox(
                decoration: BoxDecoration(color: open ? Colors.white : null, shape: BoxShape.circle),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    content,
                    if (active)
                      Positioned(
                        bottom: 5,
                        child: SizedBox.square(
                          dimension: 4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: open ? Colors.black : Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop: a faint white disc behind a chrome icon while the pointer is over
/// it. Everywhere else it is [child] itself.
class _HoverFill extends StatefulWidget {
  const _HoverFill({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_HoverFill> createState() => _HoverFillState();
}

class _HoverFillState extends State<_HoverFill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (!kinoraDesktop(context) || !widget.enabled) return widget.child;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _hovered ? const Color(0x26FFFFFF) : const Color(0x00FFFFFF),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Pill button of the bottom row ("Info", "Episodios", "Siguiente episodio",
/// skip intro…). Glass by default; [filled] draws the white primary variant
/// (black text), the only "primary" colour Kinora allows.
class PlayerPill extends StatelessWidget {
  const PlayerPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.filled = false,
    this.height = 32,
    this.fontSize = 13,
    this.semanticLabel,
  });

  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback? onPressed;
  final bool filled;
  final double height;
  final double fontSize;
  final String? semanticLabel;

  static const TextStyle _style = TextStyle(
    fontFamily: 'Inter',
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.0,
    letterSpacing: -0.1,
  );

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.black : Colors.white;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) AppIcon(icon, fill: 1, color: fg, size: 14),
        if (icon != null && label.isNotEmpty) const SizedBox(width: 6),
        if (label.isNotEmpty)
          Text(
            label,
            style: _style.copyWith(color: fg, fontSize: fontSize),
            maxLines: 1,
          ),
        if (trailingIcon != null) ...[const SizedBox(width: 6), AppIcon(trailingIcon, fill: 1, color: fg, size: 14)],
      ],
    );
    final padded = SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 10 : 14),
        child: Center(widthFactor: 1, child: row),
      ),
    );
    final surface = filled
        ? DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xF2FFFFFF),
              borderRadius: BorderRadius.all(Radius.circular(KRadii.capsule)),
              boxShadow: [BoxShadow(color: Color(0x52000000), blurRadius: 20, offset: Offset(0, 6))],
            ),
            child: padded,
          )
        : GlassSurface(blur: kPlayerGlassBlur, backdrop: kPlayerGlassReadsVideo, child: padded);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel ?? label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Pressable(onTap: onPressed, hoverScale: 1.04, child: surface),
    );
  }
}
