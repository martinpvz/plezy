import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/key_event_utils.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../home/image_slot.dart';
import '../../motion.dart';
import '../tv_baked_art.dart';
import '../tv_focus.dart';
import '../tv_page_route.dart';
import '../../tokens.dart';
import '../tv_tokens.dart';

/// The pieces of the minimal TV detail page (Detalle / Serie / MasInfo /
/// Episodios mockups): the white play pill, the round icon buttons with their
/// tooltip, the backdrop and the route the secondary screens open in.

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

// --------------------------------------------------------------- backdrop ---

/// Tests: gives the backdrop artwork a provider of its own (nothing in a test
/// answers a server URL). Receives the artwork path.
@visibleForTesting
ImageProvider? Function(String path)? kTvDetailDebugArtProvider;

/// The item's full-bleed artwork at the size it is drawn (the canvas'), or a
/// flat surface when there is none. [slot] gets the provider (the page waits
/// on it before autoplaying).
Widget kTvDetailBackdrop({
  required MediaItem item,
  required MediaServerClient? client,
  required Size size,
  String? backdropPath,
  KImageSlot? slot,
}) => _backdropArt(item: item, client: client, size: size, backdropPath: backdropPath, slot: slot).$1;

const Alignment _backdropAlignment = Alignment(0, -0.4);

/// The artwork widget and, for tests, the source it is baked from.
(Widget, KTvArtSource?) _backdropArt({
  required MediaItem item,
  required MediaServerClient? client,
  required Size size,
  String? backdropPath,
  KImageSlot? slot,
}) {
  final paths = backdropPath != null
      ? [backdropPath]
      : item.heroArtCandidates(containerAspectRatio: size.width / size.height);
  if (paths.isEmpty) return (const ColoredBox(color: KColors.surface), null);
  final debug = kTvDetailDebugArtProvider?.call(paths.first);
  if (debug != null) {
    slot?.current = debug;
    return (
      Image(image: debug, fit: BoxFit.cover, alignment: _backdropAlignment, gaplessPlayback: true),
      KTvArtSource(provider: debug, alignment: _backdropAlignment, quality: FilterQuality.low),
    );
  }
  return (
    OptimizedMediaImage(
      client: client,
      heroImageSlot: slot,
      imagePath: paths.first,
      width: size.width,
      height: size.height,
      imageType: ImageType.art,
      alignment: _backdropAlignment,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => const ColoredBox(color: KColors.surface),
      errorWidget: (_, _, _) => const ColoredBox(color: KColors.surface),
    ),
    null,
  );
}

/// [kTvDetailBackdrop] with its [scrims], baked into one bitmap once the artwork
/// has loaded (see [KTvBakedArt]). [enabled] false (a trailer plays over it)
/// keeps the live layers.
Widget kTvDetailBakedBackdrop({
  Key? key,
  required MediaItem item,
  required MediaServerClient? client,
  required Size size,
  required List<KTvScrim> scrims,
  String? backdropPath,
  KImageSlot? slot,
  bool enabled = true,
}) {
  final (art, source) = _backdropArt(item: item, client: client, size: size, backdropPath: backdropPath, slot: slot);
  return KTvBakedArt(key: key, size: size, art: art, source: source, scrims: scrims, enabled: enabled);
}

/// A tiny decode of the artwork stretched over the screen: reads as colour and
/// light, "blurred" without a blur filter (which would run every frame). Baked
/// with its [scrims] at a few hundred pixels wide: the source is 64 pixels, so
/// nothing is lost, and the bitmap stays under a megabyte.
Widget kTvDetailSoftBackdrop(
  BuildContext context,
  MediaItem item,
  MediaServerClient? client, {
  required Size size,
  required List<KTvScrim> scrims,
  String? backdropPath,
}) {
  final path = backdropPath ?? item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;
  Widget flat() => KTvBakedArt(
    size: size,
    art: const ColoredBox(color: KColors.surface),
    scrims: scrims,
  );
  if (path == null) return flat();
  final url = MediaImageHelper.getOptimizedImageUrl(
    client: client,
    thumbPath: path,
    maxWidth: 320,
    maxHeight: 180,
    pixelRatio: 1,
    imageType: ImageType.art,
  );
  if (url.isEmpty) return flat();
  final provider = MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 64, memHeight: 36);
  return KTvBakedArt(
    size: size,
    capWidth: 480,
    scrims: scrims,
    source: KTvArtSource(provider: provider, quality: FilterQuality.low),
    art: Image(
      image: provider,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const ColoredBox(color: KColors.surface),
    ),
  );
}

/// The main page's scrims: only the left and the bottom, so the words read and
/// the rest of the artwork stays clear.
const List<KTvScrim> kTvDetailScrims = [
  KTvScrim(
    LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Color(0xC7000000), Color(0x6B000000), Color(0x00000000)],
      stops: [0, 0.32, 0.6],
    ),
  ),
  KTvScrim(
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x00000000), Color(0x00000000), Color(0xB8000000)],
      stops: [0, 0.45, 1],
    ),
  ),
];

/// Más información: a heavier left scrim under the tabs and the text.
const List<KTvScrim> kTvInfoScrims = [
  KTvScrim(
    LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Color(0xE0000000), Color(0xB3000000), Color(0x40000000), Color(0x26000000)],
      stops: [0, 0.4, 0.75, 1],
    ),
  ),
];

/// Temporadas y episodios: an even dark wash over the soft artwork.
const List<KTvScrim> kTvEpisodesScrims = [
  KTvScrim(
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xB8050607), Color(0xE6050607)],
    ),
  ),
];

/// The live form of [kTvDetailScrims] (for layers that cannot be baked: a
/// trailer plays under them).
class KTvDetailScrim extends StatelessWidget {
  const KTvDetailScrim({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final scrim in kTvDetailScrims) DecoratedBox(decoration: BoxDecoration(gradient: scrim.gradient)),
      ],
    );
  }
}

// ----------------------------------------------------------------- buttons ---

/// The white pill: "Reproducir" / "Continuar" / "Continuar T1: E3", with a thin
/// progress bar inside it when the item is in progress.
class KTvPrimaryPill extends StatelessWidget {
  const KTvPrimaryPill({
    super.key,
    required this.label,
    required this.onSelect,
    this.progress,
    this.index = 0,
    this.autofocus = false,
    this.onFocusChange,
  });

  final String label;
  final VoidCallback onSelect;
  final double? progress;
  final int index;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    const black = Color(0xFF000000);
    return KTvFocusable(
      index: index,
      autofocus: autofocus,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(34)),
      semanticLabel: label,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      child: Container(
        height: 68,
        padding: const EdgeInsets.fromLTRB(28, 0, 38, 0),
        decoration: const BoxDecoration(color: Color(0xFFFFFFFF), borderRadius: BorderRadius.all(Radius.circular(34))),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon(Symbols.play_arrow_rounded, size: 36, fill: 1, color: black),
                const SizedBox(width: 12),
                Text(
                  label,
                  maxLines: 1,
                  style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700, height: 1.1, color: black),
                ),
              ],
            ),
            if (progress != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                height: 4,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Color(0x2E000000),
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress!.clamp(0.04, 1.0),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(color: black, borderRadius: BorderRadius.all(Radius.circular(2))),
                        child: SizedBox(height: 4),
                      ),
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

/// A pill with an icon and a label ("Ver tráiler", "Pedir"). Only the focus is solid white: at rest it is a 20 %
/// white fill with white text, focused it is white with dark text, a little larger.
class KTvLabelButton extends StatefulWidget {
  const KTvLabelButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.index,
    this.autofocus = false,
    this.fill = 1,
    this.onFocusChange,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelect;
  final int? index;
  final bool autofocus;
  final double fill;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<KTvLabelButton> createState() => _KTvLabelButtonState();
}

class _KTvLabelButtonState extends State<KTvLabelButton> {
  bool _focused = false;

  void _onFocus(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
  }

  @override
  Widget build(BuildContext context) {
    final color = _focused ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    return KTvFocusable(
      index: widget.index,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: 1.05,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(34)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onFocusChange: _onFocus,
      child: Container(
        height: KTvIconButton.size,
        padding: const EdgeInsets.fromLTRB(26, 0, 34, 0),
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x33FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(34)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(widget.icon, size: 34, fill: widget.fill, weight: 500, color: color),
            const SizedBox(width: 12),
            Text(
              widget.label,
              maxLines: 1,
              style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700, height: 1.1, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round icon-only button. Unfocused it is the bare glyph; focused it is a
/// solid white circle with a dark glyph, a little larger, and a white tooltip
/// with its [label] above it (small pointer). Only transform and a one-off
/// fade move; the tooltip is built only while focused.
class KTvIconButton extends StatefulWidget {
  const KTvIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.index,
    this.fill = 0,
    this.text,
    this.onFocusChange,
    this.autofocus = false,
    this.tooltipFromStart = false,
  });

  final IconData icon;

  /// Lines the tooltip's left edge up with the button instead of centring it (the first button of a row at the
  /// screen margin, whose centred tooltip would run off the left edge).
  final bool tooltipFromStart;

  /// Takes focus when mounted (a page whose first button is an icon).
  final bool autofocus;

  /// Tooltip and semantic label.
  final String label;
  final VoidCallback onSelect;
  final int? index;
  final double fill;

  /// Short bold text (the quality button's "4K") drawn in a small frame instead of the [icon].
  final String? text;
  final ValueChanged<bool>? onFocusChange;

  static const double size = 68;

  @override
  State<KTvIconButton> createState() => _KTvIconButtonState();
}

class _KTvIconButtonState extends State<KTvIconButton> {
  bool _focused = false;

  void _onFocus(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
  }

  @override
  Widget build(BuildContext context) {
    final glyphColor = _focused ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final text = widget.text;
    return SizedBox(
      width: KTvIconButton.size,
      height: KTvIconButton.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: KTvFocusable(
              index: widget.index,
              autofocus: widget.autofocus,
              ring: false,
              shadow: false,
              scale: 1.1,
              scrollIntoView: false,
              borderRadius: const BorderRadius.all(Radius.circular(KTvIconButton.size / 2)),
              semanticLabel: widget.label,
              onSelect: widget.onSelect,
              onFocusChange: _onFocus,
              child: DecoratedBox(
                decoration: BoxDecoration(color: _focused ? const Color(0xFFFFFFFF) : null, shape: BoxShape.circle),
                child: Center(
                  child: text != null
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: glyphColor, width: 2.5),
                            borderRadius: const BorderRadius.all(Radius.circular(7)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Text(
                              text,
                              maxLines: 1,
                              textScaler: TextScaler.noScaling,
                              style: _inter.copyWith(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: glyphColor,
                              ),
                            ),
                          ),
                        )
                      : AppIcon(widget.icon, size: 34, fill: widget.fill, weight: 500, color: glyphColor),
                ),
              ),
            ),
          ),
          if (_focused)
            Positioned(
              left: 0,
              right: 0,
              bottom: KTvIconButton.size + 12,
              child: IgnorePointer(
                child: KTvTooltip(label: widget.label, fromStart: widget.tooltipFromStart),
              ),
            ),
        ],
      ),
    );
  }
}

/// The white label pill above a focused icon button, with its pointer.
class KTvTooltip extends StatelessWidget {
  const KTvTooltip({super.key, required this.label, this.fromStart = false});

  final String label;

  /// Left edge on the anchor's left edge, the pointer over the middle of a [KTvIconButton.size] anchor.
  final bool fromStart;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.d(context, const Duration(milliseconds: 140)),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 8), child: child),
      ),
      child: SizedBox(
        height: 64,
        child: OverflowBox(
          maxWidth: 520,
          minWidth: 0,
          maxHeight: 64,
          alignment: fromStart ? Alignment.bottomLeft : Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: fromStart ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFFFFF),
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                  boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: _inter.copyWith(fontSize: 21, fontWeight: FontWeight.w600, color: const Color(0xFF000000)),
                ),
              ),
              Transform.translate(
                offset: Offset(fromStart ? KTvIconButton.size / 2 - 7 : 0, -7),
                child: Transform.rotate(
                  angle: 0.7853981633974483,
                  child: const SizedBox(width: 14, height: 14, child: ColoredBox(color: Color(0xFFFFFFFF))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ route ---

/// The route of a secondary screen (Más info, Temporadas y episodios): opaque
/// (the page under it is not painted), on the TV canvas, Back and Escape close
/// it. It opens under the TV black cover and closes at once ([KTvPageRoute]).
/// Popping returns focus to what had it on the page.
Route<T> kTvDetailRoute<T>({required WidgetBuilder builder}) {
  return KTvPageRoute<T>(
    builder: (context) => Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) => handleBackKeyNavigation(context, event),
      child: Material(
        type: MaterialType.transparency,
        child: KTvCanvas(child: Builder(builder: builder)),
      ),
    ),
  );
}
