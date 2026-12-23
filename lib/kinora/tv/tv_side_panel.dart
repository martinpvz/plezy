import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../utils/owned_routes.dart';
import '../../widgets/rasterized_gradient.dart';
import '../motion.dart';
import 'tv_focus.dart';
import 'tv_tokens.dart';

/// The TV side panel (Acciones, Ajustes and Detalle mockups): 720 px of the
/// 1920 canvas on the right edge, full height, over a dim scrim.
abstract final class KTvPanel {
  static const double width = 720;
  static const Color surface = Color(0xFF1C1C1E);
  static const Color scrim = Color(0x8C000000); // .55
  static const Duration duration = Duration(milliseconds: 250);
  static const Curve curve = Curves.easeOutCubic;
}

/// Scrim + the panel sliding in from the right, on the TV canvas.
///
/// [progress] is 0 (off screen) to 1 (at rest). Per frame only a transform
/// (the panel) and a flat colour (the scrim) change; no blur, no opacity
/// layer. Used by [showKTvSidePanel] and by the hosted sheets
/// (`OverlaySheetHost`) when they present as the panel on a TV.
class KTvSidePanelLayer extends StatelessWidget {
  const KTvSidePanelLayer({
    super.key,
    required this.progress,
    required this.child,
    this.onDismiss,
    this.drawScrim = true,
  });

  final Animation<double> progress;
  final Widget child;

  /// A tap on the scrim (null: it only blocks).
  final VoidCallback? onDismiss;

  /// False when the owner paints its own scrim.
  final bool drawScrim;

  @override
  Widget build(BuildContext context) {
    return KTvCanvas(
      child: Stack(
        children: [
          if (drawScrim)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: progress,
                    builder: (context, _) =>
                        ColoredBox(color: KTvPanel.scrim.withValues(alpha: 0.55 * progress.value.clamp(0.0, 1.0))),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: KTvPanel.width,
            child: AnimatedBuilder(
              animation: progress,
              builder: (context, child) => Transform.translate(
                offset: Offset(KTvPanel.width * (1 - KTvPanel.curve.transform(progress.value.clamp(0.0, 1.0))), 0),
                child: child,
              ),
              child: RepaintBoundary(child: KTvSidePanelSurface(child: child)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The panel's flat dark surface: opaque, with a [Material] for its
/// descendants and a focus traversal group of its own.
class KTvSidePanelSurface extends StatelessWidget {
  const KTvSidePanelSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: KTvPanel.surface,
      child: Material(
        type: MaterialType.transparency,
        child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(), child: child),
      ),
    );
  }
}

/// Opens [builder] as the TV side panel and returns what it pops with.
///
/// Slides in from the right (transform only, 250 ms), dims the page, takes
/// the D-pad (focus stays inside until it closes) and closes on Back, on
/// Escape and on a tap outside. Give the first thing to focus `autofocus`.
Future<T?> showKTvSidePanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
  bool useRootNavigator = false,
  String? barrierLabel,
}) {
  return pushOwnedRoute(
    context,
    Navigator.of(context, rootNavigator: useRootNavigator),
    KTvSidePanelRoute<T>(
      builder: builder,
      dismissible: dismissible,
      barrierLabel: barrierLabel ?? MaterialLocalizations.of(context).scrimLabel,
    ),
  );
}

/// Route behind [showKTvSidePanel].
class KTvSidePanelRoute<T> extends PopupRoute<T> {
  KTvSidePanelRoute({required this.builder, this.dismissible = true, this.barrierLabel, super.settings});

  final WidgetBuilder builder;
  final bool dismissible;

  @override
  final String? barrierLabel;

  @override
  Color? get barrierColor => null; // the layer paints the scrim

  @override
  bool get barrierDismissible => dismissible;

  @override
  Duration get transitionDuration {
    final nav = navigator;
    return nav != null && KMotion.reduced(nav.context) ? Duration.zero : KTvPanel.duration;
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        // Escape, remote Back, gamepad B and goBack all close it.
        if (dismissible) return handleBackKeyNavigation(context, event);
        return KeyEventResult.ignored;
      },
      child: Semantics(scopesRoute: true, explicitChildNodes: true, child: Builder(builder: builder)),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return KTvSidePanelLayer(
      progress: animation,
      onDismiss: dismissible ? () => Navigator.of(context).maybePop() : null,
      // The layer wraps the panel surface around the page.
      child: child,
    );
  }
}

/// The usual panel contents: a title (800 / 36), an optional quiet subtitle,
/// a scrolling [body] and an optional [footer] pinned to the bottom (the
/// "Cerrar" / "Guardar" button).
///
/// Up on a footer that has focus goes back to the body's rows. A body with
/// nothing to focus (the synopsis) is scrolled by Up / Down instead, so long
/// text can be read with the D-pad.
class KTvPanelScaffold extends StatefulWidget {
  const KTvPanelScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    this.footer,
    this.padding = const EdgeInsets.fromLTRB(56, 64, 56, 64),
    this.header,
  });

  final String? title;
  final String? subtitle;

  /// Replaces the title block (the actions panel's poster header).
  final Widget? header;
  final Widget body;
  final Widget? footer;
  final EdgeInsets padding;

  @override
  State<KTvPanelScaffold> createState() => _KTvPanelScaffoldState();
}

class _KTvPanelScaffoldState extends State<KTvPanelScaffold> {
  final ScrollController _scroll = ScrollController();

  /// Never focused: it only tells whether the body has rows to go back to.
  final FocusNode _body = FocusNode(debugLabel: 'KTvPanelBody', canRequestFocus: false, skipTraversal: true);

  /// More of the list below the visible part: a short fade says the list goes on instead of cutting a row.
  final ValueNotifier<bool> _moreBelow = ValueNotifier(false);

  // The fade is one 48 px strip, drawn as a pre-rasterized texture.
  static const double _fadeHeight = 48;
  static final LinearGradient _fade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [KTvPanel.surface.withValues(alpha: 0), KTvPanel.surface],
  );

  @override
  void dispose() {
    _scroll.dispose();
    _body.dispose();
    _moreBelow.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return false;
    final more = metrics.extentAfter > 1;
    if (more != _moreBelow.value) {
      // Metrics notifications arrive while the frame is laid out: notify after it.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        // Read again: the list may have moved between the notice and the end of the frame.
        if (mounted && _scroll.hasClients) _moreBelow.value = _scroll.position.extentAfter > 1;
      });
    }
    return false;
  }

  /// Footer focus + Up / Down: Up returns to the body's rows (the focus system's own move); with no rows, or
  /// with more to see below, scroll the body. At either end the key is left alone.
  KeyEventResult _footerKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable || !_scroll.hasClients) return KeyEventResult.ignored;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    if (!up && !down) return KeyEventResult.ignored;
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) return KeyEventResult.ignored;
    if (up && _body.traversalDescendants.isNotEmpty) return KeyEventResult.ignored;
    // Buttons one over another (Guardar / Cancelar): between them first.
    final from = FocusManager.instance.primaryFocus?.rect.center.dy;
    if (from != null &&
        node.traversalDescendants.any((n) => up ? n.rect.center.dy < from - 1 : n.rect.center.dy > from + 1)) {
      return KeyEventResult.ignored;
    }
    final target = (position.pixels + (down ? 260 : -260)).clamp(0.0, position.maxScrollExtent);
    if (target == position.pixels) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) KTvKeyRepeat.note();
    KMotion.scrollTo(
      _scroll,
      target,
      duration: KMotion.d(context, KTvKeyRepeat.pick(const Duration(milliseconds: 120), KTvKeyRepeat.fastScroll)),
      curve: Curves.easeOut,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header != null)
            widget.header!
          else if (widget.title != null) ...[
            Semantics(
              header: true,
              child: Text(
                widget.title!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
            if (widget.subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  widget.subtitle!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    color: Color(0x8CFFFFFF),
                  ),
                ),
              ),
            const SizedBox(height: 28),
          ],
          Expanded(
            child: Stack(
              children: [
                NotificationListener<ScrollMetricsNotification>(
                  onNotification: (n) => _onMetrics(n.metrics),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) => _onMetrics(n.metrics),
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      clipBehavior: Clip.hardEdge,
                      child: Focus(focusNode: _body, includeSemantics: false, child: widget.body),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: _fadeHeight,
                  child: IgnorePointer(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _moreBelow,
                      builder: (context, more, _) =>
                          more ? RasterizedGradient(gradient: _fade) : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.footer != null) ...[
            const SizedBox(height: 24),
            Focus(canRequestFocus: false, onKeyEvent: _footerKey, child: widget.footer!),
          ],
        ],
      ),
    );
  }
}

/// A panel's bottom button ("Cerrar", "Guardar"), 76 px tall. White only while focused; at rest [primary] is a
/// brighter grey than the others.
class KTvPanelButton extends StatefulWidget {
  const KTvPanelButton({
    super.key,
    required this.label,
    required this.onSelect,
    this.primary = true,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final VoidCallback onSelect;
  final bool primary;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<KTvPanelButton> createState() => _KTvPanelButtonState();
}

class _KTvPanelButtonState extends State<KTvPanelButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      child: Container(
        height: 76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // Solid white is the focus and nothing else: at rest the main action is only a brighter grey.
          color: _focused
              ? const Color(0xFFFFFFFF)
              : (widget.primary ? const Color(0x3DFFFFFF) : const Color(0x1FFFFFFF)),
          borderRadius: const BorderRadius.all(Radius.circular(16)),
        ),
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: _focused ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }
}
