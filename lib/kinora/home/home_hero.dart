import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../utils/content_utils.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/hero_carousel_backdrop.dart';
import '../../widgets/optimized_media_image.dart' show ClearLogoImage;
import '../fades.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';

/// Hero height for a phone viewport: the canvas' ~600pt, never more than
/// about three quarters of the screen so the first row still peeks.
double kinoraHeroHeight(Size viewport) => math.min(600.0, viewport.height * 0.74).clamp(360.0, 600.0);

/// Kinora phone Home hero (Main board): full-bleed artwork that pages
/// horizontally with a crossfade + drift parallax ([HeroCarouselBackdrop]),
/// a dark gradient scrim over the lower half under the title, and page dots.
/// Nothing in the hero reads the backdrop: it scrolls with the page.
///
/// Only the page dots and the backdrop layer listen to [pageIndex]; the
/// surrounding Home rows are never rebuilt by paging or the auto-advance.
///
/// What changes on its own is kept in its own layer, so it never repaints the
/// rest of the hero: the artwork (moved by the parallax on every scroll
/// frame) and the dots (whose fill steps on the auto-advance timer; between
/// steps nothing animates, so an idle Home schedules no frames).
class KinoraHomeHero extends StatelessWidget {
  const KinoraHomeHero({
    super.key,
    required this.itemCount,
    required this.height,
    required this.controller,
    required this.pageIndex,
    required this.indicatorProgress,
    required this.scrollController,
    required this.artworkBuilder,
    required this.pageBuilder,
    required this.onPageChanged,
    required this.onTouchStart,
    required this.onTouchEnd,
  });

  final int itemCount;
  final double height;
  final PageController controller;
  final ValueListenable<int> pageIndex;

  /// 0→1 progress of the auto-advance timer, drawn inside the active dot.
  final ValueListenable<double> indicatorProgress;

  /// Page scroll, for the slow vertical parallax of the artwork.
  final ScrollController scrollController;
  final HeroBackdropBuilder artworkBuilder;
  final IndexedWidgetBuilder pageBuilder;
  final ValueChanged<int> onPageChanged;

  /// The auto-advance pauses while a finger is on the hero.
  final VoidCallback onTouchStart;
  final VoidCallback onTouchEnd;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Listener(
        onPointerDown: (_) => onTouchStart(),
        onPointerUp: (_) => onTouchEnd(),
        onPointerCancel: (_) => onTouchEnd(),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  // Two boundaries: scrolling the page changes only the
                  // offset between them. The artwork inside is not painted
                  // again, and neither is the rest of the hero outside.
                  child: RepaintBoundary(
                    child: ClipRect(
                      child: _HeroParallax(
                        scrollController: scrollController,
                        height: height,
                        child: RepaintBoundary(
                          child: ValueListenableBuilder<int>(
                            valueListenable: pageIndex,
                            builder: (context, index, _) => HeroCarouselBackdrop(
                              controller: controller,
                              currentIndex: index,
                              itemCount: itemCount,
                              backdropBuilder: artworkBuilder,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Legibility for the header (canvas: 150px, .5 → 0).
              const Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 160,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x80000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
              ),
              // Scrim behind the title (canvas `.pb`, 58%; gradient only).
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: height * 0.58,
                child: const ProgressiveBlur(maxBlur: 22, tint: Color(0x9E000000)),
              ),
              // Melts the hero into the black page.
              const Positioned(
                left: 0,
                right: 0,
                bottom: -1,
                height: 56,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), KColors.bg],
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
                  left: 0,
                  right: 0,
                  bottom: 22,
                  child: Center(
                    // The active dot's fill animates all the time the hero is
                    // on screen: without its own layer every one of those
                    // frames would paint the whole hero again.
                    child: RepaintBoundary(
                      child: _HeroDots(
                        count: itemCount,
                        pageIndex: pageIndex,
                        progress: indicatorProgress,
                        onSelect: (i) =>
                            controller.animateToPage(i, duration: KMotion.slow, curve: Curves.easeInOutCubicEmphasized),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Moves the artwork down at 0.3 of the page's scroll while the hero is on
/// its way out of the screen.
class _HeroParallax extends StatefulWidget {
  const _HeroParallax({required this.scrollController, required this.height, required this.child});

  final ScrollController scrollController;
  final double height;
  final Widget child;

  @override
  State<_HeroParallax> createState() => _HeroParallaxState();
}

class _HeroParallaxState extends State<_HeroParallax> {
  late _ClampedScrollOffset _offset = _ClampedScrollOffset(widget.scrollController, widget.height);

  @override
  void didUpdateWidget(_HeroParallax old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController || old.height != widget.height) {
      _offset.dispose();
      _offset = _ClampedScrollOffset(widget.scrollController, widget.height);
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: _offset,
    builder: (context, offset, child) => Transform.translate(offset: Offset(0, offset * 0.3), child: child),
    child: widget.child,
  );
}

/// The page's scroll offset clamped to 0..[max]; notifies only when that
/// value changes, so once the hero has scrolled off the page's scroll costs
/// it nothing (a listener of the controller itself is rebuilt on every tick
/// of every scroll, however deep in the page).
class _ClampedScrollOffset extends ChangeNotifier implements ValueListenable<double> {
  _ClampedScrollOffset(this.controller, this.max) {
    controller.addListener(_update);
    _update();
  }

  final ScrollController controller;
  final double max;
  double _value = 0;

  @override
  double get value => _value;

  void _update() {
    final offset = controller.hasClients && controller.positions.length == 1 ? controller.offset : 0.0;
    final v = offset.clamp(0.0, max);
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }

  @override
  void dispose() {
    controller.removeListener(_update);
    super.dispose();
  }
}

/// Foreground of one hero page: clear logo (or bold title), a quiet genres /
/// type line, the white play pill and a glass circle for details.
class KinoraHeroPage extends StatelessWidget {
  const KinoraHeroPage({
    super.key,
    required this.item,
    required this.client,
    required this.onPlay,
    required this.onOpen,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  List<String> _metaParts() {
    if (item.isEpisode) {
      return [
        if (item.parentIndex != null && item.index != null) 'S${item.parentIndex}, E${item.index}',
        if (item.title case final title? when title.isNotEmpty) title,
      ];
    }
    return [
      item.isMovie ? t.discover.movie : t.discover.tvShow,
      ...?item.genres?.take(2),
      if (item.year case final year?) '$year',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = item.grandparentTitle ?? item.displayTitle;
    final rating = item.contentRating == null ? '' : formatContentRating(item.contentRating!);
    final label = item.isEpisode ? '${item.grandparentTitle}, ${item.title}' : item.title;
    const titleStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 40,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.8,
      height: 1.0,
      color: KColors.text,
      shadows: [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
    );

    return Semantics(
      label: label,
      button: true,
      hint: t.mediaMenu.viewDetails,
      child: GestureDetector(
        // The artwork lives in the shared backdrop below the PageView, so the
        // page claims taps on its empty area: open the details.
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: KSpace.screenH,
              right: KSpace.screenH,
              bottom: 52,
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClearLogoImage(
                      client: client,
                      logoPath: item.clearLogoPath,
                      width: math.min(290, constraints.maxWidth),
                      height: 104,
                      fallbackWidth: constraints.maxWidth,
                      alignment: Alignment.bottomCenter,
                      fallbackBuilder: (context) => FittingTitleText(
                        title,
                        style: titleStyle,
                        textAlign: TextAlign.center,
                        alignment: Alignment.bottomCenter,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _metaParts().join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KText.callout.copyWith(fontSize: 15, color: const Color(0xE6FFFFFF)),
                          ),
                        ),
                        if (rating.isNotEmpty) ...[const SizedBox(width: 7), _RatingChip(rating)],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Pressable(
                          onTap: onPlay,
                          child: _PlayPill(resume: item.hasActiveProgress),
                        ),
                        const SizedBox(width: 12),
                        Semantics(
                          button: true,
                          label: t.mediaMenu.viewDetails,
                          child: Pressable(
                            onTap: onOpen,
                            child: const GlassCircle(
                              size: 46,
                              child: AppIcon(Symbols.info_rounded, fill: 0, weight: 600, size: 22, color: KColors.text),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(color: Color(0xF5FFFFFF), borderRadius: BorderRadius.all(Radius.circular(23))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 22, color: Color(0xFF000000)),
          const SizedBox(width: 6),
          Text(
            resume ? t.common.resume : t.common.play,
            style: KText.button.copyWith(fontSize: 17, color: const Color(0xFF000000)),
          ),
        ],
      ),
    );
  }
}

class _RatingChip extends StatelessWidget {
  const _RatingChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(4)),
        border: Border.fromBorderSide(BorderSide(color: Color(0xCCFFFFFF), width: 1.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: KColors.text,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

/// Canvas page dots: the active one stretches into a 28pt pill that fills
/// with the auto-advance progress; at most five dots, the outer ones shrink
/// when more pages lie beyond them.
class _HeroDots extends StatelessWidget {
  const _HeroDots({required this.count, required this.pageIndex, required this.progress, required this.onSelect});

  final int count;
  final ValueListenable<int> pageIndex;
  final ValueListenable<double> progress;
  final ValueChanged<int> onSelect;

  static const int _maxDots = 5;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: pageIndex,
      builder: (context, current, _) {
        final start = count <= _maxDots ? 0 : (current - 2).clamp(0, count - _maxDots);
        final end = count <= _maxDots ? count - 1 : start + _maxDots - 1;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = start; i <= end; i++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: _Dot(
                    active: i == current,
                    small: (i == start && start > 0) || (i == end && end < count - 1),
                    progress: progress,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.active, required this.small, required this.progress});
  final bool active;
  final bool small;
  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) {
    final size = small ? 6.0 : 8.0;
    return AnimatedContainer(
      duration: KMotion.d(context, KMotion.normal),
      curve: KMotion.springOut,
      width: active ? 28 : size,
      height: size,
      decoration: BoxDecoration(
        color: active ? const Color(0x59FFFFFF) : const Color(0x66FFFFFF),
        borderRadius: BorderRadius.circular(size / 2),
      ),
      child: active
          ? ValueListenableBuilder<double>(
              valueListenable: progress,
              // The timer ticks every 200ms and each tick moves the fill by well
              // under a pixel, so it steps instead of gliding: a glide (220ms
              // per 200ms tick) never lets the animation end, and the app
              // renders a frame on every vsync for as long as Home is on screen.
              builder: (context, value, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (0.29 + 0.71 * value).clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xE6FFFFFF),
                    borderRadius: BorderRadius.circular(size / 2),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
