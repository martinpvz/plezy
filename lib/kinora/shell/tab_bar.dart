import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../pressable.dart';
import '../tokens.dart';
import 'geometry.dart';

/// One destination of [KinoraTabBar].
@immutable
class KinoraTabItem {
  const KinoraTabItem({required this.icon, required this.label, this.onLongPress});

  /// Material Symbols glyph; drawn outlined when idle, filled when selected.
  final IconData icon;
  final String label;
  final VoidCallback? onLongPress;
}

/// Floating Liquid Glass tab bar (iOS 26 / Apple TV app).
///
/// A glass capsule with the tabs plus a separate glass circle for Search on
/// the end side. A lighter pill slides between tabs on a spring
/// ([KMotion.snappy]) and is interruptible. The active tab is pure white
/// ([KColors.tabActive]) on that pill, idle tabs white at 55 %
/// ([KColors.tabIdle]); every icon has the same size.
///
/// * [collapsed]: the capsule springs down to a [KShellGeometry.circle] that
///   shows only the active tab's icon (tap it → [onExpand]).
/// * [searchSelected]: the capsule becomes the Home circle (white house, tap
///   → [onHome]) and the Search circle leaves; the Search screen draws its own
///   field beside it.
///
/// Lay it out with the full screen width; it applies [KShellGeometry.side]
/// itself (on tablets the capsule is capped and centred, see
/// [KShellGeometry.barInset]) and is [KShellGeometry.barHeight] tall. Its bottom edge is the bar's
/// bottom edge.
class KinoraTabBar extends StatefulWidget {
  const KinoraTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.showSearch = true,
    this.searchSelected = false,
    this.collapsed = false,
    this.showLabels = true,
    this.onSearch,
    this.onHome,
    this.onExpand,
    this.searchLabel = 'Search',
    this.searchIcon = Symbols.search_rounded,
  });

  final List<KinoraTabItem> items;

  /// Index into [items]; negative when none is selected (e.g. on Search).
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final bool showSearch;
  final bool searchSelected;
  final bool collapsed;
  final bool showLabels;
  final VoidCallback? onSearch;
  final VoidCallback? onHome;
  final VoidCallback? onExpand;
  final String searchLabel;
  final IconData searchIcon;

  @override
  State<KinoraTabBar> createState() => _KinoraTabBarState();
}

class _KinoraTabBarState extends State<KinoraTabBar> with TickerProviderStateMixin {
  /// Pill position in item units (0 = first tab), driven by a spring.
  late final AnimationController _pill = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex < 0 ? 0 : widget.selectedIndex.toDouble(),
  );

  /// 0 = capsule, 1 = circle.
  late final AnimationController _collapse = AnimationController.unbounded(vsync: this, value: _collapseTarget);

  /// 0 = tabs mode, 1 = Search mode (Home circle, Search button gone).
  late final AnimationController _search = AnimationController.unbounded(
    vsync: this,
    value: widget.searchSelected ? 1 : 0,
  );

  late final Listenable _ticks = Listenable.merge([_pill, _collapse, _search]);

  /// The covering route's slide of this page (a page pushed over the shell
  /// moves the whole shell, bar included). Null outside a route.
  Animation<double>? _covered;
  Listenable? _watched;

  // Targets the controllers were last sent to (set in initState: a lazy
  // initializer would first run in didUpdateWidget, against the new widget).
  late double _collapseGoal;
  late double _searchGoal;

  @override
  void initState() {
    super.initState();
    _collapseGoal = _collapseTarget;
    _searchGoal = widget.searchSelected ? 1 : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(covered, _covered) || _watched == null) {
      _covered = covered;
      _watched = covered == null ? _ticks : Listenable.merge([_ticks, covered]);
    }
  }

  double get _collapseTarget => widget.collapsed || widget.searchSelected ? 1 : 0;

  @override
  void didUpdateWidget(KinoraTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = KMotion.reduced(context);

    // Keep the pill on the bar first: clamping after a spring has started
    // would stop it short of its target.
    if (widget.items.isNotEmpty && _pill.value > widget.items.length - 1) {
      _pill.value = (widget.items.length - 1).toDouble();
    }
    if (oldWidget.selectedIndex != widget.selectedIndex && widget.selectedIndex >= 0) {
      final target = widget.selectedIndex.toDouble();
      // Coming back from Search the capsule is still a circle: place the pill
      // instead of sliding it from wherever it was.
      if (reduced || oldWidget.selectedIndex < 0 || oldWidget.searchSelected) {
        _pill.value = target;
      } else {
        _spring(_pill, target, KMotion.snappy);
      }
    }

    final collapseGoal = _collapseTarget;
    if (collapseGoal != _collapseGoal) {
      _collapseGoal = collapseGoal;
      _drive(_collapse, collapseGoal, reduced);
    }
    final searchGoal = widget.searchSelected ? 1.0 : 0.0;
    if (searchGoal != _searchGoal) {
      _searchGoal = searchGoal;
      _drive(_search, searchGoal, reduced);
    }
  }

  /// Interruptible: each change starts a spring from the current value and
  /// velocity.
  void _drive(AnimationController controller, double target, bool reduced) {
    if (reduced) {
      controller.value = target;
    } else {
      _spring(controller, target, KMotion.smooth, tolerance: _morphTolerance);
    }
  }

  /// The capsule ↔ circle springs stop within ~1 px (0.4 % of the travel)
  /// instead of the default 0.1 %: the default keeps a 420 ms spring going
  /// for ~810 ms, and every one of those frames re-blurs the bar's glass at a
  /// new size. With this it lands in ~520 ms, the last part invisible either
  /// way.
  static const Tolerance _morphTolerance = Tolerance(distance: 0.004, velocity: 0.05);

  /// Springs [controller] to [target] from its current value and velocity and
  /// lands exactly on [target] (a spring stops within its tolerance). A newer
  /// spring cancels this one, and a cancelled TickerFuture never completes.
  void _spring(
    AnimationController controller,
    double target,
    SpringDescription spring, {
    Tolerance tolerance = Tolerance.defaultTolerance,
  }) {
    KMotion.animateTo(controller, target, spring: spring, velocity: controller.velocity, tolerance: tolerance).then((
      _,
    ) {
      if (mounted) controller.value = target;
    });
  }

  @override
  void dispose() {
    _pill.dispose();
    _collapse.dispose();
    _search.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i != widget.selectedIndex) HapticFeedback.selectionClick();
    widget.onSelect(i);
  }

  void _tapCircle() {
    if (widget.searchSelected) {
      HapticFeedback.selectionClick();
      widget.onHome?.call();
    } else {
      widget.onExpand?.call();
    }
  }

  void _tapSearch() {
    if (!widget.searchSelected) HapticFeedback.selectionClick();
    widget.onSearch?.call();
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: SizedBox(
        height: KShellGeometry.barHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final capsuleWidth = KShellGeometry.capsuleWidth(
              context,
              constraints.maxWidth,
              showSearch: widget.showSearch,
            );
            // Phones: the fixed side inset. Tablets: the capped pair centred.
            final inset = KShellGeometry.barInset(context, constraints.maxWidth, showSearch: widget.showSearch);
            final dockInset = KShellGeometry.searchDockInset(context, constraints.maxWidth);
            // Tablets: the collapsed circles meet in the middle (phones: = inset).
            final collapsedInset = KShellGeometry.collapsedInset(
              context,
              constraints.maxWidth,
              showSearch: widget.showSearch,
            );
            return RepaintBoundary(
              child: AnimatedBuilder(
                animation: _watched!,
                builder: (context, _) => _buildBar(context, capsuleWidth.toDouble(), inset, collapsedInset, dockInset),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBar(BuildContext context, double capsuleWidth, double inset, double collapsedInset, double dockInset) {
    final m = _collapse.value;
    final mc = m.clamp(0.0, 1.0);
    // Where the circles sit: the expanded bar's inset, moving to the collapsed
    // one on the same spring as the capsule's width.
    final barSide = lerpDouble(inset, collapsedInset, m)!;
    final s = _search.value.clamp(0.0, 1.0);
    final width = lerpDouble(capsuleWidth, KShellGeometry.circle, m)!.clamp(KShellGeometry.circle * 0.9, capsuleWidth);
    final height = lerpDouble(KShellGeometry.barHeight, KShellGeometry.circle, mc)!;
    final searchSize = lerpDouble(KShellGeometry.barHeight, KShellGeometry.circle, mc)!;
    final searchOpacity = widget.showSearch ? 1 - s : 0.0;
    // While the bar morphs, or a page slides it sideways (a page pushed over
    // the shell, and back), the clips of its two glass surfaces keep the same
    // bounds on screen (see [BackdropCoverage]), so Impeller reuses the same
    // blur targets on every frame. Only then: the pinned bounds are wider
    // than the shapes, and switching them costs one allocation.
    final morphing = _collapse.isAnimating || _search.isAnimating;
    final sliding = (_covered?.status ?? AnimationStatus.dismissed) != AnimationStatus.dismissed;
    // Both surfaces are anchored by direction (capsule at the start, search
    // at the end), so the fixed rect hangs off the anchored edge.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final searchScale = lerpDouble(0.7, 1, searchOpacity.clamp(0.0, 1.0))!;
    BackdropCoverage? coverage(Rect local) => morphing || sliding
        ? BackdropCoverage(_inflate(local), fullWidth: sliding, repaint: sliding ? _covered : null)
        : null;
    final capsuleCoverage = coverage(
      rtl
          ? Rect.fromLTRB(width - capsuleWidth, height - KShellGeometry.barHeight, width, height)
          : Rect.fromLTRB(0, height - KShellGeometry.barHeight, capsuleWidth, height),
    );
    final searchCoverage = coverage(_searchCoverage(searchSize, searchScale, rtl: rtl));
    final tabsOpacity = _step((1 - mc * 2.2).clamp(0.0, 1.0));
    final circleOpacity = _step(((mc - 0.45) / 0.55).clamp(0.0, 1.0));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        PositionedDirectional(
          // In Search mode the Home circle sits where the Search screen's field
          // expects it: the plain side inset on phones, the centred pair on
          // tablets (see [KShellGeometry.searchDockInset]).
          start: lerpDouble(barSide, dockInset, s)!,
          bottom: 0,
          width: width,
          height: height,
          child: GlassSurface.nav(
            stableBackdropBounds: true,
            backdropCoverage: capsuleCoverage,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(KRadii.capsule)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (tabsOpacity > 0)
                    OverflowBox(
                      alignment: AlignmentDirectional.centerStart,
                      minWidth: capsuleWidth,
                      maxWidth: capsuleWidth,
                      minHeight: KShellGeometry.barHeight,
                      maxHeight: KShellGeometry.barHeight,
                      // Faded through its colours, not an opacity layer: the
                      // bar collapses while the page scrolls, and a layer
                      // here is an offscreen pass on each of those frames.
                      child: IgnorePointer(ignoring: mc > 0.3, child: _tabs(context, capsuleWidth, tabsOpacity)),
                    ),
                  if (circleOpacity > 0) _buildCircle(circleOpacity, s),
                ],
              ),
            ),
          ),
        ),
        if (searchOpacity > 0.01)
          PositionedDirectional(
            end: barSide,
            bottom: 0,
            width: searchSize,
            height: searchSize,
            child: IgnorePointer(
              ignoring: s > 0.5,
              child: Opacity(
                opacity: searchOpacity.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: searchScale,
                  child: Semantics(
                    button: true,
                    selected: widget.searchSelected,
                    label: widget.searchLabel,
                    excludeSemantics: true,
                    onTap: _tapSearch,
                    child: Pressable(
                      onTap: _tapSearch,
                      pressedScale: 0.92,
                      child: GlassCircle(
                        size: searchSize,
                        nav: true,
                        stableBackdropBounds: true,
                        backdropCoverage: searchCoverage,
                        child: _searchGlyph(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The search circle's largest size ([KShellGeometry.barHeight], anchored at
  /// its bottom end corner) in the local coordinates of the circle at [size],
  /// seen through the [Transform.scale] around its centre: on screen it does
  /// not move or change size while the circle shrinks and fades.
  static Rect _searchCoverage(double size, double scale, {required bool rtl}) {
    final center = Offset(size / 2, size / 2);
    const bar = KShellGeometry.barHeight;
    final full = rtl ? Rect.fromLTRB(0, size - bar, bar, size) : Rect.fromLTRB(size - bar, size - bar, size, size);
    return Rect.fromPoints(center + (full.topLeft - center) / scale, center + (full.bottomRight - center) / scale);
  }

  /// Nudged off whole-pixel edges, which float error in the moving local
  /// coordinates could otherwise round to a pixel more or less from frame to
  /// frame (Impeller rounds the clip's bounds out).
  static Rect _inflate(Rect r) => r.inflate(0.01);

  /// Steps in a fade. The tabs and the circle's icon fade through their
  /// colours (see [_buildTabs]), and a colour that changes makes every glyph
  /// shape its text again: with a step the fade changes them a few times
  /// instead of on every frame of the morph, and the frames in between reuse
  /// the widgets of the last step ([_tabs], [_buildCircle]).
  static const int _fadeSteps = 6;

  static double _step(double opacity) => (opacity * _fadeSteps).round() / _fadeSteps;

  // The tabs as of the last build, and what they were built from.
  Widget? _tabsBuilt;
  Object? _tabsKey;

  /// [_buildTabs], built again only when something it shows has changed (not
  /// for the width and height of the capsule, which it does not depend on).
  Widget _tabs(BuildContext context, double capsuleWidth, double opacity) {
    final key = (
      capsuleWidth,
      opacity,
      _pill.value,
      _pill.velocity,
      widget.items,
      widget.selectedIndex,
      widget.showLabels,
      Directionality.of(context),
    );
    if (_tabsKey != key || _tabsBuilt == null) {
      _tabsKey = key;
      // Behind its own boundary: its picture is painted again only when it
      // changes, not on every frame of the capsule's size.
      _tabsBuilt = RepaintBoundary(child: _buildTabs(context, capsuleWidth, opacity));
    }
    return _tabsBuilt!;
  }

  // The Search circle's icon: the same widget on every frame of a morph.
  Widget? _searchGlyphBuilt;
  IconData? _searchGlyphIcon;

  Widget _searchGlyph() {
    if (_searchGlyphIcon != widget.searchIcon || _searchGlyphBuilt == null) {
      _searchGlyphIcon = widget.searchIcon;
      _searchGlyphBuilt = AppIcon(widget.searchIcon, size: 25, fill: 0, weight: 600, color: KColors.text);
    }
    return _searchGlyphBuilt!;
  }

  Widget? _circleBuilt;
  Object? _circleKey;

  /// The collapsed circle's content: the active tab's icon, cross-fading to
  /// the Home icon in Search mode. The whole circle is the tap target.
  Widget _buildCircle(double opacity, double s) {
    final activeAlpha = _step(opacity * (1 - s));
    final homeAlpha = _step(opacity * s);
    final key = (activeAlpha, homeAlpha, widget.items, widget.selectedIndex, widget.searchSelected);
    if (_circleKey != key || _circleBuilt == null) {
      _circleKey = key;
      _circleBuilt = _circle(activeAlpha, homeAlpha);
    }
    return _circleBuilt!;
  }

  Widget _circle(double activeAlpha, double homeAlpha) {
    final items = widget.items;
    final active = widget.selectedIndex >= 0 && widget.selectedIndex < items.length
        ? items[widget.selectedIndex]
        : (items.isNotEmpty ? items.first : null);
    final home = items.isNotEmpty ? items.first : null;
    final label = widget.searchSelected ? home?.label : active?.label;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: _tapCircle,
      child: Pressable(
        onTap: _tapCircle,
        pressedScale: 0.92,
        // Icon alpha instead of opacity layers (see [_buildTabs]).
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (active != null && activeAlpha > 0)
              _icon(active.icon, _faded(KColors.tabActive, activeAlpha), filled: true),
            if (home != null && homeAlpha > 0) _icon(home.icon, _faded(KColors.tabActive, homeAlpha), filled: true),
          ],
        ),
      ),
    );
  }

  static Color _faded(Color color, double opacity) =>
      opacity >= 1 ? color : color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0));

  /// The tabs and their pill at [opacity], applied to each colour.
  Widget _buildTabs(BuildContext context, double capsuleWidth, double opacity) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    const pad = 4.0;
    final itemWidth = (capsuleWidth - 2 * pad) / items.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final p = _pill.value;
    final hasSelection = widget.selectedIndex >= 0 && widget.selectedIndex < items.length;

    // Liquid feel: the pill stretches a little with its speed.
    final stretch = 1 + (_pill.velocity.abs() * 0.035).clamp(0.0, 0.22);
    final pillWidth = itemWidth * stretch;
    final pillCenter = pad + (p + 0.5) * itemWidth;
    final pillLeft = rtl ? capsuleWidth - pillCenter - pillWidth / 2 : pillCenter - pillWidth / 2;
    final pillInset = widget.showLabels ? 4.0 : 6.0;

    return Stack(
      children: [
        if (hasSelection)
          Positioned(
            left: pillLeft,
            width: pillWidth,
            top: pillInset,
            bottom: pillInset,
            child: DecoratedBox(
              decoration: opacity >= 1
                  ? _pillDecoration
                  : ShapeDecoration(
                      color: _faded(_pillFill, opacity),
                      shape: StadiumBorder(side: BorderSide(color: _faded(_pillEdge, opacity), width: 1)),
                      shadows: [
                        BoxShadow(
                          color: _faded(_pillEdge, opacity),
                          blurRadius: 0,
                          offset: const Offset(0, 1),
                          spreadRadius: -1,
                        ),
                      ],
                    ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: pad),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                SizedBox(
                  width: itemWidth,
                  height: KShellGeometry.barHeight,
                  child: _buildItem(i, hasSelection ? (1 - (p - i).abs()).clamp(0.0, 1.0) : 0.0, opacity),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static const Color _pillFill = Color(0x2EFFFFFF); // rgba(255,255,255,.18): carries the white active tab
  static const Color _pillEdge = Color(0x14FFFFFF);
  static const ShapeDecoration _pillDecoration = ShapeDecoration(
    color: _pillFill,
    shape: StadiumBorder(side: BorderSide(color: _pillEdge, width: 1)),
    shadows: [BoxShadow(color: _pillEdge, blurRadius: 0, offset: Offset(0, 1), spreadRadius: -1)],
  );

  Widget _buildItem(int i, double highlight, double opacity) {
    final item = widget.items[i];
    final selected = i == widget.selectedIndex;
    final color = _faded(
      highlight >= 0.99
          ? KColors.tabActive
          : (highlight <= 0.01 ? KColors.tabIdle : Color.lerp(KColors.tabIdle, KColors.tabActive, highlight)!),
      opacity,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: () => _select(i),
      onLongPress: item.onLongPress,
      child: Pressable(
        onTap: () => _select(i),
        onLongPress: item.onLongPress == null
            ? null
            : () {
                Feedback.forLongPress(context);
                item.onLongPress!();
              },
        pressedScale: 0.9,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _icon(item.icon, color, filled: selected),
            if (widget.showLabels) ...[
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      letterSpacing: -0.1,
                      color: color,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Every tab icon is the same size; selection only fills it and tints it.
  static Widget _icon(IconData icon, Color color, {required bool filled}) =>
      AppIcon(icon, size: 26, fill: filled ? 1 : 0, weight: filled ? 600 : 500, color: color);
}
