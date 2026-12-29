import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../focus/dpad_navigator.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/key_event_utils.dart';
import '../kinora/anchored_panel.dart';
import '../kinora/motion.dart';
import '../kinora/scroll.dart';
import '../kinora/sheet.dart';
import '../kinora/tv/tv_layout.dart';
import '../kinora/tv/tv_side_panel.dart';
import '../utils/iphone_duo.dart';
import '../utils/platform_detector.dart';

/// Entry in the sheet page stack.
class _OverlaySheetEntry {
  final WidgetBuilder builder;
  final Completer<dynamic> completer;
  final FocusNode? initialFocusNode;

  _OverlaySheetEntry({required this.builder, required this.completer, this.initialFocusNode});
}

/// Provides [OverlaySheetController] to descendants via [of] / [maybeOf].
class _OverlaySheetScope extends InheritedWidget {
  final OverlaySheetController controller;

  const _OverlaySheetScope({required this.controller, required super.child});

  @override
  bool updateShouldNotify(_OverlaySheetScope oldWidget) => controller != oldWidget.controller;
}

/// Controller for the overlay-based bottom sheet system.
///
/// Use [of] or [maybeOf] to access from descendants.
class OverlaySheetController {
  final _OverlaySheetHostState _state;

  OverlaySheetController._(this._state);

  static OverlaySheetController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_OverlaySheetScope>();
    assert(scope != null, 'No OverlaySheetHost found in context');
    return scope!.controller;
  }

  static OverlaySheetController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_OverlaySheetScope>()?.controller;
  }

  /// Number of sheets currently open across all hosts (and [showAdaptive]
  /// modal fallbacks). Sheets render inside their host's subtree, so chrome
  /// mounted above the navigator (the music mini-player) can never sit under
  /// them — such chrome listens here and hides itself while this is nonzero.
  static final ValueNotifier<int> openSheetCount = ValueNotifier<int>(0);

  /// Whether a sheet is currently showing (including while animating closed).
  bool get isOpen => _state._isOpen;

  /// Whether the open sheet is the desktop's anchored panel rather than a bottom sheet.
  bool get isAnchored => _state._anchored;

  /// Show a sheet with [builder] content. Returns a Future that completes
  /// when the sheet is closed (with an optional result).
  ///
  /// [alignment] controls where the sheet appears. Defaults to
  /// [Alignment.bottomCenter]. Use [Alignment.topCenter] to anchor at the top.
  ///
  /// [scrollsUnderInset] (the Kinora phone and tablet sheet only): the pages are not kept above the bottom
  /// inset (the home indicator); their lists scroll under it and pad their own end by it (`KSheetPage`,
  /// `KSheetScrollBody`, `KSheetMenuBody` do), like an iOS sheet. For a sheet whose pages are a header and a
  /// list; a page with a fixed footer or a text field keeps the default.
  Future<T?> show<T>({
    required WidgetBuilder builder,
    BoxConstraints? constraints,
    Color? backgroundColor,
    bool barrierDismissible = true,
    FocusNode? initialFocusNode,
    Alignment alignment = Alignment.bottomCenter,
    bool showDragHandle = false,
    Rect? anchorRect,
    bool anchorEnd = true,
    bool scrollsUnderInset = false,
  }) {
    return _state._show<T>(
      scrollsUnderInset: scrollsUnderInset,
      anchorRect: anchorRect,
      anchorEnd: anchorEnd,
      builder: builder,
      constraints: constraints,
      backgroundColor: backgroundColor,
      barrierDismissible: barrierDismissible,
      initialFocusNode: initialFocusNode,
      alignment: alignment,
      showDragHandle: showDragHandle,
    );
  }

  /// Push a sub-page within the open sheet. Returns a Future that completes
  /// when the pushed page is popped (with an optional result).
  Future<T?> push<T>({required WidgetBuilder builder, FocusNode? initialFocusNode}) {
    return _state._push<T>(builder: builder, initialFocusNode: initialFocusNode);
  }

  /// Lets the page on top take Back / Esc itself ("one level up" inside a page that keeps its own sub-pages)
  /// before the host closes the sheet. Pass null to unregister; [owner] guards against a page that is leaving
  /// clearing the registration of the one arriving.
  void setPageBack(VoidCallback? back, Object owner) {
    if (back == null) {
      if (identical(_state._pageBackOwner, owner)) {
        _state._pageBack = null;
        _state._pageBackOwner = null;
      }
      return;
    }
    _state._pageBack = back;
    _state._pageBackOwner = owner;
  }

  /// Pop the top sub-page, or close the sheet if on the last page.
  void pop([dynamic result]) {
    _state._pop(result);
  }

  /// Force close the sheet, completing all pending completers.
  void close([dynamic result]) {
    _state._close(result);
  }

  /// Re-focus the first focusable descendant within the sheet.
  /// Useful after internal page changes via setState.
  void refocus() {
    _state._autoFocus(clearSelectSuppression: false);
  }

  /// Absolute height ceiling for resizable desktop windows. Without it a 4K
  /// window yields a 1620px sheet, which reads as a wall of list rather than a
  /// sheet.
  static const _windowedMaxHeight = 720.0;

  /// Sizing applied when a caller supplies no explicit constraints: three
  /// quarters of the viewport height everywhere, the capped width on wide
  /// viewports, and the absolute height ceiling on desktop windows only.
  ///
  /// Both caps require `width > 600`. The height ceiling additionally requires
  /// a desktop OS and not TV, because it exists for a window the user can
  /// resize arbitrarily tall: a portrait tablet and a 10-foot UI keep the full
  /// 75%, and so does a desktop window narrower than 601px, which is
  /// phone-shaped and where 75% is the norm.
  static BoxConstraints _defaultSheetConstraints(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isWideViewport = size.width > 600;
    final isDesktopWindow = isWideViewport && PlatformDetector.isDesktopOS() && !PlatformDetector.isTV();
    final maxHeight = size.height * 0.75;
    return BoxConstraints(
      maxWidth: isWideViewport ? 700 : double.infinity,
      maxHeight: isDesktopWindow ? math.min(maxHeight, _windowedMaxHeight) : maxHeight,
    );
  }

  /// Show a sheet using the overlay system if available, otherwise fall back
  /// to [showModalBottomSheet]. Returns the result from the sheet.
  static Future<T?> showAdaptive<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    BoxConstraints? constraints,
    Color? backgroundColor,
    bool barrierDismissible = true,
    bool isScrollControlled = false,
    FocusNode? initialFocusNode,
    Alignment alignment = Alignment.bottomCenter,
    bool showDragHandle = false,
    bool scrollsUnderInset = false,
  }) async {
    final controller = maybeOf(context);
    if (controller != null) {
      return controller.show<T>(
        builder: builder,
        constraints: constraints,
        backgroundColor: backgroundColor,
        barrierDismissible: barrierDismissible,
        initialFocusNode: initialFocusNode,
        alignment: alignment,
        showDragHandle: showDragHandle,
        scrollsUnderInset: scrollsUnderInset,
      );
    }
    // Apply the same default constraints the overlay system uses so sheets
    // shown without an OverlaySheetHost still have sensible sizing on desktop.
    final effectiveConstraints = constraints ?? _defaultSheetConstraints(context);
    openSheetCount.value++;
    try {
      if (kinoraTvLayout(context)) {
        // Kinora TV: the right side panel.
        return await showKTvSidePanel<T>(context, builder: builder, dismissible: barrierDismissible);
      }
      if (PlatformDetector.isMobile(context)) {
        // Phones: the Kinora sheet (spring, glass, grabber, drag to dismiss).
        return await showKSheet<T>(
          context,
          builder: builder,
          constraints: effectiveConstraints,
          isDismissible: barrierDismissible,
          isScrollControlled: isScrollControlled,
          useSafeArea: IphoneDuo.verticalBarEdgeOf(context) != null,
          scrollsUnderInset: scrollsUnderInset,
        );
      }
      return await showModalBottomSheet<T>(
        context: context,
        // The host path insets its sheet by the bottom safe area; mirror that
        // here so the last row clears the home indicator / gesture nav bar.
        builder: (context) => SafeArea(top: false, child: builder(context)),
        constraints: effectiveConstraints,
        // Beside iPhone Duo's vertical bar the hosted sheet ends at the bar
        // (see _buildSheet); the route's safe area does the same here.
        useSafeArea: IphoneDuo.verticalBarEdgeOf(context) != null,
        backgroundColor: backgroundColor ?? Theme.of(context).colorScheme.surface,
        barrierColor: Colors.black54,
        isDismissible: barrierDismissible,
        isScrollControlled: isScrollControlled,
        showDragHandle: showDragHandle,
      );
    } finally {
      openSheetCount.value--;
    }
  }

  /// Push a sub-page using the overlay system if available, otherwise fall
  /// back to [showModalBottomSheet]. Returns the result from the page.
  ///
  /// When a hosted sheet is already open, this pushes a nested page and
  /// retains the root sheet's presentation. When a host is available but
  /// idle, this opens [builder] as its root sheet using the supplied hosted
  /// presentation options. Without a host, the modal fallback is used.
  ///
  /// [isScrollControlled] applies only to the modal fallback; hosted sheets
  /// use their explicit or default constraints.
  static Future<T?> pushAdaptive<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    FocusNode? initialFocusNode,
    BoxConstraints? constraints,
    Color? backgroundColor,
    bool barrierDismissible = true,
    bool isScrollControlled = false,
    bool showDragHandle = false,
    bool scrollsUnderInset = false,
  }) async {
    final controller = maybeOf(context);
    if (controller != null) {
      if (controller.isOpen) {
        return controller.push<T>(builder: builder, initialFocusNode: initialFocusNode);
      }
      return controller.show<T>(
        builder: builder,
        constraints: constraints,
        backgroundColor: backgroundColor,
        barrierDismissible: barrierDismissible,
        initialFocusNode: initialFocusNode,
        showDragHandle: showDragHandle,
        scrollsUnderInset: scrollsUnderInset,
      );
    }
    BackKeyCoordinator.clear();
    return showAdaptive<T>(
      context,
      builder: builder,
      constraints: constraints,
      backgroundColor: backgroundColor,
      barrierDismissible: barrierDismissible,
      isScrollControlled: isScrollControlled,
      showDragHandle: showDragHandle,
      scrollsUnderInset: scrollsUnderInset,
    );
  }

  /// Close the sheet entirely. Uses overlay controller if available,
  /// otherwise pops the route.
  static void closeAdaptive(BuildContext context, [dynamic result]) {
    final controller = maybeOf(context);
    if (controller != null) {
      controller.close(result);
    } else {
      Navigator.pop(context, result);
    }
  }

  /// Pop one level (sub-page or close if last page). Uses overlay controller
  /// if available, otherwise pops the route.
  static void popAdaptive(BuildContext context, [dynamic result]) {
    final controller = maybeOf(context);
    if (controller != null) {
      controller.pop(result);
    } else {
      Navigator.pop(context, result);
    }
  }
}

/// Host widget for the overlay-based bottom sheet system.
///
/// Sheets are rendered as overlays within this widget's Stack instead of as
/// modal routes, eliminating the route-based back-button race condition on
/// Android TV and providing centralized focus management for keyboard/dpad
/// navigation on all platforms.
///
/// ## Back handling
///
/// The host already owns the dpad/key back path (its sheet [FocusScope] closes
/// the sheet on BACK when focus is inside it). For the system/route back path
/// (Android gesture, iOS swipe, predictive back), opt in via [canPop]: the host
/// then renders its own [PopScope] that closes an open sheet instead of popping
/// the screen, so callers don't have to hand-roll it. When [canPop] is null
/// (the default) the host adds no [PopScope] and behaves exactly as before.
class OverlaySheetHost extends StatefulWidget {
  final Widget child;
  final ValueChanged<bool>? onOpenChanged;

  /// Whether the enclosing route may pop when no sheet is open (the screen's own
  /// business rule, mirroring [PopScope.canPop]).
  ///
  /// When non-null the host installs a [PopScope]:
  /// - a system back with a sheet open closes the sheet (never pops the screen);
  /// - otherwise, if `canPop` is true the route pops natively (preserving the
  ///   iOS interactive swipe-back), and if false [onSystemBack] runs instead.
  ///
  /// When null (default) the host installs no [PopScope] — today's behavior.
  final bool? canPop;

  /// Called for a system/route back when no sheet is open and [canPop] is false.
  /// Not called when a sheet is open (the sheet is closed instead) or when
  /// [canPop] allows a native pop. Implementations that also have a dpad key
  /// handler should start with `if (BackKeyCoordinator.consumeIfHandled()) return;`
  /// so the system path dedups against the key path.
  final VoidCallback? onSystemBack;

  const OverlaySheetHost({super.key, required this.child, this.onOpenChanged, this.canPop, this.onSystemBack});

  @override
  State<OverlaySheetHost> createState() => _OverlaySheetHostState();
}

class _OverlaySheetHostState extends State<OverlaySheetHost> with TickerProviderStateMixin {
  late final AnimationController _animationController;
  late final CurvedAnimation _slideCurve;
  late final Animation<double> _barrierAnimation;
  late final OverlaySheetController _controller;

  final List<_OverlaySheetEntry> _pageStack = [];
  final _sheetFocusScopeNode = FocusScopeNode(debugLabel: 'OverlaySheetScope');

  bool _isOpen = false;

  // The desktop's anchored glass panel (see [KAnchoredPanelLayout]): no scrim, a click outside closes it.
  bool _anchored = false;
  Rect? _anchorRect;
  bool _anchorEnd = true;

  /// The window's size when the panel opened: once it changes, the button is somewhere else.
  Size? _anchorWindow;
  VoidCallback? _pageBack;
  Object? _pageBackOwner;
  bool _isClosing = false;
  bool _barrierDismissible = true;
  bool _showDragHandle = false;
  bool _scrollsUnderInset = false;
  BoxConstraints? _constraints;
  Color? _explicitBackgroundColor;
  Alignment _alignment = Alignment.bottomCenter;
  Offset? _lastPointerPosition;
  double? _sheetHorizontalAnchor;

  /// Bumped on every [_show]. Keys the resize animation so a freshly opened
  /// sheet adopts its own height immediately instead of animating down from
  /// the previous sheet's; nested pushes within one sheet still animate.
  ///
  /// Changing the key also remounts the sheet subtree, so a `show` that
  /// replaces a live sheet of the same widget type starts with fresh [State]
  /// rather than reconciling into the outgoing sheet's.
  int _sheetSession = 0;

  // Drag-to-dismiss state. A notifier, not setState: a drag repaints the
  // sheet's transform without rebuilding its pages every frame.
  final ValueNotifier<double> _drag = ValueNotifier<double>(0);
  double get _dragOffset => _drag.value;
  set _dragOffset(double value) => _drag.value = value;
  bool _isDragging = false;

  // Kinora sheets (phones, bottom-anchored): progress 0 hidden → 1 at rest,
  // driven by springs (above 1 while landing with a bounce). See [KSheet].
  late final AnimationController _kProgress;
  bool _kStyle = false;
  double _kCloseVelocity = 0;

  // Kinora TV: every sheet is the 720 px right side panel (see [KTvPanel]).
  bool _tvPanel = false;
  final _sheetKey = GlobalKey();

  // The scrim follows the sheet's spring and its drag.
  late final Listenable _kScrimTicks = Listenable.merge([_kProgress, _drag]);

  @override
  void initState() {
    super.initState();
    _controller = OverlaySheetController._(this);

    _animationController = AnimationController(duration: const Duration(milliseconds: 250), vsync: this);
    _kProgress = AnimationController.unbounded(vsync: this, debugLabel: 'KSheet');

    _slideCurve = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _barrierAnimation = Tween<double>(
      begin: 0,
      end: 0.5,
    ).animate(CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    for (final entry in _pageStack) {
      if (!entry.completer.isCompleted) {
        entry.completer.complete(null);
      }
    }
    // A host torn down mid-sheet (or mid-close animation) never reaches the
    // close completion below — release its slot in the global count here.
    if (_isOpen) OverlaySheetController.openSheetCount.value--;
    _sheetFocusScopeNode.dispose();
    _slideCurve.dispose();
    _animationController.dispose();
    _kProgress.dispose();
    _drag.dispose();
    super.dispose();
  }

  Future<T?> _show<T>({
    required WidgetBuilder builder,
    BoxConstraints? constraints,
    Color? backgroundColor,
    bool barrierDismissible = true,
    FocusNode? initialFocusNode,
    Alignment alignment = Alignment.bottomCenter,
    bool showDragHandle = false,
    Rect? anchorRect,
    bool anchorEnd = true,
    bool scrollsUnderInset = false,
  }) {
    BackKeyCoordinator.clear();
    // If already open, close first (instant)
    final wasOpen = _isOpen;
    if (_isOpen) {
      for (final entry in _pageStack) {
        if (!entry.completer.isCompleted) {
          entry.completer.complete(null);
        }
      }
      _pageStack.clear();
      _isClosing = false;
    }

    final completer = Completer<T?>();
    final entry = _OverlaySheetEntry(builder: builder, completer: completer, initialFocusNode: initialFocusNode);
    final horizontalAnchor = _resolveSheetHorizontalAnchor(alignment);
    // Phones get the Kinora sheet (spring, glass, grabber, drag to dismiss).
    final tvPanel = kinoraTvLayout(context);
    final anchored = anchorRect != null && !tvPanel;
    final kStyle = !tvPanel && !anchored && alignment.y > 0 && PlatformDetector.isMobile(context);

    setState(() {
      _anchored = anchored;
      _anchorRect = anchorRect;
      _anchorEnd = anchorEnd;
      _anchorWindow = null;
      _pageBack = null;
      _pageBackOwner = null;
      _tvPanel = tvPanel;
      _kStyle = kStyle;
      _pageStack.add(entry);
      _sheetSession++;
      _isOpen = true;
      _isClosing = false;
      _barrierDismissible = barrierDismissible;
      _showDragHandle = showDragHandle;
      _scrollsUnderInset = scrollsUnderInset;
      _constraints = constraints;
      _explicitBackgroundColor = backgroundColor;
      _alignment = alignment;
      _sheetHorizontalAnchor = horizontalAnchor;
      _dragOffset = 0;
      _isDragging = false;
    });
    if (!wasOpen) {
      widget.onOpenChanged?.call(true);
      OverlaySheetController.openSheetCount.value++;
    }

    BackKeyUpSuppressor.clearSuppression();
    if (kStyle) {
      _kProgress.value = 0;
      _kProgress.animateWith(KSheet.open(0, reduced: KMotion.reduced(context)));
    } else {
      _animationController.forward(from: 0);
    }
    _autoFocus();

    return completer.future;
  }

  Future<T?> _push<T>({required WidgetBuilder builder, FocusNode? initialFocusNode}) {
    if (!_isOpen || _isClosing) {
      return Future.value(null);
    }

    final completer = Completer<T?>();
    final entry = _OverlaySheetEntry(builder: builder, completer: completer, initialFocusNode: initialFocusNode);

    setState(() {
      _pageStack.add(entry);
    });

    _autoFocus();
    return completer.future;
  }

  void _pop([dynamic result]) {
    if (!_isOpen || _isClosing || _pageStack.isEmpty) return;

    if (_pageStack.length == 1) {
      _close(result);
      return;
    }

    final removed = _pageStack.removeLast();
    if (!removed.completer.isCompleted) {
      removed.completer.complete(result);
    }

    setState(() {});
    _autoFocus();
  }

  void _close([dynamic result]) {
    if (!_isOpen || _isClosing) return;
    _isClosing = true;

    final TickerFuture exit;
    if (_kStyle) {
      _kFoldDrag();
      exit = _kProgress.animateWith(KSheet.close(_kProgress.value, velocity: _kCloseVelocity));
      _kCloseVelocity = 0;
    } else {
      exit = _animationController.reverse();
    }
    // A stopped ticker never completes `then`; cleanup must run however the exit ends.
    exit.whenCompleteOrCancel(() {
      if (!mounted || !_isClosing) return;
      setState(() {
        for (final entry in _pageStack) {
          if (!entry.completer.isCompleted) {
            entry.completer.complete(result);
          }
        }
        _pageStack.clear();
        _isOpen = false;
        _isClosing = false;
        _dragOffset = 0;
        _isDragging = false;
        _sheetHorizontalAnchor = null;
        _anchored = false;
        _pageBack = null;
        _pageBackOwner = null;
      });
      widget.onOpenChanged?.call(false);
      OverlaySheetController.openSheetCount.value--;
    });
  }

  void _rememberPointerPosition(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    _lastPointerPosition = event.localPosition;
  }

  double? _resolveSheetHorizontalAnchor(Alignment alignment) {
    if (!PlatformDetector.isDesktopOS() || PlatformDetector.isTV()) return null;
    if (InputModeTracker.isKeyboardMode(context, listen: false)) return null;
    if (alignment.x != 0 || alignment.y <= 0) return null;
    return _lastPointerPosition?.dx;
  }

  void _autoFocus({bool clearSelectSuppression = true}) {
    // The TV panel is D-pad only: focus always moves in.
    final focusDescendant = _tvPanel || InputModeTracker.isKeyboardMode(context, listen: false);

    // First post-frame: the FocusScope is now built and the node is attached.
    // Always grab scope focus so key events (especially back) are trapped, even
    // when a pointer opened the sheet. In keyboard mode, a second post-frame
    // callback focuses the first descendant for dpad navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isOpen) return;
      _sheetFocusScopeNode.requestFocus();
      if (!focusDescendant) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isOpen) return;
        // If the current top entry has an initialFocusNode that is attached,
        // focus that instead of the first descendant.
        final topEntry = _pageStack.isNotEmpty ? _pageStack.last : null;
        final initialNode = topEntry?.initialFocusNode;
        if (initialNode != null && initialNode.context != null) {
          initialNode.requestFocus();
        } else if (!_tvPanel || _sheetFocusScopeNode.focusedChild == null) {
          // A TV page that marked its chosen row with `autofocus` keeps it.
          _focusFirstDescendant();
        }

        // Clear stale select suppression from the press that opened this sheet,
        // but only if no select key is currently held down. This handles:
        // - Short press: key already released → clear flag (prevents first
        //   select inside the sheet from being eaten).
        // - Long press: key still held → keep flag so KeyRepeat/KeyUp events
        //   from the long press are correctly suppressed.
        if (clearSelectSuppression && !HardwareKeyboard.instance.logicalKeysPressed.any((k) => k.isSelectKey)) {
          SelectKeyUpSuppressor.clearSuppression();
        }
      });
    });
  }

  void _focusFirstDescendant() {
    final descendants = _sheetFocusScopeNode.traversalDescendants.toList();
    if (descendants.isNotEmpty) {
      descendants.first.requestFocus();
    } else {
      _sheetFocusScopeNode.requestFocus();
    }
  }

  void _handleBack() {
    final pageBack = _pageBack;
    if (pageBack != null) {
      pageBack();
      return;
    }
    if (_pageStack.length > 1) {
      _pop();
    } else {
      _close();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    // Suppress stale select key-ups
    if (SelectKeyUpSuppressor.consumeIfSuppressed(event)) {
      return KeyEventResult.handled;
    }

    // Suppress stale back key-ups
    if (BackKeyUpSuppressor.consumeIfSuppressed(event)) {
      return KeyEventResult.handled;
    }

    // Back key: pop sub-page or close sheet
    if (event.logicalKey.isBackKey) {
      if (PlatformDetector.isTV() && event is KeyDownEvent) {
        BackKeyCoordinator.markHandled();
      }
      return handleBackKeyAction(event, _handleBack);
    }

    // The anchored panel opened by mouse holds focus on its scope: the first arrow press enters the rows.
    if (_anchored && event is! KeyUpEvent && _sheetFocusScopeNode.focusedChild == null) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _sheetFocusScopeNode.nextFocus();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _sheetFocusScopeNode.previousFocus();
        return KeyEventResult.handled;
      }
    }

    // Let all other keys pass through. Directional keys need to reach
    // Flutter's DirectionalFocusAction for dpad/arrow navigation, and
    // select/enter keys need to reach ActivateAction for item taps.
    // The FocusScope traps traversal within the sheet; the screen-level
    // Focus catches any leaked nav keys.
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Widget content = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _rememberPointerPosition,
      onPointerHover: _rememberPointerPosition,
      child: Stack(
        children: [
          // Its own layer: the scrim above changes colour on every frame of
          // a sheet's spring or drag, and would otherwise have the whole
          // screen behind it painted again each time.
          RepaintBoundary(child: widget.child),
          // Barrier + sheet only when open
          if (_isOpen) ...[
            Positioned.fill(
              // The barrier swallows every pointer event behind it, so the
              // screen underneath must leave the semantics tree too. Without
              // this, assistive tech (and UI automation) still reads rows that
              // cannot be activated — including through the ~250ms close, where
              // a tap on a "visible" row lands on the barrier instead. Flutter's
              // own ModalBarrier blocks semantics for the same reason.
              child: BlockSemantics(
                child: _anchored
                    // No dimming: the video stays as it is; a click (or right click) outside closes the panel and
                    // goes no further, so it never reaches the player's own tap (pause).
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _barrierDismissible ? () => _close() : null,
                        onSecondaryTap: _barrierDismissible ? () => _close() : null,
                        child: const SizedBox.expand(),
                      )
                    : _kStyle
                    // Kinora: the scrim follows the sheet, drag included.
                    ? GestureDetector(
                        onTap: _barrierDismissible ? () => _close() : null,
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _kScrimTicks,
                            builder: (context, child) {
                              final progress = _kProgress.value - _kDisplayedDrag / _getSheetHeight();
                              return ColoredBox(color: KSheet.scrim(progress));
                            },
                          ),
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _barrierAnimation,
                        builder: (context, child) {
                          return GestureDetector(
                            onTap: _barrierDismissible ? () => _close() : null,
                            child: ColoredBox(color: Colors.black.withValues(alpha: _barrierAnimation.value)),
                          );
                        },
                      ),
              ),
            ),
            _avoidDisplayFeatures(context, _buildSheet(context)),
          ],
        ],
      ),
    );

    // When a screen opts in via [canPop], the host owns the system/route back
    // path so callers don't hand-roll it: a back with a sheet open closes the
    // sheet (sub-page aware, matching the dpad path) instead of popping the
    // screen; otherwise the route pops natively (canPop true) or [onSystemBack]
    // runs (canPop false). `!_isClosing` lets a press during the ~250ms close
    // animation fall through instead of being swallowed.
    final canPop = widget.canPop;
    if (canPop != null) {
      content = PopScope(
        canPop: canPop && !_isOpen,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (_isOpen && !_isClosing) {
            // Only TV routes one Back through both the focused key path and
            // the platform pop, so only TV needs to dedup them. Touch
            // platforms never deliver Back to [_handleKeyEvent], so consulting
            // the global marker here could only ever consume some unrelated
            // widget's mark and swallow the one signal that closes the sheet.
            // The marker is global and one-shot, so anything left set by
            // another handler would strand the sheet open with no way out.
            if (PlatformDetector.isTV() && BackKeyCoordinator.consumeIfHandled()) return;
            _handleBack();
            return;
          }
          widget.onSystemBack?.call();
        },
        child: content,
      );
    }

    return _OverlaySheetScope(controller: _controller, child: content);
  }

  /// Moves the sheet between hidden and at rest.
  ///
  /// Kinora sheets are spring-driven in units of their own height, measured
  /// in the frame's own layout ([KSheetSlide]); with reduced motion they
  /// fade. Other sheets slide by the screen height on a curve.
  Widget _slide({required bool kStyle, required bool reduced, required double offScreen, required Widget child}) {
    if (kStyle && !reduced) return KSheetSlide(progress: _kProgress, child: child);
    return AnimatedBuilder(
      animation: kStyle ? _kProgress : _slideCurve,
      builder: (context, child) {
        if (kStyle) return Opacity(opacity: _kProgress.value.clamp(0.0, 1.0), child: child);
        // A pixel transform instead of FractionalTranslation so mouse-tracker
        // hit testing never depends on the sheet child's just-invalidated
        // layout.
        return Transform.translate(offset: Offset(0, offScreen * (1 - _slideCurve.value)), child: child);
      },
      child: child,
    );
  }

  double _getSheetHeight() => _sheetHeightOrNull() ?? 300;

  double? _sheetHeightOrNull() {
    final renderBox = _sheetKey.currentContext?.findRenderObject();
    if (renderBox is! RenderBox || !renderBox.hasSize || renderBox.size.height <= 0) return null;
    return renderBox.size.height;
  }

  /// Minimum drag distance that dismisses a sheet, regardless of how short the
  /// sheet is. Content-sized sheets can be ~150px tall, where a bare 25% of the
  /// height is barely more than touch slop, so a slow nudge while scrolling or
  /// reaching would close them. Fast flicks are already handled by the velocity
  /// check in [_checkDismiss].
  static const _minDismissDrag = 96.0;

  /// Ceiling on that floor, as a fraction of the sheet. A one-row menu can be
  /// shorter than [_minDismissDrag], and an unclamped floor would mean the only
  /// way to dismiss it by distance is to drag it clean off the screen.
  static const _maxDismissDragFraction = 0.6;

  void _checkDismiss(double velocity) {
    // The exit animation owns the sheet now; a spring-back would strand it open.
    if (_isClosing) return;
    final sheetHeight = _getSheetHeight();
    final threshold = math.min(math.max(sheetHeight * 0.25, _minDismissDrag), sheetHeight * _maxDismissDragFraction);
    if (_dragOffset > threshold || velocity > 500) {
      if (_kStyle) _kCloseVelocity = -velocity / sheetHeight;
      _close();
    } else if (_kStyle) {
      // Spring back from wherever the finger left it, keeping its speed.
      _kFoldDrag();
      _kProgress.animateWith(
        KSheet.open(_kProgress.value, velocity: -velocity / sheetHeight, reduced: KMotion.reduced(context)),
      );
    } else {
      _dragOffset = 0;
    }
  }

  /// Displayed drag for Kinora sheets: down follows the finger, up rubber-bands.
  double get _kDisplayedDrag => _dragOffset >= 0 ? _dragOffset : -KSheet.rubberBand(-_dragOffset);

  /// Moves the current drag into [_kProgress] so a spring can take over from
  /// exactly where the sheet is.
  void _kFoldDrag() {
    final displayed = _kDisplayedDrag;
    if (displayed == 0) return;
    _kProgress.stop();
    _kProgress.value -= displayed / _getSheetHeight();
    _dragOffset = 0;
  }

  /// Builds every page in the stack, showing only the top one.
  ///
  /// A pushed page covers the pages below it without replacing them: they stay
  /// mounted (offstage, with tickers and focus off) so their [State] survives,
  /// and a caller awaiting [OverlaySheetController.push] can still act on its
  /// own context when the nested page returns. An offstage page lays out at the
  /// smallest size, so the sheet keeps sizing to the top page alone.
  Widget _buildPageStack() {
    final top = _pageStack.last;
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        for (final entry in _pageStack)
          KeyedSubtree(
            key: ObjectKey(entry),
            child: Offstage(
              offstage: !identical(entry, top),
              child: TickerMode(
                enabled: identical(entry, top),
                child: ExcludeFocus(
                  excluding: !identical(entry, top),
                  child: Builder(builder: entry.builder),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// This host's top-left in the coordinate space of [MediaQueryData.displayFeatures]
  /// (the view), as of the last layout.
  Offset _hostOrigin() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return Offset.zero;
    return box.localToGlobal(Offset.zero);
  }

  /// Keeps the sheet off a fold or hinge (iPhone Duo held like a book, Android
  /// foldables), as Flutter's dialogs and modal sheets do through
  /// [DisplayFeatureSubScreen]: the sheet lays out in the sub-screen nearest
  /// its anchored edge on the leading side. The barrier, focus scope and back
  /// handling stay host-wide.
  Widget _avoidDisplayFeatures(BuildContext context, Widget sheet) {
    // Read the display features alone: the host otherwise depends only on the
    // size, and the whole MediaQuery would rebuild it (and the open sheet) on
    // every inset change, such as each frame of the keyboard animation.
    final avoid = DisplayFeatureSubScreen.avoidBounds(
      MediaQueryData(displayFeatures: MediaQuery.displayFeaturesOf(context)),
    ).toList();
    if (avoid.isEmpty) return sheet;

    // Display features are in view coordinates; hosts are usually full-screen
    // but not always. The origin comes from the previous layout, so re-check
    // it once this frame has laid out (rotation, a bar changing sides).
    final origin = _hostOrigin();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOpen && _hostOrigin() != origin) setState(() {});
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = Offset.zero & constraints.biggest;
        final features = [
          for (final feature in avoid)
            if (feature.shift(-origin).overlaps(bounds)) feature.shift(-origin),
        ];
        if (features.isEmpty) return sheet;

        final isRtl = Directionality.of(context) == TextDirection.rtl;
        final anchor = Offset(isRtl ? bounds.right : bounds.left, _alignment.y < 0 ? bounds.top : bounds.bottom);
        double distance(Rect rect) {
          final dx = math.max(0.0, math.max(rect.left - anchor.dx, anchor.dx - rect.right));
          final dy = math.max(0.0, math.max(rect.top - anchor.dy, anchor.dy - rect.bottom));
          return dx * dx + dy * dy;
        }

        final area = DisplayFeatureSubScreen.subScreensInBounds(bounds, features)
            .map((rect) => rect.intersect(bounds))
            .where((rect) => !rect.isEmpty)
            .fold<Rect?>(null, (best, rect) {
              return best == null || distance(rect) < distance(best) ? rect : best;
            });
        if (area == null || area == bounds) return sheet;

        // Insets only apply on the sides where the area meets the view edge.
        final media = MediaQuery.of(context);
        final inView = area.shift(origin).intersect(Offset.zero & media.size);
        return Padding(
          padding: EdgeInsets.fromLTRB(area.left, area.top, bounds.right - area.right, bounds.bottom - area.bottom),
          child: inView.isEmpty ? sheet : MediaQuery(data: media.removeDisplayFeatures(inView), child: sheet),
        );
      },
    );
  }

  /// The sheet as the TV's right side panel: slides in with a transform on
  /// the host's 250 ms controller, the host's own scrim behind it, focus
  /// trapped in the host's scope and Back closing it (see [_handleKeyEvent]).
  Widget _buildTvPanel(Widget content) {
    return FocusScope(
      node: _sheetFocusScopeNode,
      onKeyEvent: _handleKeyEvent,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleKeyEvent,
        child: KTvSidePanelLayer(
          progress: _animationController,
          drawScrim: false,
          child: SizedBox.expand(child: content),
        ),
      ),
    );
  }

  /// The desktop panel: grey glass above the button that opened it, fading and scaling in from the button's side.
  Widget _buildAnchoredPanel(Widget pages) {
    final layout = KAnchoredPanelLayout(anchor: _anchorRect!.shift(-_hostOrigin()), alignEnd: _anchorEnd);
    final window = MediaQuery.sizeOf(context);
    _anchorWindow ??= window;
    if (_anchorWindow != window) {
      _anchorWindow = window;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _anchored && _isOpen && !_isClosing) _close();
      });
    }
    final origin = layout.origin(window);
    final curve = _slideCurve;
    return FocusScope(
      node: _sheetFocusScopeNode,
      onKeyEvent: _handleKeyEvent,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleKeyEvent,
        child: CustomSingleChildLayout(
          delegate: KAnchoredPanelDelegate(layout),
          child: FadeTransition(
            opacity: curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(curve),
              alignment: origin,
              // Opaque to pointers: a click on the panel's own gaps must not reach the barrier behind it.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: KAnchoredPanelSurface(child: pages),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width > 600;
    final isTop = _alignment.y < 0;
    final isTV = PlatformDetector.isTV();
    // Kinora sheets always get the grabber and drag-to-dismiss.
    final kStyle = _kStyle && !isTop;
    final showHandle = (_showDragHandle || kStyle) && !isTV && !isTop;

    final effectiveConstraints = _constraints ?? OverlaySheetController._defaultSheetConstraints(context);
    // A sheet that spans the viewport keeps its surface (and drag handle)
    // full-bleed and pads only its pages by the side insets, like the modal
    // fallback, rather than leaving the inset as an uncovered strip beside it.
    // A capped or edge-padded sheet floats and clears the insets instead, and
    // so does one beside iPhone Duo's vertical bar: the bar is chrome that
    // content runs up to (status items, and the tab rail in the main shell),
    // so a full-bleed surface would cover it with an empty block. Off iPhone
    // Duo the bar check reads no MediaQuery inset.
    final spansWidth =
        !isDesktop && effectiveConstraints.maxWidth >= size.width && IphoneDuo.verticalBarEdgeOf(context) == null;

    // Slide direction depends on alignment: bottom sheets slide up, top sheets slide down.
    // Use a pixel transform instead of FractionalTranslation so mouse-tracker
    // hit testing never depends on the sheet child's just-invalidated layout.
    final slideDirection = isTop ? -1.0 : 1.0;
    final slideDistance = size.height;
    final borderRadius = isTop
        ? const BorderRadius.vertical(bottom: Radius.circular(16))
        : const BorderRadius.vertical(top: Radius.circular(16));

    final colorScheme = Theme.of(context).colorScheme;

    Widget content = _pageStack.isNotEmpty ? _buildPageStack() : const SizedBox.shrink();
    // Keep sheet scrollables from attaching to the route's primary controller.
    content = PrimaryScrollController.none(child: content);
    // The surface clears the inset on its anchored edge (the SafeArea below).
    // The opposite edge lies inside the screen, so its inset (a status bar
    // above a bottom sheet) must not reach the pages either: a list without
    // explicit padding would pad itself by it. Flutter's modal bottom sheet
    // removes it the same way. The Builder keeps the MediaQuery dependency
    // off the host.
    final pages = content;
    content = Builder(
      builder: (context) =>
          MediaQuery.removePadding(context: context, removeTop: !isTop, removeBottom: isTop, child: pages),
    );
    if (_tvPanel) return _buildTvPanel(content);
    if (_anchored) return _buildAnchoredPanel(content);
    if (spansWidth) content = SafeArea(top: false, bottom: false, child: content);

    // A pull down at the top of a list in the sheet drags the sheet, and a
    // list that fits does not scroll at all: see [KSheetScrollPhysics].
    if (kStyle) content = ScrollConfiguration(behavior: const KinoraSheetScrollBehavior(), child: content);

    // Wrap content in NotificationListener for scroll-aware drag-to-dismiss
    if (showHandle) {
      content = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is OverscrollNotification) {
            // Android (ClampingScrollPhysics): overscroll fires reliably.
            // Kinora sheets stop their lists at the top the same way
            // ([KSheetScrollPhysics]); there only the finger moves the sheet,
            // not a fling that runs into the top of the list.
            if (notification.overscroll < 0 && (!kStyle || notification.dragDetails != null)) {
              _dragOffset += -notification.overscroll;
              return true;
            }
          } else if (notification is ScrollUpdateNotification) {
            // iOS (BouncingScrollPhysics): pixels go negative when bouncing past top
            if (notification.metrics.pixels < 0) {
              _dragOffset = -notification.metrics.pixels;
              return true;
            }
            // If user scrolled back down from overscroll, reset drag offset
            if (_dragOffset > 0 && notification.metrics.pixels >= 0) {
              _dragOffset = 0;
            }
          } else if (notification is ScrollEndNotification) {
            if (_dragOffset > 0) {
              _checkDismiss(0);
              return true;
            }
          }
          return false;
        },
        child: content,
      );
    }

    // Build the sheet content column (handle + content)
    Widget sheetContent;
    if (showHandle && !kStyle) {
      sheetContent = Column(
        mainAxisSize: .min,
        children: [
          // M3 drag handle: 32x4, rounded, with 12dp top / 4dp bottom margin
          Container(
            width: 32,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 4),
            decoration: BoxDecoration(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: const BorderRadius.all(Radius.circular(2)),
            ),
          ),
          Flexible(child: content),
        ],
      );
    } else {
      sheetContent = content;
    }

    // A Kinora bottom sheet that opted in leaves the bottom inset to its lists: they scroll under it and pad
    // their own end ([KSheetPage] & co read the inset from the MediaQuery, which only stays set here).
    final underInset = kStyle && _scrollsUnderInset;
    final sheetBody = SafeArea(
      top: isTop,
      bottom: !isTop && !underInset,
      left: false,
      right: false,
      // Content is sized by the sheet body, so pushing a nested
      // page or resolving async content changes the sheet's
      // height. Ease the box between those heights instead of
      // snapping. The child is laid out at its final size and
      // pinned to the anchored edge throughout, so it is revealed
      // rather than stretched.
      child: AnimatedSize(
        key: ValueKey(_sheetSession),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: isTop ? Alignment.topCenter : Alignment.bottomCenter,
        child: ConstrainedBox(constraints: effectiveConstraints, child: sheetContent),
      ),
    );

    Widget sheet = FocusScope(
      node: _sheetFocusScopeNode,
      onKeyEvent: _handleKeyEvent,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleKeyEvent,
        child: CustomSingleChildLayout(
          delegate: _OverlaySheetLayoutDelegate(
            alignment: _alignment,
            horizontalAnchor: _sheetHorizontalAnchor,
            edgePadding: isDesktop ? _OverlaySheetLayoutDelegate.desktopEdgePadding : 0,
          ),
          child: _slide(
            kStyle: kStyle,
            reduced: kStyle && KMotion.reduced(context),
            offScreen: slideDirection * slideDistance,
            child: ValueListenableBuilder<double>(
              valueListenable: _drag,
              builder: (context, drag, child) => Transform.translate(
                offset: Offset(0, kStyle ? _kDisplayedDrag : drag.clamp(0, double.infinity)),
                child: child,
              ),
              child: SafeArea(
                left: !spansWidth,
                right: !spansWidth,
                top: false,
                bottom: false,
                child: kStyle
                    // Its own layer: the spring and the drag only move it.
                    ? RepaintBoundary(
                        key: _sheetKey,
                        child: KSheetSurface(child: sheetBody),
                      )
                    : Material(
                        key: _sheetKey,
                        color: _explicitBackgroundColor ?? colorScheme.surface,
                        borderRadius: borderRadius,
                        clipBehavior: Clip.antiAlias,
                        child: sheetBody,
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    // Swipe-down-to-dismiss on non-scrollable areas (skip on TV and top-aligned)
    if (showHandle) {
      sheet = RawGestureDetector(
        gestures: <Type, GestureRecognizerFactory>{
          VerticalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
            () => VerticalDragGestureRecognizer()..onlyAcceptDragOnThreshold = true,
            (instance) {
              instance
                ..onStart = (_) {
                  if (_isClosing) return;
                  _isDragging = true;
                  if (_kStyle) _kFoldDrag();
                  _kProgress.stop();
                  _dragOffset = 0;
                }
                ..onUpdate = (details) {
                  if (!_isDragging) return;
                  _dragOffset += details.delta.dy;
                }
                ..onEnd = (details) {
                  if (!_isDragging) return;
                  _isDragging = false;
                  _checkDismiss(details.primaryVelocity ?? 0);
                };
            },
          ),
        },
        child: sheet,
      );
    }

    return sheet;
  }
}

class _OverlaySheetLayoutDelegate extends SingleChildLayoutDelegate {
  static const desktopEdgePadding = 16.0;

  final Alignment alignment;
  final double? horizontalAnchor;
  final double edgePadding;

  const _OverlaySheetLayoutDelegate({
    required this.alignment,
    required this.horizontalAnchor,
    required this.edgePadding,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final maxWidth = size.width > edgePadding * 2 ? size.width - edgePadding * 2 : size.width;
    return BoxConstraints.loose(Size(maxWidth, size.height));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final hasHorizontalPadding = edgePadding > 0 && size.width > childSize.width + edgePadding * 2;
    final minLeft = hasHorizontalPadding ? edgePadding : 0.0;
    final maxLeft = hasHorizontalPadding ? size.width - childSize.width - edgePadding : minLeft;
    final left = horizontalAnchor == null
        ? minLeft + (maxLeft - minLeft) * (alignment.x + 1) / 2
        : (horizontalAnchor! - childSize.width / 2).clamp(minLeft, maxLeft).toDouble();

    final maxTop = size.height > childSize.height ? size.height - childSize.height : 0.0;
    final top = maxTop * (alignment.y + 1) / 2;

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_OverlaySheetLayoutDelegate oldDelegate) {
    return alignment != oldDelegate.alignment ||
        horizontalAnchor != oldDelegate.horizontalAnchor ||
        edgePadding != oldDelegate.edgePadding;
  }
}
