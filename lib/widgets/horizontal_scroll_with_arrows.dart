import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../kinora/glass.dart';
import '../kinora/phone_layout.dart';
import '../kinora/pressable.dart';
import '../kinora/tokens.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';

/// A wrapper widget that adds hover-activated navigation arrows to horizontal scrolling content.
/// The arrows only appear on desktop/web platforms and hide at scroll boundaries.
///
/// This widget creates and manages its own ScrollController internally. Use the [builder]
/// constructor to access the ScrollController for the scrollable child widget.
class HorizontalScrollWithArrows extends StatefulWidget {
  final Widget Function(ScrollController) builder;
  final double scrollAmount;
  final ScrollController? controller;

  /// How far the start edge of this row is covered by something drawn over it
  /// (the Kinora desktop sidebar, when the row scrolls under it). The back
  /// arrow sits this far in, so it stays in the visible area.
  final double startInset;

  /// Distance from the top of the row to the vertical centre of its artwork,
  /// where the arrows are centred. Null: the middle of the row.
  final double? artworkCenter;

  const HorizontalScrollWithArrows({
    super.key,
    required this.builder,
    this.scrollAmount = 0.8, // Scroll by 80% of viewport width by default
    this.controller,
    this.startInset = 0,
    this.artworkCenter,
  });

  @override
  State<HorizontalScrollWithArrows> createState() => _HorizontalScrollWithArrowsState();
}

class _HorizontalScrollWithArrowsState extends State<HorizontalScrollWithArrows> {
  late ScrollController _scrollController;
  late bool _ownsController;
  late final bool _listensForScrollState;
  bool _isHovering = false;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _scrollController = widget.controller ?? ScrollController();
    _listensForScrollState = PlatformDetector.isDesktopOS();
    if (_listensForScrollState) {
      _scrollController.addListener(_updateScrollState);
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollState());
    }
  }

  @override
  void didUpdateWidget(covariant HorizontalScrollWithArrows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;

    if (_listensForScrollState) {
      _scrollController.removeListener(_updateScrollState);
    }
    if (_ownsController) {
      _scrollController.dispose();
    }
    _ownsController = widget.controller == null;
    _scrollController = widget.controller ?? ScrollController();
    if (_listensForScrollState) {
      _scrollController.addListener(_updateScrollState);
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollState());
    }
  }

  @override
  void dispose() {
    if (_listensForScrollState) {
      _scrollController.removeListener(_updateScrollState);
    }
    if (_ownsController) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _updateScrollState() {
    if (!mounted || _scrollController.positions.length != 1) {
      if (mounted && (_canScrollLeft || _canScrollRight)) {
        setState(() {
          _canScrollLeft = false;
          _canScrollRight = false;
        });
      }
      return;
    }

    final position = _scrollController.position;
    final isScrollable = position.maxScrollExtent > 0;
    final newLeft = isScrollable && position.pixels > 0;
    final newRight = isScrollable && position.pixels < position.maxScrollExtent;
    if (newLeft != _canScrollLeft || newRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = newLeft;
        _canScrollRight = newRight;
      });
    }
  }

  void _animateScroll(double direction) {
    if (_scrollController.positions.length != 1) return;
    final position = _scrollController.position;
    final delta = direction * position.viewportDimension * widget.scrollAmount;
    final targetScroll = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    _scrollController.animateTo(targetScroll, duration: tokens(context).slow, curve: Curves.easeInOut);
  }

  void _scrollLeft() => _animateScroll(-1);

  void _scrollRight() => _animateScroll(1);

  Widget _buildArrowButton({
    required bool start,
    required IconData icon,
    required VoidCallback onPressed,
    required bool canScroll,
    required bool glass,
  }) {
    final visible = _isHovering && canScroll;
    final arrow = AnimatedOpacity(
      opacity: visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      child: IgnorePointer(
        ignoring: !visible,
        child: glass
            ? _GlassArrow(icon: icon, onPressed: onPressed)
            : _NavigationArrow(icon: icon, onPressed: onPressed),
      ),
    );
    final edge = glass ? 16.0 : 8.0;
    final center = widget.artworkCenter;
    // Kinora desktop: glass rings like the hero's, `edge` clear of the visible
    // edge (past the sidebar at the start), centred on the artwork.
    final startEdge = start ? edge + (glass ? widget.startInset : 0) : null;
    final endEdge = start ? null : edge;
    if (glass && center != null) {
      return PositionedDirectional(
        start: startEdge,
        end: endEdge,
        top: math.max(0, center - _GlassArrow.size / 2),
        child: arrow,
      );
    }
    return PositionedDirectional(
      start: startEdge,
      end: endEdge,
      top: 0,
      bottom: 0,
      child: Center(child: arrow),
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(_scrollController);

    // Hover arrows need a mouse; isDesktop(context) is also true on TV where
    // the MouseRegion + scroll-notification machinery is dead weight per row.
    if (!PlatformDetector.isDesktopOS()) {
      return child;
    }

    final glass = kinoraDesktop(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _updateScrollState();
          return false;
        },
        child: Stack(
          children: [
            child,
            _buildArrowButton(
              start: true,
              icon: Symbols.chevron_left_rounded,
              onPressed: _scrollLeft,
              canScroll: _canScrollLeft,
              glass: glass,
            ),
            _buildArrowButton(
              start: false,
              icon: Symbols.chevron_right_rounded,
              onPressed: _scrollRight,
              canScroll: _canScrollRight,
              glass: glass,
            ),
          ],
        ),
      ),
    );
  }
}

class _NavigationArrow extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _NavigationArrow({required this.icon, required this.onPressed});

  @override
  State<_NavigationArrow> createState() => _NavigationArrowState();
}

class _NavigationArrowState extends State<_NavigationArrow> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) {
          setState(() => _isPressed = false);
          widget.onPressed();
        },
        onTapCancel: () => setState(() => _isPressed = false),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: _isPressed ? 0.9 : 0.7),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 8, spreadRadius: 0)],
          ),
          child: AppIcon(widget.icon, fill: 1, color: Colors.white, size: 32),
        ),
      ),
    );
  }
}

/// The Kinora desktop arrow: the same glass ring as the home hero's.
class _GlassArrow extends StatelessWidget {
  const _GlassArrow({required this.icon, required this.onPressed});

  static const double size = 44;

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Pressable(
        onTap: onPressed,
        child: GlassCircle(
          size: size,
          child: AppIcon(icon, size: 22, fill: 0, weight: 700, color: KColors.text),
        ),
      ),
    );
  }
}
