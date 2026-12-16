import 'package:flutter/foundation.dart';
import 'desktop/geometry.dart';
import 'phone_layout.dart';
import 'package:flutter/material.dart';

import 'fades.dart';
import 'tokens.dart';

/// iOS 26 large-title header of a phone page (Películas, Series, Bibliotecas):
/// a big bold title on the leading edge with the page's actions beside it, and
/// an optional row under it (the tab selector), all on the page inset
/// ([KSpace.screenH]).
///
/// It is ordinary scroll content: it scrolls away with the page, and
/// [KCollapsedTitleBar] takes over at the top of the screen.
class KLargeTitleHeader extends StatelessWidget {
  const KLargeTitleHeader({super.key, required this.title, this.trailing, this.bottom});

  /// The title: a [Text] (it gets [KText.largeTitle]) or a control wrapping one.
  final Widget title;

  /// Actions on the trailing edge of the title row.
  final Widget? trailing;

  /// Full-width row under the title; it insets its own content.
  final Widget? bottom;

  /// Height of the title row.
  static const double titleRowHeight = 52;

  @override
  Widget build(BuildContext context) {
    // Desktop: no status bar, so the title gets room from the window's top.
    final top = MediaQuery.paddingOf(context).top + (kinoraDesktop(context) ? 28 : 0);
    return Padding(
      padding: EdgeInsets.only(top: top + 4, bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: titleRowHeight,
            child: Padding(
              // The actions are icon buttons with their own 8 px of padding.
              padding: EdgeInsetsDirectional.only(
                start: KSpace.screenH + kinoraSidebarInset(context),
                end: trailing == null ? KSpace.screenH : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DefaultTextStyle.merge(
                        style: KText.largeTitle,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        child: Semantics(header: true, child: title),
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
          if (bottom != null) Padding(padding: const EdgeInsets.only(top: 8), child: bottom),
        ],
      ),
    );
  }
}

/// Theme for the tab selector chips under a [KLargeTitleHeader]: the active
/// chip is white with black text, the others a faint white fill with
/// secondary text. No accent colour.
class KLargeTitleChipTheme extends StatelessWidget {
  const KLargeTitleChipTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: KColors.text,
          onPrimary: const Color(0xFF000000),
          surfaceContainerHighest: const Color(0x1FFFFFFF),
          onSurfaceVariant: KColors.textSecondary,
        ),
        textTheme: theme.textTheme.copyWith(
          labelLarge: const TextStyle(fontFamily: 'Inter', fontSize: 14, letterSpacing: -0.1, height: 1.2),
        ),
      ),
      child: child,
    );
  }
}

/// The small centred title that replaces a [KLargeTitleHeader] once it has
/// scrolled under the top of the screen, over a top-down gradient scrim that
/// keeps the status bar legible above scrolling content.
///
/// Gradient only (it spans the full width over scrolling content). It listens
/// to a clamped 0..1 fraction of [controller], so it repaints one small layer
/// and only while the header is crossing the top; deep in the page scrolling
/// costs it nothing.
class KCollapsedTitleBar extends StatefulWidget {
  const KCollapsedTitleBar({
    super.key,
    required this.controller,
    required this.title,
    this.start = 44,
    this.distance = 40,
  });

  final ScrollController controller;
  final String title;

  /// Scroll offset at which the bar starts to appear (the large title is
  /// about to leave) and the distance over which it fades in.
  final double start;
  final double distance;

  static const double height = 44;

  @override
  State<KCollapsedTitleBar> createState() => _KCollapsedTitleBarState();
}

class _KCollapsedTitleBarState extends State<KCollapsedTitleBar> {
  late _Fraction _fraction = _Fraction(widget.controller, widget.start, widget.distance);

  @override
  void didUpdateWidget(KCollapsedTitleBar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller || old.start != widget.start || old.distance != widget.distance) {
      _fraction.dispose();
      _fraction = _Fraction(widget.controller, widget.start, widget.distance);
    }
  }

  @override
  void dispose() {
    _fraction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return IgnorePointer(
      child: SizedBox(
        height: top + KCollapsedTitleBar.height + 28,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _ScrimPainter(_fraction),
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(64, top, 64, 0),
                child: SizedBox(
                  height: KCollapsedTitleBar.height,
                  child: Center(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _fraction,
                      // The text colour's alpha, not an Opacity layer.
                      builder: (context, value, _) => value <= 0
                          ? const SizedBox.shrink()
                          : ExcludeSemantics(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                  color: KColors.text.withValues(alpha: value),
                                ),
                              ),
                            ),
                    ),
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

/// `(offset - start) / distance` clamped to 0..1; notifies only when that
/// value changes.
class _Fraction extends ChangeNotifier implements ValueListenable<double> {
  _Fraction(this.controller, this.start, this.distance) {
    controller.addListener(_update);
    _update();
  }

  final ScrollController controller;
  final double start;
  final double distance;
  double _value = 0;

  @override
  double get value => _value;

  void _update() {
    final offset = controller.hasClients && controller.positions.length == 1 ? controller.offset : 0.0;
    final v = ((offset - start) / distance).clamp(0.0, 1.0);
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

class _ScrimPainter extends CustomPainter {
  _ScrimPainter(this.fraction) : super(repaint: fraction);

  final ValueListenable<double> fraction;
  static const Color _tint = Color(0xE6000000);

  @override
  void paint(Canvas canvas, Size size) {
    final strength = fraction.value;
    if (strength <= 0 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: ProgressiveBlur.colorsFor(_tint, strength),
        stops: ProgressiveBlur.stops,
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.fraction != fraction;
}
