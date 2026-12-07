import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Contract between cards and the card→detail route (see Movimiento board).
///
/// Cards wrap their artwork in [KHeroSource]. On pointer-down the source
/// records itself as the last touched source; `mediaDetailRoute` then reads
/// [KHeroRegistry.takePending] to grow the detail page out of that card, and on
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
  const KHeroSnapshot({required this.id, required this.rect, required this.borderRadius, this.image});
  final Object id;
  final Rect rect; // global coordinates
  final BorderRadius borderRadius;
  final ImageProvider? image;
}

class KHeroRegistry {
  KHeroRegistry._();
  static final Map<Object, Set<_KHeroSourceState>> _live = {};
  static KHeroSnapshot? _pending;
  static DateTime _pendingAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The source touched within the last 2 s, consumed once.
  static KHeroSnapshot? takePending() {
    final p = _pending;
    _pending = null;
    if (p == null || DateTime.now().difference(_pendingAt) > const Duration(seconds: 2)) return null;
    return p;
  }

  /// Current on-screen rect of a mounted source for [id], or null. Also null
  /// while a frame is being built/laid out (geometry is not readable then);
  /// callers fall back to the rect captured on pointer-down.
  static Rect? rectFor(Object id) {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return null;
    for (final s in _live[id] ?? const <_KHeroSourceState>{}) {
      final r = s._globalRect();
      if (r != null) return r;
    }
    return null;
  }

  /// Hide/show the live card while its flying copy is on screen.
  static void setHidden(Object id, bool hidden) {
    for (final s in _live[id] ?? const <_KHeroSourceState>{}) {
      s._setHidden(hidden);
    }
  }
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
      KHeroRegistry._live[old.id]?.remove(this);
      KHeroRegistry._live.putIfAbsent(widget.id, () => {}).add(this);
    }
  }

  @override
  void dispose() {
    final set = KHeroRegistry._live[widget.id];
    set?.remove(this);
    if (set != null && set.isEmpty) KHeroRegistry._live.remove(widget.id);
    super.dispose();
  }

  Rect? _globalRect() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _setHidden(bool v) {
    if (mounted && v != _hidden) setState(() => _hidden = v);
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
        if (KHeroRegistry._pending?.id == widget.id) KHeroRegistry._pending = null;
        widget.onPressCancel?.call();
      },
      onPointerCancel: (_) {
        _downAt = null;
        if (KHeroRegistry._pending?.id == widget.id) KHeroRegistry._pending = null;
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
