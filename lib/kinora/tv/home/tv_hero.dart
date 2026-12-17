import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/hero_carousel_backdrop.dart' show HeroBackdropBuilder;
import '../../../media/media_item_types.dart';
import '../../motion.dart';
import '../../resume_progress.dart';
import '../../tokens.dart';
import '../tv_baked_art.dart';
import '../tv_tokens.dart';
import 'tv_home_info.dart';
import 'tv_title_block.dart';

/// The TV Home hero (Main.dc.html): the focused title's artwork full bleed, a
/// left-to-right scrim and a fade into the page, the page's own block on the
/// left and small progress bars bottom right.
///
/// Flat: no blur, no parallax, no drift (the artwork crossfades). The
/// artwork and its scrims sit in one cached layer; the bars repaint alone.
class KTvHero extends StatelessWidget {
  const KTvHero({
    super.key,
    required this.itemCount,
    required this.height,
    required this.controller,
    required this.pageIndex,
    required this.progress,
    required this.artworkBuilder,
    required this.pageBuilder,
    required this.onPageChanged,
  });

  final int itemCount;
  final double height;
  final PageController controller;
  final ValueListenable<int> pageIndex;

  /// 0 to 1 over [KTv.heroAdvance]: fills the active bar.
  final ValueListenable<double> progress;
  final HeroBackdropBuilder artworkBuilder;
  final IndexedWidgetBuilder pageBuilder;
  final ValueChanged<int> onPageChanged;

  /// The left scrim, the top shade and the fade into the page: baked into each
  /// slide's artwork (see [KTvBakedArt]).
  static const List<KTvScrim> scrims = [
    KTvScrim(LinearGradient(colors: [Color(0xEB000000), Color(0x9E000000), Color(0x00000000)], stops: [0, 0.3, 0.62])),
    KTvScrim(
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x8C000000), Color(0x00000000)],
        stops: [0, 0.18],
      ),
    ),
    // Reaches 1 px past the bottom: no seam against the page.
    KTvScrim(
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00000000), Color(0x00000000), KColors.bg],
        stops: [0, 0.6, 1],
      ),
      bleedBottom: 1,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                // Artwork and scrims: one baked bitmap per slide (the crossfade fades the incoming one over the
                // opaque outgoing one by paint alpha), painted once, not per frame of the bars above.
                child: RepaintBoundary(
                  child: ClipRect(
                    child: LayoutBuilder(
                      builder: (context, constraints) => ValueListenableBuilder<int>(
                        valueListenable: pageIndex,
                        builder: (context, index, _) => _HeroArt(
                          controller: controller,
                          currentIndex: index,
                          itemCount: itemCount,
                          size: constraints.biggest,
                          artworkBuilder: artworkBuilder,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            PageView.builder(
              controller: controller,
              itemCount: itemCount,
              onPageChanged: onPageChanged,
              itemBuilder: pageBuilder,
            ),
            if (itemCount > 1)
              Positioned(
                right: KTv.padH,
                bottom: 44,
                child: RepaintBoundary(
                  child: KTvHeroBars(
                    count: itemCount,
                    pageIndex: pageIndex,
                    progress: progress,
                    onSelect: (i) {
                      final duration = KMotion.d(context, const Duration(milliseconds: 600));
                      // Reduced motion gives a zero duration, which animateToPage asserts against.
                      if (duration == Duration.zero) {
                        controller.jumpToPage(i);
                      } else {
                        controller.animateToPage(i, duration: duration, curve: Curves.easeInOutCubicEmphasized);
                      }
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The hero's artwork layer: the settled slide and its neighbours (already
/// decoded and baked when a swipe starts), crossfaded by the page position.
///
/// Ascending index order: the later slide always paints over the earlier one,
/// so each fade runs over an opaque image (one translucent layer at most, and a
/// baked slide fades by paint alpha, no layer) and never dips toward the page
/// background mid-swipe.
class _HeroArt extends StatelessWidget {
  const _HeroArt({
    required this.controller,
    required this.currentIndex,
    required this.itemCount,
    required this.size,
    required this.artworkBuilder,
  });

  final PageController controller;
  final int currentIndex;
  final int itemCount;
  final Size size;
  final HeroBackdropBuilder artworkBuilder;

  double _page(int settled) =>
      (controller.hasClients && controller.positions.length == 1 && controller.position.hasContentDimensions
          ? controller.page
          : null) ??
      settled.toDouble();

  @override
  Widget build(BuildContext context) {
    if (itemCount <= 0 || size.isEmpty) return const SizedBox.shrink();
    final last = itemCount - 1;
    final current = currentIndex.clamp(0, last);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var index = math.max(0, current - 1); index <= math.min(last, current + 1); index++)
          KTvBakedArt(
            key: ValueKey<int>(index),
            size: size,
            art: artworkBuilder(context, index, index == current, size),
            scrims: KTvHero.scrims,
            fadeOn: controller,
            opacityOf: () {
              final offset = index - _page(current);
              return offset <= -1 || offset >= 1
                  ? 0.0
                  : offset <= 0
                  ? 1.0
                  : 1.0 - offset;
            },
          ),
      ],
    );
  }
}

/// The pager: one small bar per slide, the active one longer and filling with
/// the auto-advance progress (44 x 6 against 10 x 6 in the mockup). At most
/// [maxBars] are drawn, a window around the active slide.
class KTvHeroBars extends StatelessWidget {
  const KTvHeroBars({
    super.key,
    required this.count,
    required this.pageIndex,
    required this.progress,
    required this.onSelect,
  });

  final int count;
  final ValueListenable<int> pageIndex;
  final ValueListenable<double> progress;
  final ValueChanged<int> onSelect;

  static const int maxBars = 10;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: pageIndex,
      builder: (context, current, _) {
        final start = count <= maxBars ? 0 : (current - maxBars ~/ 2).clamp(0, count - maxBars);
        final end = count <= maxBars ? count - 1 : start + maxBars - 1;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = start; i <= end; i++) ...[
              if (i > start) const SizedBox(width: 8),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: AnimatedContainer(
                  duration: KMotion.d(context, const Duration(milliseconds: 250)),
                  curve: Curves.easeOutCubic,
                  width: i == current ? 44 : 10,
                  height: 6,
                  clipBehavior: Clip.hardEdge,
                  decoration: BoxDecoration(
                    color: i == current ? const Color(0x4DFFFFFF) : const Color(0x59FFFFFF),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: i == current
                      ? ValueListenableBuilder<double>(
                          valueListenable: progress,
                          builder: (context, value, _) => Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: value.clamp(0.0, 1.0),
                              heightFactor: 1,
                              child: const ColoredBox(color: Color(0xFFFFFFFF)),
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One slide of the hero: eyebrow, title (logo or bold text), meta line with
/// badges, a two-line synopsis, then the buttons, which give way to the tags
/// while the top bar has focus. Left-aligned, anchored to the hero's bottom
/// left.
class KTvHeroPage extends StatelessWidget {
  const KTvHeroPage({
    super.key,
    required this.item,
    required this.client,
    required this.onPlay,
    required this.onOpen,
    this.focused = false,
    this.focusedAction = 0,
    this.barFocused = false,
    this.rank,
    this.now,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  /// The hero has the D-pad: the selected button shows focus.
  final bool focused;

  /// 0: Reproducir, 1: Más información.
  final int focusedAction;

  /// The top bar has the D-pad: buttons out, tags in.
  final bool barFocused;

  /// The item's place in the Top 10, when it is in it.
  final int? rank;

  /// The clock for "recently added" (tests).
  final DateTime? now;

  /// Room for the focused button's scale and ring around the row of buttons.
  static const double buttonsHeight = 84;

  @override
  Widget build(BuildContext context) {
    final eyebrow = KTvHomeInfo.eyebrowFor(item, now: now);
    final tags = KTvHomeInfo.tagsFor(item, rank: rank, now: now);
    final label = item.isEpisode ? '${item.grandparentTitle}, ${item.title}' : item.title;
    return Semantics(
      label: label,
      button: true,
      hint: t.mediaMenu.viewDetails,
      child: GestureDetector(
        // The artwork lives in the shared layer under the PageView: the page
        // claims taps on its empty area and opens the details.
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: KTv.padH,
              bottom: 96,
              width: 940,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (eyebrow != null) ...[
                    Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3,
                        height: 1.2,
                        color: Color(0xB8FFFFFF),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  KTvTitle(
                    item: item,
                    client: client,
                    logoWidth: 560,
                    logoHeight: 170,
                    textWidth: 900,
                    fontSize: 100,
                    letterSpacing: -3,
                  ),
                  const SizedBox(height: 18),
                  KTvMetaLine(item: item),
                  if (KTvSynopsis.textFor(item) != null) ...[
                    const SizedBox(height: 18),
                    KTvSynopsis(item: item, fontSize: 25),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: buttonsHeight,
                    width: 940,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _Fade(
                          visible: !barFocused,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _Buttons(
                              item: item,
                              focused: focused,
                              focusedAction: focusedAction,
                              onPlay: onPlay,
                              onOpen: onOpen,
                            ),
                          ),
                        ),
                        if (tags.isNotEmpty)
                          _Fade(
                            visible: barFocused,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var i = 0; i < tags.length; i++) ...[
                                    if (i > 0) const SizedBox(width: 12),
                                    _TagChip(tags[i]),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fades [child] in or out (and takes it out of hit testing while out). Only
/// the opacity moves.
class _Fade extends StatelessWidget {
  const _Fade({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: KMotion.d(context, const Duration(milliseconds: 200)),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({
    required this.item,
    required this.focused,
    required this.focusedAction,
    required this.onPlay,
    required this.onOpen,
  });

  final MediaItem item;
  final bool focused;
  final int focusedAction;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPlay,
          child: _FocusFrame(
            focused: focused && focusedAction == 0,
            radius: 36,
            child: _PlayPill(resume: item.hasResumeProgress),
          ),
        ),
        const SizedBox(width: 28),
        Semantics(
          button: true,
          focused: focused && focusedAction == 1,
          label: t.tvHome.moreInfo,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            child: _FocusFrame(
              focused: focused && focusedAction == 1,
              radius: 34,
              child: _GlassPill(label: t.tvHome.moreInfo, focused: focused && focusedAction == 1),
            ),
          ),
        ),
      ],
    );
  }
}

/// The focus of a hero button: scaled to [KTv.focusScale] (a transform, for
/// [KTv.focusDuration]) with a white ring held off the button by a gap.
class _FocusFrame extends StatelessWidget {
  const _FocusFrame({required this.focused, required this.radius, required this.child});

  final bool focused;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: focused ? KTv.focusScale : 1,
      duration: KMotion.d(context, KTv.focusDuration),
      curve: Curves.easeOut,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          if (focused)
            Positioned(
              left: -9,
              top: -9,
              right: -9,
              bottom: -9,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(radius + 9)),
                    border: const Border.fromBorderSide(BorderSide(color: Color(0xFFFFFFFF), width: KTv.focusRing)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.resume});

  final bool resume;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsetsDirectional.only(start: 32, end: 40),
      decoration: const BoxDecoration(color: Color(0xF5FFFFFF), borderRadius: BorderRadius.all(Radius.circular(36))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 34, color: Color(0xFF000000)),
          const SizedBox(width: 12),
          Text(
            resume ? t.common.resume : t.common.play,
            maxLines: 1,
            style: KText.button.copyWith(fontSize: 26, fontWeight: FontWeight.w700, color: const Color(0xFF000000)),
          ),
        ],
      ),
    );
  }
}

/// A glass-looking pill: a translucent white tint and a hairline rim, no blur.
class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.label, required this.focused});

  final String label;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: BoxDecoration(
        color: focused ? const Color(0x47FFFFFF) : const Color(0x2EFFFFFF),
        borderRadius: const BorderRadius.all(Radius.circular(34)),
        border: const Border.fromBorderSide(BorderSide(color: Color(0x29FFFFFF))),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(Symbols.info_rounded, fill: 0, weight: 600, size: 28, color: KColors.text),
          const SizedBox(width: 12),
          Text(
            label,
            maxLines: 1,
            style: KText.button.copyWith(fontSize: 24, fontWeight: FontWeight.w600, color: KColors.text),
          ),
        ],
      ),
    );
  }
}

/// A tag shown while the top bar has focus: a dark translucent chip.
class _TagChip extends StatelessWidget {
  const _TagChip(this.tag);

  final KTvHeroTag tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(color: Color(0x73000000), borderRadius: BorderRadius.all(Radius.circular(23))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            tag.rank ? Symbols.star_rounded : Symbols.add_rounded,
            fill: 0,
            weight: 600,
            size: 22,
            color: KColors.text,
          ),
          const SizedBox(width: 10),
          Text(
            tag.label,
            maxLines: 1,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 21,
              fontWeight: FontWeight.w600,
              height: 1,
              color: KColors.text,
            ),
          ),
        ],
      ),
    );
  }
}
