import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../resume_progress.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../utils/content_utils.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/hero_carousel_backdrop.dart';
import '../../widgets/optimized_media_image.dart' show ClearLogoImage;
import '../desktop/geometry.dart';
import '../desktop/hero_arrows.dart';
import '../fades.dart';
import '../glass.dart';
import '../motion.dart';
import '../phone_layout.dart';
import '../pressable.dart';
import '../tokens.dart';
import '../tv/tv_tokens.dart';
import '../../utils/formatters.dart';

/// Hero height for a phone viewport: the canvas' ~600pt, never more than
/// about three quarters of the screen so the first row still peeks.
double kinoraHeroHeight(Size viewport) => math.min(600.0, viewport.height * 0.74).clamp(360.0, 600.0);

/// Left inset and widest content column of the hero's text block on tablets
/// held landscape (the block is left-aligned there instead of centred).
const double kKinoraTabletHeroInset = KSpace.screenH;
const double kKinoraTabletHeroContentWidth = 550;

/// Hero height for the current window. Phones: [kinoraHeroHeight], untouched.
/// Tablets: landscape shows about 54 % of the screen (the artwork is a wide
/// strip with the first rows peeking, like the Apple TV app on iPad); portrait
/// about 58 % so it still reads as a poster rather than a short wide crop.
/// Shortest landscape hero on tablets: the scaled text block (about 300 px)
/// plus the status bar and [KinoraHomeHeader] must fit without overlapping.
const double _kTabletLandscapeHeroMin = 420;

double kinoraHeroHeightFor(BuildContext context) {
  final viewport = MediaQuery.sizeOf(context);
  if (!kinoraTablet(context)) return kinoraHeroHeight(viewport);
  // Desktop: a tall hero, about 70 % of the window, like the mockup.
  if (kinoraDesktop(context)) return (viewport.height * 0.7).clamp(480.0, 760.0);
  return kinoraTabletLandscape(context)
      ? (viewport.height * 0.54).clamp(_kTabletLandscapeHeroMin, 560.0)
      : (viewport.height * 0.58).clamp(480.0, 700.0);
}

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
    this.tv = false,
  });

  /// TV hero: no parallax with the page's scroll and no drift between slides
  /// (a plain crossfade), bigger page dots. The page itself is drawn by
  /// [KinoraHeroPage] with its own `tv` flag.
  final bool tv;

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
    final leftAligned = !tv && kinoraTabletLandscape(context) && !kinoraDesktop(context);
    final art = RepaintBoundary(
      child: ValueListenableBuilder<int>(
        valueListenable: pageIndex,
        builder: (context, index, _) => HeroCarouselBackdrop(
          controller: controller,
          currentIndex: index,
          itemCount: itemCount,
          drift: !tv,
          backdropBuilder: artworkBuilder,
        ),
      ),
    );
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
                      child: tv ? art : _HeroParallax(scrollController: scrollController, height: height, child: art),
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
              // Desktop: previous / next rings while the pointer is over the hero.
              if (itemCount > 1 && kinoraDesktop(context)) KHeroArrows(controller: controller, itemCount: itemCount),
              if (itemCount > 1)
                Positioned(
                  left: leftAligned ? 0 : kinoraSidebarInset(context),
                  right: 0,
                  bottom: tv ? 36 : 22,
                  child: Align(
                    // Tablet landscape: the dots sit under the left-aligned block.
                    alignment: leftAligned ? AlignmentDirectional.centerStart : Alignment.center,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(start: leftAligned ? kKinoraTabletHeroInset : 0),
                      // The active dot's fill animates all the time the hero is
                      // on screen: without its own layer every one of those
                      // frames would paint the whole hero again.
                      child: RepaintBoundary(
                        child: _HeroDots(
                          count: itemCount,
                          tv: tv,
                          pageIndex: pageIndex,
                          progress: indicatorProgress,
                          onSelect: (i) => controller.animateToPage(
                            i,
                            duration: KMotion.slow,
                            curve: Curves.easeInOutCubicEmphasized,
                          ),
                        ),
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
    this.tv = false,
    this.tvFocused = false,
    this.tvFocusedAction = 0,
    this.desktopFocused = false,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  /// TV sizes (the 1920 x 1080 canvas of `KTv`) and flat controls: the info
  /// circle is a plain tint, never glass.
  final bool tv;

  /// TV: the hero has the D-pad, so the selected hero control shows focus.
  final bool tvFocused;

  /// Which TV hero action is highlighted while [tvFocused] is true:
  /// `0` for the Play pill, `1` for the info `(i)` circle.
  final int tvFocusedAction;

  /// Desktop: the hero has the keyboard focus (Enter plays), so the Play pill
  /// wears the focus ring.
  final bool desktopFocused;

  List<String> _metaParts() {
    if (item.isEpisode) {
      return [
        if (item.parentIndex != null && item.index != null) seasonEpisodeCode(item.parentIndex!, item.index!),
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
    final leftAligned = !tv && kinoraTabletLandscape(context) && !kinoraDesktop(context);
    // Start-aligned (left in LTR, right in RTL) on tablet landscape.
    final startAlignment = AlignmentDirectional.bottomStart.resolve(Directionality.of(context));
    // Tablets: the text block is the phone's, scaled like the detail page.
    final k = !tv && kinoraTablet(context) ? KTablet.cardScale : 1.0;
    final titleStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: tv ? 88 : 40 * k,
      fontWeight: FontWeight.w800,
      letterSpacing: tv ? -3 : -0.8 * k,
      height: 1.0,
      color: KColors.text,
      shadows: const [Shadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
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
            PositionedDirectional(
              start: tv
                  ? KTv.padH
                  : (leftAligned ? kKinoraTabletHeroInset : KSpace.screenH) + kinoraSidebarInset(context),
              end: tv ? KTv.padH : KSpace.screenH,
              bottom: tv ? 72 : 52,
              child: _HeroBlockFrame(
                leftAligned: leftAligned,
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: leftAligned ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                    children: [
                      ClearLogoImage(
                        client: client,
                        logoPath: item.clearLogoPath,
                        width: math.min(tv ? 640 : 290 * k, constraints.maxWidth),
                        height: tv ? 190 : 104 * k,
                        fallbackWidth: constraints.maxWidth,
                        alignment: leftAligned ? startAlignment : Alignment.bottomCenter,
                        fallbackBuilder: (context) => FittingTitleText(
                          title,
                          style: titleStyle,
                          textAlign: leftAligned ? TextAlign.start : TextAlign.center,
                          alignment: leftAligned ? startAlignment : Alignment.bottomCenter,
                        ),
                      ),
                      SizedBox(height: tv ? 18 : 12 * k),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              _metaParts().join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KText.callout.copyWith(fontSize: tv ? 24 : 15 * k, color: const Color(0xE6FFFFFF)),
                            ),
                          ),
                          if (rating.isNotEmpty) ...[
                            SizedBox(width: tv ? 12 : 7 * k),
                            _RatingChip(rating, tv: tv, scale: k),
                          ],
                        ],
                      ),
                      SizedBox(height: tv ? 18 : 16 * k),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Flexible: the info circle keeps its size and the pill
                          // gives way (tighter padding, then an ellipsis) on narrow
                          // screens with large text.
                          Flexible(
                            child: Pressable(
                              onTap: onPlay,
                              child: _TvFocusFrame(
                                focused: tv && tvFocused && tvFocusedAction == 0,
                                child: desktopFocused
                                    ? _DesktopFocusRing(
                                        child: _PlayPill(resume: item.hasResumeProgress, tv: tv, scale: k),
                                      )
                                    : _PlayPill(resume: item.hasResumeProgress, tv: tv, scale: k),
                              ),
                            ),
                          ),
                          SizedBox(width: tv ? 18 : 12 * k),
                          Semantics(
                            button: true,
                            // Null on phones: no focus semantics there.
                            focused: tv ? tvFocused && tvFocusedAction == 1 : null,
                            label: t.mediaMenu.viewDetails,
                            child: Pressable(
                              onTap: onOpen,
                              child: tv
                                  ? _TvFocusFrame(
                                      focused: tvFocused && tvFocusedAction == 1,
                                      child: const _TvInfoCircle(),
                                    )
                                  : GlassCircle(
                                      size: 46 * k,
                                      child: AppIcon(
                                        Symbols.info_rounded,
                                        fill: 0,
                                        weight: 600,
                                        size: 22 * k,
                                        color: KColors.text,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// Tablet landscape: the title block is left-aligned in a column at most
/// [kKinoraTabletHeroContentWidth] wide. Everywhere else it is the page's own
/// full-width, centred block, untouched.
class _HeroBlockFrame extends StatelessWidget {
  const _HeroBlockFrame({required this.leftAligned, required this.child});

  final bool leftAligned;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!leftAligned) return child;
    return Align(
      alignment: AlignmentDirectional.bottomStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kKinoraTabletHeroContentWidth),
        child: child,
      ),
    );
  }
}

/// TV: the focus of the hero, on its play pill: scaled up with a white ring
/// held off the (white) pill by a gap so it reads on it.
/// The desktop focus ring: 1.5 px white, 4 px outside the control (like the
/// sidebar's), no scaling.
class _DesktopFocusRing extends StatelessWidget {
  const _DesktopFocusRing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: const ValueKey('hero-focus-ring'),
      clipBehavior: Clip.none,
      children: [
        child,
        const Positioned(
          left: -4,
          top: -4,
          right: -4,
          bottom: -4,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(40)),
                border: Border.fromBorderSide(BorderSide(color: Color(0xE6FFFFFF), width: 1.5)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TvFocusFrame extends StatelessWidget {
  const _TvFocusFrame({required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!focused) return child;
    return Transform.scale(
      scale: KTv.focusScale,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          const Positioned(
            left: -10,
            top: -10,
            right: -10,
            bottom: -10,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(42)),
                  border: Border.fromBorderSide(BorderSide(color: Color(0xFFFFFFFF), width: KTv.focusRing)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// TV info circle: a flat tint (the design's rgba(60,60,66,.85)), never glass.
class _TvInfoCircle extends StatelessWidget {
  const _TvInfoCircle();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(color: Color(0xD93C3C42), shape: BoxShape.circle),
      child: SizedBox.square(
        dimension: 64,
        child: Center(child: AppIcon(Symbols.info_rounded, fill: 0, weight: 600, size: 30, color: KColors.text)),
      ),
    );
  }
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.resume, this.tv = false, this.scale = 1.0});
  final bool resume;
  final bool tv;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final label = resume ? t.common.resume : t.common.play;
    final labelStyle = KText.button.copyWith(fontSize: tv ? 24 : 17 * scale, color: const Color(0xFF000000));
    final iconSize = tv ? 32.0 : 22 * scale;
    final gap = tv ? 12.0 : 6 * scale;
    var padH = tv ? 48.0 : 32 * scale;
    // The pill is a fixed 46 pt tall: past 1.5x the label would outgrow it.
    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Tighten the side padding when the label (at the ambient text scale)
        // would not fit with the default one; the label itself ellipsizes last.
        if (constraints.hasBoundedWidth) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: labelStyle),
            textDirection: Directionality.of(context),
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          final room = constraints.maxWidth - iconSize - gap - painter.width;
          painter.dispose();
          padH = padH.clamp(0.0, (room / 2).clamp(12.0, padH));
        }
        return Container(
          height: tv ? 64 : 46 * scale,
          padding: EdgeInsets.symmetric(horizontal: padH),
          decoration: BoxDecoration(
            color: const Color(0xF5FFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(tv ? 32 : 23 * scale)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.play_arrow_rounded, fill: 1, size: iconSize, color: const Color(0xFF000000)),
              SizedBox(width: gap),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: textScaler,
                  style: labelStyle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RatingChip extends StatelessWidget {
  const _RatingChip(this.label, {this.tv = false, this.scale = 1.0});
  final String label;
  final bool tv;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(tv ? 6 : 4 * scale)),
        border: Border.fromBorderSide(BorderSide(color: const Color(0xCCFFFFFF), width: tv ? 2 : 1.2 * scale)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: tv ? 7 : 3 * scale, vertical: tv ? 2 : 1 * scale),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: tv ? 17 : 10 * scale,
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
  const _HeroDots({
    required this.count,
    required this.pageIndex,
    required this.progress,
    required this.onSelect,
    this.tv = false,
  });

  final bool tv;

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
                    tv: tv,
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
  const _Dot({required this.active, required this.small, required this.progress, this.tv = false});
  final bool tv;
  final bool active;
  final bool small;
  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) {
    final size = small ? 6.0 : 8.0;
    return AnimatedContainer(
      duration: KMotion.d(context, KMotion.normal),
      curve: KMotion.springOut,
      width: active ? (tv ? 40 : 28) : size,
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
