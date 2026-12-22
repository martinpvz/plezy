import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/music/equalizer_icon.dart';
import '../../loader.dart';
import '../tv_focus.dart';
import '../tv_list.dart';

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

/// What the pages of the TV music look share: the grey of the secondary text.
abstract final class KTvMusic {
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  /// Secondary text (album, artist, times).
  static const Color grey = Color(0xB3FFFFFF);

  /// Quiet text and the off state of a toggle: 60 % white.
  static const Color quiet = Color(0x99FFFFFF);

  /// The fill of an unfocused button (20 % white; the play button) and of a
  /// lighter one (12 %, the other transport buttons).
  static const Color fill = Color(0x33FFFFFF);
  static const Color fillLight = Color(0x1FFFFFFF);

  static TextStyle text(double size, {FontWeight weight = FontWeight.w600, Color color = white, double? height}) =>
      _inter.copyWith(fontSize: size, fontWeight: weight, color: color, height: height);
}

/// A key handler for the D-pad of a TV music page: each direction runs its
/// callback (and is consumed), a direction left null is not handled (the
/// default focus traversal gets it) unless it is listed in [trap].
FocusOnKeyEventCallback kTvMusicKeys({
  VoidCallback? up,
  VoidCallback? down,
  VoidCallback? left,
  VoidCallback? right,
  VoidCallback? back,
  VoidCallback? contextMenu,
  Set<LogicalKeyboardKey> trap = const {},
}) {
  return (node, event) {
    final key = event.logicalKey;
    if (back != null && key.isBackKey) {
      final result = handleBackKeyAction(event, back);
      if (result != KeyEventResult.ignored) return result;
    }
    if (!event.isActionable) return KeyEventResult.ignored;
    VoidCallback? action;
    if (key.isUpKey) {
      action = up;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      action = down;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      action = left;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      action = right;
    } else if (key.isContextMenuKey && event is KeyDownEvent) {
      action = contextMenu;
    }
    if (action != null) {
      action();
      return KeyEventResult.handled;
    }
    if (trap.contains(key)) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  };
}

/// A round button of the player: the bare glyph (or a [fill] disc) that turns
/// solid white with a black glyph when focused, and nothing else is ever solid
/// white. A toggle ([toggle]) reads without colour: on it is the full white
/// glyph with a small dot under it, off it is 60 % grey.
class KTvMusicButton extends StatefulWidget {
  const KTvMusicButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.diameter = 96,
    this.glyph = 44,
    this.fill = Colors.transparent,
    this.toggle = false,
    this.on = false,
    this.focusNode,
    this.autofocus = false,
    this.onKeyEvent,
    this.onFocusChange,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelect;
  final double diameter;
  final double glyph;

  /// The disc behind the glyph when not focused.
  final Color fill;

  /// A shuffle / repeat style button with an on and an off state.
  final bool toggle;
  final bool on;
  final FocusNode? focusNode;
  final bool autofocus;
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  /// A spinner instead of the glyph.
  final bool loading;

  @override
  State<KTvMusicButton> createState() => _KTvMusicButtonState();
}

class _KTvMusicButtonState extends State<KTvMusicButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final off = widget.toggle && !widget.on;
    final glyphColor = _focused ? KTvMusic.black : (off ? KTvMusic.quiet : KTvMusic.white);
    final dot = widget.toggle && widget.on;
    return Semantics(
      toggled: widget.toggle ? widget.on : null,
      child: KTvFocusable(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        ring: false,
        shadow: false,
        scale: 1.1,
        scrollIntoView: false,
        borderRadius: BorderRadius.all(Radius.circular(widget.diameter / 2)),
        semanticLabel: widget.label,
        onSelect: widget.onSelect,
        onKeyEvent: widget.onKeyEvent,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
          widget.onFocusChange?.call(focused);
        },
        child: SizedBox(
          width: widget.diameter,
          height: widget.diameter,
          child: DecoratedBox(
            decoration: BoxDecoration(color: _focused ? KTvMusic.white : widget.fill, shape: BoxShape.circle),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.loading)
                  KLoader(size: widget.glyph * 0.9, color: glyphColor)
                else
                  AppIcon(widget.icon, size: widget.glyph, fill: 1, weight: 500, color: glyphColor),
                if (dot)
                  Positioned(
                    bottom: widget.diameter * 0.1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: glyphColor, shape: BoxShape.circle),
                      child: const SizedBox(width: 7, height: 7),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A pill of the music pages ("Letra", "A continuación", "Reproducir",
/// "Aleatorio"): 16 % white with white text, solid white with black text when
/// focused.
class KTvMusicPill extends StatefulWidget {
  const KTvMusicPill({
    super.key,
    required this.label,
    required this.onSelect,
    this.icon,
    this.height = 60,
    this.fontSize = 24,
    this.focusNode,
    this.autofocus = false,
    this.onKeyEvent,
    this.onFocusChange,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onSelect;
  final double height;
  final double fontSize;
  final FocusNode? focusNode;
  final bool autofocus;
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<KTvMusicPill> createState() => _KTvMusicPillState();
}

class _KTvMusicPillState extends State<KTvMusicPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = _focused ? KTvMusic.black : KTvMusic.white;
    final radius = widget.height / 2;
    return KTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: 1.06,
      scrollIntoView: false,
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onKeyEvent: widget.onKeyEvent,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
        widget.onFocusChange?.call(focused);
      },
      child: Container(
        height: widget.height,
        padding: EdgeInsets.symmetric(horizontal: widget.height * 0.46),
        decoration: BoxDecoration(
          color: _focused ? KTvMusic.white : KTvMusic.fill,
          borderRadius: BorderRadius.all(Radius.circular(radius)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[
              AppIcon(widget.icon!, size: widget.fontSize * 1.3, fill: 1, weight: 500, color: color),
              SizedBox(width: widget.fontSize * 0.45),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KTvMusic.text(widget.fontSize, weight: FontWeight.w700, color: color, height: 1.1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "playing now" mark of a list row: the equalizer bars, white (black on
/// a focused row), still. The bars never animate on a TV: each frame of them
/// would repaint the window.
class KTvEqualizerMark extends StatelessWidget {
  const KTvEqualizerMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    final color = KTvRowFocused.of(context) ? KTvMusic.black : KTvMusic.white;
    return SizedBox(
      width: size,
      height: size * 14 / 16,
      child: FittedBox(
        fit: BoxFit.fill,
        child: EqualizerIcon(animate: false, color: color),
      ),
    );
  }
}

/// Focus of the rows of a vertical list of fixed-height rows ([extent]): one
/// node per row, created when asked for. [step] moves to the next row even when
/// it is not built yet (a held key outran the lazy list): it scrolls the row
/// into the viewport and focuses it on the next frame.
class KTvIndexFocus {
  KTvIndexFocus({required this.scroll, required this.extent, this.debugLabel = 'row'});

  final ScrollController scroll;
  final double extent;
  final String debugLabel;
  final Map<int, FocusNode> _nodes = {};
  int count = 0;

  /// The row that had focus last (where Left / Back from elsewhere returns); -1 before any.
  int last = -1;
  int _token = 0;

  FocusNode nodeAt(int index) => _nodes.putIfAbsent(index, () {
    final node = FocusNode(debugLabel: '$debugLabel[$index]');
    node.addListener(() {
      if (node.hasFocus) last = index;
    });
    return node;
  });

  bool get hasFocus => _nodes.values.any((node) => node.hasFocus);

  bool focusAt(int index) {
    final node = _nodes[index];
    if (node == null || node.context == null || !node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  /// Focus row [index] (clamped), scrolling to it when it is not built.
  bool focus(int index) {
    if (count == 0) return false;
    final to = index.clamp(0, count - 1);
    final token = ++_token;
    if (focusAt(to)) return true;
    _reach(to, token, 0);
    return true;
  }

  /// Focus the row [delta] away from [from]; false at the ends.
  bool step(int from, int delta) {
    final to = from + delta;
    if (to < 0 || to >= count) return false;
    return focus(to);
  }

  void _reach(int to, int token, int tries) {
    if (token != _token || tries >= 8 || !scroll.hasClients) return;
    final position = scroll.position;
    final target = (to * extent - (position.viewportDimension - extent) / 2).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() > 0.5) scroll.jumpTo(target);
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (token != _token) return;
        if (!focusAt(to)) _reach(to, token, tries + 1);
      })
      ..scheduleFrame();
  }

  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
  }
}

/// Elapsed / remaining time text of the progress line ("1:09", "−1:51").
String kTvMusicClock(Duration d, {bool remaining = false}) {
  final total = math.max(0, d.inSeconds);
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final body = h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '$m:${s.toString().padLeft(2, '0')}';
  return remaining ? '\u2212$body' : body;
}

/// Runs [action] on the next frame (a focus request that needs the tree built).
void kTvMusicAfterFrame(VoidCallback action) {
  SchedulerBinding.instance
    ..addPostFrameCallback((_) => action())
    ..scheduleFrame();
}

/// Fire-and-forget for futures the D-pad callbacks start.
void kTvMusicRun(Future<void> future) => unawaited(future);
