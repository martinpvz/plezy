import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../utils/route_lookup.dart';
import '../motion.dart';
import '../motion/bitmap_scale.dart';
import 'tv_tokens.dart';

/// Something the D-pad can land on in a vertical stack of rows (the hero, a
/// row of cards).
abstract interface class KTvFocusTarget {
  /// Built right now (a lazily built row far off screen is not).
  bool get mounted;

  /// Built and holding something focusable (a mounted row without cards is
  /// skipped over).
  bool get canFocus;

  /// Moves focus in; false when there was nothing to focus.
  bool requestFocus();
}

/// The focus nodes of one horizontal row of [KTvFocusable]s, and what the row
/// remembers: the card focus last rested on, so coming back to the row from
/// above or below lands where the user left it.
///
/// Owned by whoever builds the rows (the Home state), not by the row widget:
/// a row the sliver unbuilt and built again keeps its nodes and its memory.
class KTvRowFocus implements KTvFocusTarget {
  KTvRowFocus({this.debugLabel = 'row'});

  final String debugLabel;
  final Map<int, FocusNode> _nodes = {};
  int _hosts = 0;

  int _count = 0;
  bool _pruneScheduled = false;
  int _stepToken = 0;

  /// The row's horizontal scroll controller (give it to the row's list): lets
  /// [step] bring a card that is not built yet into the cache.
  final ScrollController scroll = ScrollController();

  /// Approximate width of one slot (card + gap), for [step]'s scroll nudge.
  double slot = KTv.wideCardW + KTv.cardGap;

  /// How many cards the row holds; set by the row as it builds. Nodes of cards
  /// past the end are disposed once nothing uses them any more.
  int get count => _count;
  set count(int value) {
    final shrank = value < _count;
    _count = value;
    if (shrank || _nodes.length > value) _schedulePrune();
  }

  void _schedulePrune() {
    if (_pruneScheduled) return;
    _pruneScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _pruneScheduled = false;
        prune();
      })
      ..scheduleFrame();
  }

  /// Disposes the nodes of cards no longer in the row (and not on screen).
  void prune() {
    final gone = [
      for (final e in _nodes.entries)
        if (e.key >= _count && e.value.parent == null) e.key,
    ];
    for (final key in gone) {
      _nodes.remove(key)?.dispose();
    }
    if (last >= _count) last = _count == 0 ? 0 : _count - 1;
  }

  /// Number of focus nodes held (tests).
  @visibleForTesting
  int get nodeCount => _nodes.length;

  /// The card focus rested on last.
  int last = 0;

  /// The node of card [index], created on first use.
  FocusNode nodeAt(int index) => _nodes.putIfAbsent(index, () => FocusNode(debugLabel: '$debugLabel[$index]'));

  /// Whether a card of the row has focus right now.
  bool get hasFocus => _nodes.values.any((node) => node.hasFocus);

  @override
  bool get mounted => _hosts > 0;

  @override
  bool get canFocus => mounted && count > 0;

  /// Focus the card [index] if it is built.
  bool focusAt(int index) {
    final node = _nodes[index];
    if (node == null || node.context == null || !node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  @override
  bool requestFocus() => focusAt(count == 0 ? 0 : last.clamp(0, count - 1)) || focusAt(0);

  /// D-pad Left / Right from card [from]. Always true: a row's ends trap the
  /// key (there is no side panel to leave through on a TV).
  bool step(int from, int delta) {
    final to = from + delta;
    if (to < 0 || to >= count) return true;
    final token = ++_stepToken;
    if (focusAt(to)) return true;
    _reach(to, delta, token, 0);
    return true;
  }

  // The card is not built yet (a fast held key outran the lazy list): scroll
  // toward it and focus it once it is there.
  void _reach(int to, int delta, int token, int tries) {
    if (token != _stepToken || _hosts <= 0) return;
    if (tries >= 12 || !scroll.hasClients) return;
    final position = scroll.position;
    final target = (position.pixels + delta * slot * 2).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target != position.pixels) scroll.jumpTo(target);
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (token != _stepToken) return;
        if (!focusAt(to)) _reach(to, delta, token, tries + 1);
      })
      ..scheduleFrame();
  }

  void attach() => _hosts++;

  void detach() => _hosts--;

  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
    scroll.dispose();
  }
}

/// Up / Down between the targets of a page, in page order.
///
/// A target that is not built yet (the page is a lazily built sliver list) is
/// scrolled to with [nudge] and tried again on the next frames, so the D-pad
/// never dead-ends on a row that merely is not there yet.
class KTvNav {
  /// The page's targets, top to bottom. Replaced by the page on every build.
  List<KTvFocusTarget> targets = const [];

  /// Up from the first target (null: nothing above).
  VoidCallback? onTopBoundary;

  /// The row that has the D-pad, null while it is in none (the hero, the top bar): the titles of the other rows step
  /// back ([KTvRowTitleDim]). Set by the rows themselves.
  final ValueNotifier<KTvRowFocus?> activeRow = ValueNotifier<KTvRowFocus?>(null);

  /// Scrolls the page a step toward [dir] (+1 down, -1 up) so a lazily built
  /// row gets built.
  void Function(int dir)? nudge;

  /// Moves focus from [from] to the next focusable target in [up]'s direction.
  void move(KTvFocusTarget from, {required bool up}) => _move(targets.indexOf(from), up ? -1 : 1, 0);

  void _move(int index, int dir, int tries) {
    if (index < 0) return;
    for (var j = index + dir; j >= 0 && j < targets.length; j += dir) {
      final target = targets[j];
      if (!target.mounted) {
        if (tries >= 8 || nudge == null) return;
        nudge!(dir);
        SchedulerBinding.instance
          ..addPostFrameCallback((_) => _move(index, dir, tries + 1))
          ..scheduleFrame();
        return;
      }
      if (target.canFocus && target.requestFocus()) return;
    }
    if (dir < 0) onTopBoundary?.call();
  }
}

/// What a card of a row reaches through [KTvRowScope].
class KTvRowScope extends InheritedWidget {
  const KTvRowScope({super.key, required this.focus, required this.nav, required this.reveal, required super.child});

  final KTvRowFocus focus;
  final KTvNav nav;

  /// Brings the whole row into view (a vertical scroll of the page).
  final VoidCallback reveal;

  static KTvRowScope? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<KTvRowScope>();

  @override
  bool updateShouldNotify(KTvRowScope oldWidget) =>
      focus != oldWidget.focus || nav != oldWidget.nav || reveal != oldWidget.reveal;
}

/// Whether the D-pad is being held: set by [KTvFocusable] when it sees a
/// [KeyRepeatEvent] of a direction, so the focus that moves because of it
/// scrolls and scales fast (the cursor flies along the row instead of chaining
/// full animations per card). A single press never sets it.
abstract final class KTvKeyRepeat {
  static const Duration window = Duration(milliseconds: 160);
  static const Duration fastScroll = Duration(milliseconds: 90);
  static const Duration fastFocus = Duration(milliseconds: 80);
  static int _lastMs = -1000000;
  static int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  static void note() => _lastMs = clock();
  static void reset() => _lastMs = -1000000;

  /// True while a direction key is repeating (or just was).
  static bool get active => clock() - _lastMs < window.inMilliseconds;

  /// [normal], or the short one while the key is held.
  static Duration pick(Duration normal, Duration fast) => active ? fast : normal;

  /// The curve that goes with [pick]: a long soft tail for one press, a plain ease while the key is held.
  static Curve get curve => active ? Curves.easeOutCubic : KTv.settle;
}

/// Scales [child] about its centre to [scale], animated like AnimatedScale,
/// but the child is a cached layer: the whole body (card, ring, shadow) is
/// behind a [RepaintBoundary], so a frame of the animation only transforms it
/// (the 40 px shadow blur and the clip are not recorded again per frame).
/// While the scale moves it is drawn as a bitmap ([KBitmapScale], the same
/// trick as the presses); at rest it is a plain transform, so the focused
/// card's text and ring stay sharp.
///
/// [KTvFocusable] has it inside; use it directly only for something that is drawn focused without owning the focus
/// (the hero's buttons).
class KTvFocusScale extends StatefulWidget {
  const KTvFocusScale({super.key, required this.scale, required this.duration, this.presses = 0, required this.child});

  final double scale;
  final Duration duration;

  /// Counts the times OK was pressed; each new one sinks the child for a moment.
  final int presses;
  final Widget child;

  @override
  State<KTvFocusScale> createState() => _KTvFocusScaleState();
}

class _KTvFocusScaleState extends State<KTvFocusScale> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)
    ..addStatusListener(_onStatus);

  /// Created by the first press: most cards never get one.
  AnimationController? _press;

  // One curve for the controller's life: a CurvedAnimation per focus change
  // would leave a status listener on [_c] each time.
  late final CurvedAnimation _curve = CurvedAnimation(parent: _c, curve: KTv.settle);
  late Animation<double> _a = _tween(widget.scale, widget.scale);

  Animation<double> _tween(double a, double b) => Tween<double>(begin: a, end: b).animate(_curve);

  void _onStatus(AnimationStatus _) {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(KTvFocusScale old) {
    super.didUpdateWidget(old);
    if (widget.presses > old.presses && old.scale == widget.scale && widget.duration > Duration.zero) {
      (_press ??= AnimationController(
        vsync: this,
        duration: KTv.pressDuration,
      )..addStatusListener(_onStatus)).forward(from: 0);
    }
    if (old.scale == widget.scale) return;
    final from = _c.isAnimating ? _a.value : old.scale;
    _a = _tween(from, widget.scale);
    _c.duration = widget.duration;
    // A held key passes by in a few frames: there is no room for a tail.
    _curve.curve = widget.duration <= KTvKeyRepeat.fastFocus ? Curves.easeOut : KTv.settle;
    if (widget.duration == Duration.zero) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    _press?.dispose();
    super.dispose();
  }

  /// How far the press has sunk the child: down in the first third, back up in the rest.
  double get _sink {
    final press = _press;
    if (press == null || !press.isAnimating) return 1;
    final t = press.value;
    final depth = t < 1 / 3 ? Curves.easeOut.transform(t * 3) : 1 - Curves.easeOutCubic.transform((t - 1 / 3) * 1.5);
    return 1 - KTv.pressDepth * depth;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _press == null ? _a : Listenable.merge([_a, _press]),
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        final moving = _c.isAnimating;
        final animating = moving || (_press?.isAnimating ?? false);
        return KBitmapScale(scale: (moving ? _a.value : widget.scale) * _sink, bitmap: animating, child: child);
      },
    );
  }
}

/// A row of a TV page: registers [focus] as mounted while it is built and
/// scrolls the page so the row sits under the top bar when a card in it gains
/// focus.
class KTvRowHost extends StatefulWidget {
  const KTvRowHost({
    super.key,
    required this.focus,
    required this.nav,
    required this.child,
    this.scrollTop = KTv.rowScrollTop,
  });

  final KTvRowFocus focus;
  final KTvNav nav;
  final Widget child;

  /// Where the row starts, from the top of the screen, once it is scrolled
  /// into view ([KTv.rowScrollTop]: just under the bar). The Home's rows sit
  /// lower, under the info header of the focused title.
  final double scrollTop;

  @override
  State<KTvRowHost> createState() => _KTvRowHostState();
}

class _KTvRowHostState extends State<KTvRowHost> {
  @override
  void initState() {
    super.initState();
    widget.focus.attach();
  }

  @override
  void didUpdateWidget(KTvRowHost old) {
    super.didUpdateWidget(old);
    if (!identical(old.focus, widget.focus)) {
      old.focus.detach();
      widget.focus.attach();
      _release(old);
    }
  }

  @override
  void dispose() {
    widget.focus.detach();
    _release(widget);
    super.dispose();
  }

  /// A row that leaves the page while it is the active one (its last title was finished on the page opened from it)
  /// hears nothing from its [Focus]: without this every other row's title would stay dimmed.
  static void _release(KTvRowHost row) {
    final active = row.nav.activeRow;
    if (!identical(active.value, row.focus)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(active.value, row.focus) && !row.focus.mounted) active.value = null;
    });
  }

  void _reveal() {
    final box = context.findRenderObject();
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (box == null || position == null || !position.hasViewportDimension) return;
    // `alignment` is a share of the free room (viewport minus the row), not of
    // the viewport: ask for the exact gap under the bar, so a tall row (the
    // featured trailers) does not ride up under the logo.
    // [KTv.rowScrollTop] is measured from the top of the screen. A list that
    // starts lower (Películas / Series under the title and chips, Buscar under
    // the bar) only needs what is left of that gap, and at least the focus bleed.
    final gap = math.max(KTv.focusBleed, widget.scrollTop - _viewportTop(position));
    final free = position.viewportDimension - (box is RenderBox ? box.size.height : 0);
    final alignment = free > 0 ? (gap / free).clamp(0.0, 1.0) : 0.0;
    unawaited(
      position.ensureVisible(
        box,
        alignment: alignment,
        duration: KMotion.d(context, KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll)),
        curve: KTvKeyRepeat.curve,
      ),
    );
  }

  /// Where the scrolling list starts, in canvas pixels from the top of the
  /// screen (the canvas is scaled to the screen from its top-left corner).
  static double _viewportTop(ScrollPosition position) {
    final viewport = position.context.notificationContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize || viewport.size.height <= 0) return 0;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final bottom = viewport.localToGlobal(Offset(0, viewport.size.height)).dy;
    final scale = (bottom - top) / viewport.size.height;
    return scale > 0 ? top / scale : 0;
  }

  void _onFocusChange(bool focused) {
    final active = widget.nav.activeRow;
    if (focused) {
      active.value = widget.focus;
    } else if (identical(active.value, widget.focus) && (routeOf(context)?.isCurrent ?? true)) {
      // Covered by a page or a menu, the row keeps its place: nothing changes behind them.
      active.value = null;
    }
  }

  @override
  Widget build(BuildContext context) => KTvRowScope(
    focus: widget.focus,
    nav: widget.nav,
    reveal: _reveal,
    child: Focus(canRequestFocus: false, skipTraversal: true, onFocusChange: _onFocusChange, child: widget.child),
  );
}

/// Dims a row's title while another row of the page has the D-pad, so the eye finds the active row without anything
/// drawn over its cards. The opacity of one line of text: no layer, no layout.
class KTvRowTitleDim extends StatelessWidget {
  const KTvRowTitleDim({super.key, required this.child});

  final Widget child;

  static const double dimmed = 0.45;

  @override
  Widget build(BuildContext context) {
    final scope = KTvRowScope.maybeOf(context);
    if (scope == null) return child;
    return ValueListenableBuilder<KTvRowFocus?>(
      valueListenable: scope.nav.activeRow,
      child: child,
      builder: (context, active, child) => AnimatedOpacity(
        opacity: active == null || identical(active, scope.focus) ? 1 : dimmed,
        duration: KMotion.d(context, const Duration(milliseconds: 200)),
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }
}

/// The TV focus: a card, a button or a pill that takes the D-pad.
///
/// Focused it is the pitch of the design and nothing more: scaled to
/// [KTv.focusScale] (a transform animated for [KTv.focusDuration]), a
/// [KTv.focusRing] px white ring and one fixed shadow, both appearing at once.
/// No blur, no glow, no animated paint: cheap on a Fire TV Stick.
///
/// * Select (D-pad centre, Enter, gamepad A) runs [onSelect]; a tap or click
///   does too.
/// * Inside a [KTvRowHost], give it its [index] in the row: Left / Right move
///   along the row, Up / Down to the neighbouring rows ([KTvNav]), the row
///   remembers it, and the card is scrolled to the middle of its row when it
///   gains focus (and the row under the top bar).
/// * Outside a row (the top bar), pass [focusNode] and handle directions with
///   [onKeyEvent].
class KTvFocusable extends StatefulWidget {
  const KTvFocusable({
    super.key,
    required this.child,
    this.onSelect,
    this.index,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(KTv.wideRadius)),
    this.scale = KTv.focusScale,
    this.ring = true,
    this.shadow = true,
    this.scrollIntoView = true,
    this.scrollInset,
    this.onFocusChange,
    this.onKeyEvent,
    this.semanticLabel,
  });

  /// Built once; it does not know about the focus.
  final Widget child;
  final VoidCallback? onSelect;

  /// Position in the enclosing [KTvRowHost]'s row.
  final int? index;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius borderRadius;

  /// Focused scale; 1 for none.
  final double scale;

  /// Draw the white ring / the shadow when focused.
  final bool ring;
  final bool shadow;

  /// Scroll the card into the middle of its row (and the row into view) on
  /// focus. Off outside rows.
  final bool scrollIntoView;

  /// With [scrollIntoView]: instead of centring the card, scroll the row only as far as needed to keep the card
  /// this far (canvas px) inside both edges of its viewport. A row at its start stays there until a card would
  /// go past the right side.
  final double? scrollInset;
  final ValueChanged<bool>? onFocusChange;

  /// First look at a key; return [KeyEventResult.handled] to keep it from the
  /// row's own Left / Right / Up / Down.
  final FocusOnKeyEventCallback? onKeyEvent;
  final String? semanticLabel;

  @override
  State<KTvFocusable> createState() => _KTvFocusableState();
}

class _KTvFocusableState extends State<KTvFocusable> {
  FocusNode? _ownNode;
  bool _focused = false;

  KTvRowScope? get _row => widget.index == null ? null : KTvRowScope.maybeOf(context);

  FocusNode get _node =>
      widget.focusNode ?? _row?.focus.nodeAt(widget.index!) ?? (_ownNode ??= FocusNode(debugLabel: 'KTvFocusable'));

  FocusNode? _syncedNode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncNode();
  }

  @override
  void didUpdateWidget(KTvFocusable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNode();
  }

  /// [Focus] reports changes, not the state a node arrives with: a widget rebuilt on a node that already has the
  /// D-pad, or handed another node, would keep the wrong look. The listener hears it after the frame, since it may
  /// call setState or scroll.
  void _syncNode() {
    final node = _node;
    if (identical(node, _syncedNode)) return;
    _syncedNode = node;
    final focused = node.hasFocus;
    if (_focused == focused) return;
    _focused = focused;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(node, _syncedNode) && node.hasFocus == focused) widget.onFocusChange?.call(focused);
    });
  }

  @override
  void dispose() {
    _ownNode?.dispose();
    super.dispose();
  }

  Duration _focusDuration = KTv.focusDuration;
  int _presses = 0;

  /// Sinks the element for a moment, then acts at once: the action never waits for the animation.
  void _select() {
    setState(() => _presses++);
    widget.onSelect?.call();
  }

  void _onFocusChange(bool focused) {
    _focusDuration = KTvKeyRepeat.pick(KTv.focusDuration, KTvKeyRepeat.fastFocus);
    if (_focused != focused) setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
    if (!focused) return;
    final row = _row;
    if (row != null) row.focus.last = widget.index!;
    if (!widget.scrollIntoView) return;
    row?.reveal();
    final box = context.findRenderObject();
    final position = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
    if (box != null && position != null && position.hasViewportDimension) {
      final duration = KMotion.d(context, KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll));
      final inset = widget.scrollInset;
      if (inset == null) {
        unawaited(position.ensureVisible(box, alignment: 0.5, duration: duration, curve: KTvKeyRepeat.curve));
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final atStart = viewport.getOffsetToReveal(box, 0).offset;
      final atEnd = viewport.getOffsetToReveal(box, 1).offset;
      // The offsets that put the card [inset] from the left / right edge; at the right one the card is as far
      // left as it may be, at the left one as far right.
      final min = atEnd + inset;
      final max = atStart - inset;
      final target = (position.pixels < min ? min : (position.pixels > max ? max : position.pixels)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() < 0.5) return;
      if (duration <= Duration.zero) {
        position.jumpTo(target);
      } else {
        unawaited(position.animateTo(target, duration: duration, curve: KTvKeyRepeat.curve));
      }
    }
  }

  static bool _isDirectionKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowDown;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Before onKeyEvent / the row check, so screens that navigate on their own
    // (grids, search, guide, settings) also get held-key acceleration.
    if (event is KeyRepeatEvent && _isDirectionKey(event.logicalKey)) KTvKeyRepeat.note();
    final custom = widget.onKeyEvent?.call(node, event);
    if (custom == KeyEventResult.handled) return KeyEventResult.handled;
    final onSelect = widget.onSelect;
    if (onSelect != null) {
      final result = handleOneShotSelect(event, _select);
      if (result != KeyEventResult.ignored) return result;
    }
    if (!event.isActionable) return KeyEventResult.ignored;
    final row = _row;
    if (row == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      row.focus.step(widget.index!, -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      row.focus.step(widget.index!, 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      row.nav.move(row.focus, up: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      row.nav.move(row.focus, up: false);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Widget body = widget.child;
    if (widget.ring || widget.shadow) {
      // The same Stack, in the same shape, focused or not: only the decorations
      // change, so the child keeps its element (and State) as focus moves.
      body = Stack(
        clipBehavior: Clip.none,
        // The child keeps the constraints it had unfocused (a loose Stack let
        // an Expanded / full-width child shrink to its content on focus).
        fit: StackFit.passthrough,
        children: [
          if (widget.shadow)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    boxShadow: _focused ? KTv.focusShadow : null,
                  ),
                ),
              ),
            ),
          widget.child,
          if (widget.ring)
            Positioned(
              left: -KTv.focusRing,
              top: -KTv.focusRing,
              right: -KTv.focusRing,
              bottom: -KTv.focusRing,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius + const BorderRadius.all(Radius.circular(KTv.focusRing)),
                    border: _focused ? Border.all(color: const Color(0xFFFFFFFF), width: KTv.focusRing) : null,
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onFocusChange: _onFocusChange,
      onKeyEvent: _onKey,
      child: Semantics(
        button: true,
        focusable: true,
        focused: _focused,
        label: widget.semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect == null ? null : _select,
          child: KTvFocusScale(
            scale: _focused ? widget.scale : 1,
            duration: KMotion.d(context, _focusDuration),
            presses: _presses,
            child: body,
          ),
        ),
      ),
    );
  }
}
