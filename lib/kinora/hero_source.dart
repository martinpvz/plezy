import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'shell/geometry.dart';

/// Contract between cards and the card→detail route (see Movimiento board).
///
/// Cards wrap their artwork in [KHeroSource]. On pointer-down the source
/// records itself as the last touched source; `mediaDetailRoute` then reads
/// [KHeroRegistry.takePending] (naming the items its page may grow out of) to
/// grow the detail page out of that card, and on
/// dismiss asks [KHeroRegistry.rectFor] where the card is now (it may have
/// scrolled) so the page can shrink back into it. If nothing matches, the
/// route falls back to a plain iOS-style transition.
///
/// The route side is owned by lib/kinora/detail_route.dart.
class KHeroSource extends StatefulWidget {
  const KHeroSource({
    super.key,
    required this.id,
    required this.child,
    this.image,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.onPress,
    this.onPressCancel,
  });

  /// Stable id of the item (e.g. the media item's id/ratingKey).
  final Object id;

  /// Artwork shown while the card flies (should be already in cache).
  final ImageProvider? image;
  final BorderRadius borderRadius;

  /// A finger landed on the card: the earliest hint that its page may open
  /// (used to start decoding the page's artwork).
  final VoidCallback? onPress;

  /// That touch became a scroll or was cancelled: no page will open.
  final VoidCallback? onPressCancel;
  final Widget child;

  @override
  State<KHeroSource> createState() => _KHeroSourceState();
}

class KHeroSnapshot {
  const KHeroSnapshot({required this.id, required this.rect, required this.borderRadius, this.image, this.source});
  final Object id;
  final Rect rect; // global coordinates
  final BorderRadius borderRadius;
  final ImageProvider? image;

  /// The card that was touched (opaque; see [KHeroRegistry]). An item can be
  /// on screen in several rows at once: the page grows out of, hides and
  /// lands on this one, not on whichever card shares its [id].
  final Object? source;
}

class KHeroRegistry {
  KHeroRegistry._();
  static final Map<Object, Set<_KHeroSourceState>> _live = {};
  static KHeroSnapshot? _pending;
  static DateTime _pendingAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// How long a touch stays claimable by the page it opens.
  static const Duration pendingLife = Duration(seconds: 2);

  /// The source touched within the last [pendingLife], consumed once.
  ///
  /// With [ids], only a card for one of those items is handed over: a page
  /// opened from somewhere else (a context menu's "go to series", a button)
  /// within that window must not grow out of, or shrink back into, a card
  /// that merely happened to be touched last. A touch that does not match is
  /// dropped.
  static KHeroSnapshot? takePending({Iterable<Object>? ids}) {
    final p = _pending;
    _pending = null;
    if (p == null || DateTime.now().difference(_pendingAt) > pendingLife) return null;
    if (ids != null && !ids.contains(p.id)) return null;
    return p;
  }

  /// The mounted card [hero] stands for: the very card that was touched while
  /// it is still there, otherwise (its row was rebuilt meanwhile) a mounted
  /// card for the same item.
  static _KHeroSourceState? _resolve(KHeroSnapshot hero) {
    final live = _live[hero.id];
    if (live == null || live.isEmpty) return null;
    final source = hero.source;
    if (source is _KHeroSourceState && live.contains(source)) return source;
    for (final s in live) {
      if (s._globalRect() != null) return s;
    }
    return null;
  }

  /// Current on-screen rect of [hero]'s card, or null. Also null while a
  /// frame is being built/laid out (geometry is not readable then); callers
  /// fall back to the rect captured on pointer-down.
  static Rect? rectFor(KHeroSnapshot hero) {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return null;
    return _resolve(hero)?._globalRect();
  }

  /// Scrolls [hero]'s card clear of what floats over its list (the phone
  /// shell's glass tab bar, the status bar) when it is on screen but partly
  /// under them, so a page flying back into it lands where nothing is drawn
  /// over it: landing on top of the bar and then dropping behind it reads as
  /// a glitch. Only the nearest vertical list moves, instantly (the page on
  /// top still covers it). Returns how far the card moved in global
  /// coordinates, or null if nothing scrolled; the move shows up in the next
  /// layout, so callers shift what they read now by it.
  static Offset? revealFor(KHeroSnapshot hero) {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return null;
    return _resolve(hero)?._reveal();
  }

  /// True while [revealFor] scrolls a list: not the user, so the shell must
  /// not read it as a scroll that minimises its bar.
  static bool get revealing => _revealing;
  static bool _revealing = false;

  /// The card [rectFor] and [setHidden] currently stand on for [hero]
  /// (opaque, compare with `identical`), or null when none is mounted. A
  /// route that started flying back to one card and finds another here (the
  /// row was reordered or rebuilt under it) must not keep flying.
  static Object? sourceOf(KHeroSnapshot hero) => _resolve(hero);

  /// Hide/show [hero]'s card while its flying copy is on screen. Only that
  /// one card is hidden; showing clears every card of the item, so a card
  /// that replaced the touched one mid-flight is never left blank.
  ///
  /// A hidden card never outlives what it was hidden for: it shows itself
  /// again when it is handed another item (its row was reordered and the slot
  /// reused) and it is forgotten when it is disposed, so no route has to find
  /// it again to undo the hiding.
  static void setHidden(KHeroSnapshot hero, bool hidden) {
    if (hidden) {
      _resolve(hero)?._setHidden(true);
      return;
    }
    final source = hero.source;
    if (source is _KHeroSourceState) source._setHidden(false);
    for (final s in _live[hero.id] ?? const <_KHeroSourceState>{}) {
      s._setHidden(false);
    }
  }

  // Every card that is hidden right now.
  static final Set<_KHeroSourceState> _hiddenNow = {};

  /// The ids of the cards that are hidden right now (tests: nothing may stay
  /// hidden once no page is flying).
  @visibleForTesting
  static List<Object> get debugHiddenIds => [for (final s in _hiddenNow) s.widget.id];

  @visibleForTesting
  static void debugSetPendingAge(Duration age) => _pendingAt = DateTime.now().subtract(age);
}

class _KHeroSourceState extends State<KHeroSource> {
  bool _hidden = false;
  Offset? _downAt;

  @override
  void initState() {
    super.initState();
    KHeroRegistry._live.putIfAbsent(widget.id, () => {}).add(this);
  }

  @override
  void didUpdateWidget(KHeroSource old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      final set = KHeroRegistry._live[old.id];
      set?.remove(this);
      if (set != null && set.isEmpty) KHeroRegistry._live.remove(old.id);
      KHeroRegistry._live.putIfAbsent(widget.id, () => {}).add(this);
      // This slot now shows another item (its row was reordered and the
      // element reused): it was hidden for the page of the item it used to
      // show, and that page no longer finds it under its id to show it again.
      // Build runs right after this, so no setState.
      if (_hidden) {
        _hidden = false;
        KHeroRegistry._hiddenNow.remove(this);
      }
    }
  }

  @override
  void dispose() {
    final set = KHeroRegistry._live[widget.id];
    set?.remove(this);
    if (set != null && set.isEmpty) KHeroRegistry._live.remove(widget.id);
    KHeroRegistry._hiddenNow.remove(this);
    super.dispose();
  }

  Rect? _globalRect() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  }

  Offset? _reveal() {
    if (!mounted) return null;
    // Only under the phone shell's floating bar. Measured in the tab
    // content's own coordinates: the page underneath may be scaled back (the
    // page on top recedes it), so global rects are not where things rest.
    final shellElement = context.getElementForInheritedWidgetOfExactType<KinoraShellInsets>();
    final shell = (shellElement?.widget as KinoraShellInsets?)?.data;
    if (shellElement == null || shell == null || shell.bottom <= 0) return null;
    final content = shellElement.findRenderObject();
    final card = context.findRenderObject();
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    if (scrollable == null || scrollable.axisDirection != AxisDirection.down) return null;
    final viewportBox = scrollable.context.findRenderObject();
    bool laidOut(RenderObject? b) => b is RenderBox && b.attached && b.hasSize;
    if (!laidOut(content) || !laidOut(card) || !laidOut(viewportBox)) return null;
    final contentBox = content! as RenderBox;
    Rect inContent(RenderBox b) => MatrixUtils.transformRect(b.getTransformTo(contentBox), Offset.zero & b.size);
    final rect = inContent(card! as RenderBox);
    final viewport = inContent(viewportBox! as RenderBox);
    final position = scrollable.position;
    if (!position.hasContentDimensions || !position.hasPixels) return null;
    // Off screen (scrolled away): not this method's business.
    if (!rect.overlaps(viewport)) return null;
    final media = context.getInheritedWidgetOfExactType<MediaQuery>()?.data;
    const margin = 8.0;
    final bottom = math.min(viewport.bottom, contentBox.size.height - shell.bottom) - margin;
    final top = math.max(viewport.top, media?.viewPadding.top ?? 0) + margin;
    if (bottom - top < rect.height) return null;
    final double delta;
    if (rect.bottom > bottom) {
      delta = rect.bottom - bottom;
    } else if (rect.top < top) {
      delta = rect.top - top;
    } else {
      return null;
    }
    final target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
    final applied = target - position.pixels;
    if (applied.abs() < 0.5) return null;
    // The same move as it shows on screen now (the page may be scaled).
    final onScreen = MatrixUtils.transformRect(contentBox.getTransformTo(null), Rect.fromLTWH(0, 0, 0, applied));
    KHeroRegistry._revealing = true;
    try {
      position.jumpTo(target);
    } finally {
      KHeroRegistry._revealing = false;
    }
    return Offset(0, -onScreen.height);
  }

  void _setHidden(bool v) {
    if (!mounted || v == _hidden) return;
    setState(() => _hidden = v);
    if (v) {
      KHeroRegistry._hiddenNow.add(this);
    } else {
      KHeroRegistry._hiddenNow.remove(this);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        final r = _globalRect();
        if (r == null) return;
        _downAt = event.position;
        KHeroRegistry._pending = KHeroSnapshot(
          id: widget.id,
          rect: r,
          borderRadius: widget.borderRadius,
          image: widget.image,
          source: this,
        );
        KHeroRegistry._pendingAt = DateTime.now();
        widget.onPress?.call();
      },
      // A touch that turns into a scroll is not a tap on this card: forget
      // it, or the next page opened from elsewhere would grow out of it.
      onPointerMove: (event) {
        final down = _downAt;
        if (down == null || (event.position - down).distance <= kTouchSlop) return;
        _downAt = null;
        if (identical(KHeroRegistry._pending?.source, this)) KHeroRegistry._pending = null;
        widget.onPressCancel?.call();
      },
      onPointerCancel: (_) {
        _downAt = null;
        if (identical(KHeroRegistry._pending?.source, this)) KHeroRegistry._pending = null;
        widget.onPressCancel?.call();
      },
      child: KPaintHidden(hidden: _hidden, child: widget.child),
    );
  }
}

/// Skips painting [child] while [hidden] (layout, hit testing and state stay).
///
/// Unlike `Opacity(opacity: hidden ? 0 : 1)` it adds no compositing layer:
/// an [Opacity] above 0 is its own repaint boundary with an opacity layer,
/// i.e. one extra layer per card in every row while nothing is hidden.
class KPaintHidden extends SingleChildRenderObjectWidget {
  const KPaintHidden({super.key, required this.hidden, super.child});

  final bool hidden;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPaintHidden(hidden);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPaintHidden).hidden = hidden;
  }
}

class _RenderPaintHidden extends RenderProxyBox {
  _RenderPaintHidden(this._hidden);

  bool _hidden;
  bool get hidden => _hidden;
  set hidden(bool value) {
    if (value == _hidden) return;
    _hidden = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_hidden) super.paint(context, offset);
  }
}
