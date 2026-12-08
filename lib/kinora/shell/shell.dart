import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../hero_source.dart';
import '../motion.dart';
import 'geometry.dart';
import 'tab_bar.dart';

/// The phone shell: tab content edge to edge with the floating
/// [KinoraTabBar] over it.
///
/// * Content scrolls behind the bar. The bar's occupied height is exposed as
///   [KinoraShellInsets] AND added to `MediaQuery.padding.bottom` of the
///   content, so padding-aware scroll views (ListView, SafeArea,
///   SliverSafeArea…) clear the bar with no extra work. `viewPadding.bottom`
///   stays the real system inset.
/// * Scrolling the content down minimises the bar to a circle; scrolling up,
///   reaching the top or tapping the circle expands it. Detected from the
///   content's vertical [ScrollNotification]s (depth ≤ 1, so a vertical list
///   inside a horizontal pager or a NestedScrollView body also counts).
/// * Tapping the active tab again scrolls its content to the top.
/// * With the keyboard up the bar hides, except on Search where it rides
///   above the keyboard with the Search field.
/// * Builds its own [Scaffold] (floating snackbars sit above the bar).
class KinoraShell extends StatefulWidget {
  const KinoraShell({
    super.key,
    required this.body,
    required this.items,
    required this.selectedIndex,
    required this.selectionKey,
    required this.onTabSelected,
    this.showSearch = false,
    this.searchSelected = false,
    this.showLabels = true,
    this.onSearch,
    this.onHome,
    this.searchLabel = 'Search',
    this.accessory,
    this.accessoryHeight = 0,
    this.measureKey,
  });

  final Widget body;
  final List<KinoraTabItem> items;
  final int selectedIndex;

  /// Identity of the visible tab (e.g. its id); a change re-expands the bar
  /// and scopes the scroll-to-top target.
  final Object selectionKey;

  /// Called for every tab tap, including a re-tap of the active tab (after
  /// the shell has started scrolling it to the top).
  final ValueChanged<int> onTabSelected;
  final bool showSearch;
  final bool searchSelected;
  final bool showLabels;
  final VoidCallback? onSearch;
  final VoidCallback? onHome;
  final String searchLabel;

  /// Optional pill floating centred above the bar (offline reconnect).
  final Widget? accessory;
  final double accessoryHeight;

  /// Attached to an invisible box as tall as everything the shell occupies at
  /// the bottom (bar, gap, inset), for callers that measure it.
  final Key? measureKey;

  @override
  State<KinoraShell> createState() => _KinoraShellState();
}

class _KinoraShellState extends State<KinoraShell> {
  final ValueNotifier<bool> _collapsed = ValueNotifier(false);
  final Map<Object, WeakReference<ScrollableState>> _scrollables = {};
  double _travel = 0;

  /// Scroll distance downwards that minimises the bar.
  static const double _collapseDistance = 28;

  /// Scroll distance upwards that expands it again. Longer than the way down,
  /// so a slow scroll that drifts back a little does not flip the bar back
  /// and forth: each flip is half a second of the glass changing size.
  static const double _expandDistance = 56;

  @override
  void didUpdateWidget(KinoraShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionKey != widget.selectionKey) {
      _travel = 0;
      _collapsed.value = false;
    }
  }

  ModalRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// Whether a page is covering the shell's route, or is sliding in or out
  /// over it. The bar is not touched then: whatever the tab's list does while
  /// it is covered (its extent corrected, its position restored) is not the
  /// user scrolling, and the bar's morph is a blur re-drawn at a new size on
  /// every frame of it, on top of the page's own slide.
  bool get _covered {
    final route = _route;
    return route != null && (!route.isCurrent || route.secondaryAnimation!.status != AnimationStatus.dismissed);
  }

  @override
  void dispose() {
    _collapsed.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth > 1) return false;
    final known = _scrollables[widget.selectionKey]?.target;
    // Which scrollable this is only needs finding when a scroll starts (or
    // none is known): not on every pixel of it.
    if (known == null || !known.mounted || n is ScrollStartNotification) {
      final scrollable = n.context?.findAncestorStateOfType<ScrollableState>();
      // Prefer the outermost vertical scrollable of the tab.
      if (scrollable != null && (known == null || !known.mounted || n.depth == 0)) {
        _scrollables[widget.selectionKey] = WeakReference(scrollable);
      }
    }
    if (widget.searchSelected || n is! ScrollUpdateNotification) return false;
    if (_covered) {
      _travel = 0;
      return false;
    }
    // A page flying back into its card scrolled the card clear of this bar:
    // not the user, so the bar stays as it is.
    if (KHeroRegistry.revealing) {
      _travel = 0;
      return false;
    }

    final m = n.metrics;
    if (!m.hasContentDimensions || m.maxScrollExtent - m.minScrollExtent < 120) return false;
    if (m.pixels <= m.minScrollExtent + 4) {
      _travel = 0;
      _setCollapsed(false);
      return false;
    }
    // Ignore the rubber band past the end: its rebound reads as "scroll up".
    if (m.pixels >= m.maxScrollExtent) return false;

    final delta = n.scrollDelta ?? 0;
    if (delta == 0) return false;
    if ((delta > 0) != (_travel > 0)) _travel = 0;
    _travel += delta;
    if (_travel > _collapseDistance) {
      _setCollapsed(true);
    } else if (_travel < -_expandDistance) {
      _setCollapsed(false);
    }
    return false;
  }

  /// Scroll notifications can arrive mid-layout (metrics corrections); defer
  /// the rebuild they cause to after the frame in that case.
  void _setCollapsed(bool value) {
    if (_collapsed.value == value) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _collapsed.value = value;
      });
    } else {
      _collapsed.value = value;
    }
  }

  void _select(int index) {
    if (index == widget.selectedIndex) {
      _scrollToTop();
      _collapsed.value = false;
    }
    widget.onTabSelected(index);
  }

  void _scrollToTop() {
    final scrollable = _scrollables[widget.selectionKey]?.target;
    if (scrollable == null || !scrollable.mounted) return;
    final position = scrollable.position;
    if (!position.hasPixels || position.pixels <= position.minScrollExtent) return;
    if (KMotion.reduced(context)) {
      position.jumpTo(position.minScrollExtent);
      return;
    }
    // Long lists: jump most of the way so the animation stays short.
    final far = position.viewportDimension * 3;
    if (position.pixels - position.minScrollExtent > far) position.jumpTo(position.minScrollExtent + far);
    position.animateTo(position.minScrollExtent, duration: KMotion.slow, curve: KMotion.easeOut);
  }

  // The bar and its accessory, built once per configuration. The shell
  // itself is rebuilt on every frame of the keyboard animation (it reads the
  // keyboard inset to place the bar); the bar's own subtree does not depend
  // on it and must not be rebuilt along.
  KinoraShell? _barFor;
  Widget? _bar;

  Widget _buildBar() {
    if (identical(_barFor, widget) && _bar != null) return _bar!;
    final accessory = widget.accessory;
    _barFor = widget;
    return _bar = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (accessory != null) ...[
          SizedBox(
            height: widget.accessoryHeight,
            child: Center(child: accessory),
          ),
          const SizedBox(height: KShellGeometry.accessoryGap),
        ],
        ValueListenableBuilder<bool>(
          valueListenable: _collapsed,
          builder: (context, collapsed, _) => KinoraTabBar(
            items: widget.items,
            selectedIndex: widget.selectedIndex,
            onSelect: _select,
            showSearch: widget.showSearch,
            searchSelected: widget.searchSelected,
            collapsed: collapsed && !widget.searchSelected,
            showLabels: widget.showLabels,
            searchLabel: widget.searchLabel,
            onSearch: widget.onSearch,
            onHome: widget.onHome,
            onExpand: () => _collapsed.value = false,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final systemBottom = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final sideInsets = MediaQuery.viewPaddingOf(context);
    final keyboardUp = keyboard > 0;
    // The Scaffold does not resize for the keyboard (avoiding relayouts across
    // every tab on each keyboard frame); the bar sits directly at
    // max(system inset, keyboard) + gap above the screen bottom.
    final barBottom = math.max(systemBottom, keyboard) + KShellGeometry.bottomGap;
    final accessory = widget.accessory;
    final accessoryExtent = accessory == null ? 0.0 : widget.accessoryHeight + KShellGeometry.accessoryGap;
    // Content padding does not follow the keyboard (it would relayout every
    // tab on each keyboard frame); it is the resting footprint of the bar.
    final occupied = systemBottom + KShellGeometry.bottomGap + KShellGeometry.barHeight + accessoryExtent;
    final insets = KShellInsetsData(bottom: occupied, barBottom: barBottom);
    final barVisible = !keyboardUp || widget.searchSelected;

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      // An invisible stand-in for the bar: the Scaffold extends the body under
      // it and lifts floating snackbars above it. Kept mounted while the
      // keyboard is up so keyboard frames never trigger a Scaffold relayout.
      bottomNavigationBar: IgnorePointer(
        child: SizedBox(key: widget.measureKey, height: occupied),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  padding: mq.padding.copyWith(bottom: occupied),
                  viewPadding: mq.viewPadding.copyWith(bottom: systemBottom),
                ),
                child: KinoraShellInsets(
                  data: insets,
                  child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.body),
                ),
              );
            },
          ),
          Positioned(
            // Clear of side cutouts when a phone is rotated.
            left: sideInsets.left,
            right: sideInsets.right,
            bottom: barBottom,
            child: IgnorePointer(
              ignoring: !barVisible,
              child: AnimatedOpacity(opacity: barVisible ? 1 : 0, duration: KMotion.fast, child: _buildBar()),
            ),
          ),
        ],
      ),
    );
  }
}
