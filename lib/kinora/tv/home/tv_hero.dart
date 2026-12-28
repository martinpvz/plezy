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
import '../tv_button.dart';
import '../tv_focus.dart';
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

/// One slide of the hero: title (logo or bold text), what is new or left of it, meta line with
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
    this.presses = 0,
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

  /// Counts the presses of OK: the focused button sinks with each.
  final int presses;

  /// The top bar has the D-pad: buttons out, tags in.
  final bool barFocused;

  /// The item's place in the Top 10, when it is in it.
  final int? rank;

  /// The clock for "recently added" (tests).
  final DateTime? now;

  /// Room for the focused button's scale around the row of buttons.
  static const double buttonsHeight = 84;

  @override
  Widget build(BuildContext context) {
    final highlight = KTvHomeInfo.highlightFor(item, now: now);
    // What the line under the title already says is not repeated as a tag.
    final tags = [
      for (final tag in KTvHomeInfo.tagsFor(item, rank: rank, now: now))
        if (tag.label != highlight) tag,
    ];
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
                  KTvTitle(
                    item: item,
                    client: client,
                    logoWidth: 560,
                    logoHeight: 170,
                    textWidth: 900,
                    fontSize: 100,
                    letterSpacing: -3,
                  ),
                  const SizedBox(height: 26),
                  if (highlight != null) ...[
                    // Under the title, so it is next to it whatever the height of its logo.
                    Text(
                      highlight,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: KTv.textBody,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: KColors.text,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  KTvMetaLine(item: item),
                  if (KTvSynopsis.textFor(item) != null) ...[
                    const SizedBox(height: 16),
                    KTvSynopsis(item: item, fontSize: 25),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: buttonsHeight,
                    width: 940,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _Fade(
                          visible: !barFocused || tags.isEmpty,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _Buttons(
                              item: item,
                              focused: focused,
                              focusedAction: focusedAction,
                              presses: presses,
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
    required this.presses,
    required this.onPlay,
    required this.onOpen,
  });

  final MediaItem item;
  final bool focused;
  final int focusedAction;
  final int presses;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  /// The hero owns the focus of both buttons, so they are drawn focused rather than focusable: the same look and the
  /// same motion as a [KTvButton].
  Widget _button(
    BuildContext context,
    int action, {
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    final on = focused && focusedAction == action;
    return Semantics(
      button: true,
      focused: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: KTvFocusScale(
          scale: on ? KTv.buttonFocusScale : 1,
          duration: KMotion.d(context, KTv.focusDuration),
          presses: on ? presses : 0,
          child: KTvButtonFace(icon: icon, iconFill: action == 0 ? 1 : 0, label: label, focused: on),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(
          context,
          0,
          icon: Symbols.play_arrow_rounded,
          label: item.hasResumeProgress ? t.common.resume : t.common.play,
          onTap: onPlay,
        ),
        const SizedBox(width: KTv.buttonGap),
        _button(context, 1, icon: Symbols.info_rounded, label: t.tvHome.moreInfo, onTap: onOpen),
      ],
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
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(color: Color(0x73000000), borderRadius: BorderRadius.all(Radius.circular(24))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            tag.rank ? Symbols.star_rounded : Symbols.add_rounded,
            fill: 0,
            weight: 600,
            size: 24,
            color: KColors.text,
          ),
          const SizedBox(width: 10),
          Text(
            tag.label,
            maxLines: 1,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: KTv.textSmall,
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
