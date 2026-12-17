import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/dpad_navigator.dart';
import '../../i18n/strings.g.dart';
import '../../widgets/app_icon.dart';
import '../motion.dart';
import '../splash/kinora_logo.dart';
import '../tokens.dart';
import 'tv_chrome.dart';
import 'tv_focus.dart';
import 'tv_tokens.dart';

/// One pill of the [KTvTopBar].
class KTvBarItem {
  const KTvBarItem({required this.id, required this.label, this.icon});

  /// Stable key of the destination ('discover', 'movies', ...).
  final String id;

  /// The pill's text (and its accessibility label).
  final String label;

  /// Set: an icon-only pill (Search).
  final IconData? icon;
}

/// The TV top bar of the Kinora design: the logo on the left, the tab pills
/// in one glass-looking capsule (Inicio, Películas, Series, TV, Biblioteca,
/// Buscar) and the profile avatar on the right, over the page. A translucent
/// tint and a hairline rim only, never a blur (a Fire TV Stick could not keep
/// 60 fps over moving artwork).
///
/// Resting, the open tab is a quiet translucent pill. With the D-pad on the
/// bar the capsule grows about 15 % (a transform, so it costs no layout), its
/// fill gets brighter and it casts a shadow; the focused pill is solid white
/// with black text. While the Home's rows have focus ([KTvChrome.barAway])
/// the capsule and the avatar slide away and only the logo stays.
///
/// Left / Right walk the pills and the avatar, Down hands
/// focus to the page ([onDown]), Select on a pill picks it ([onSelect]), on
/// the avatar runs [onAvatarSelect]. Drawn at canvas size: wrap it in a
/// [KTvCanvas] (or place it inside one).
class KTvTopBar extends StatefulWidget {
  const KTvTopBar({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelect,
    required this.avatar,
    required this.onAvatarSelect,
    required this.onDown,
  });

  final List<KTvBarItem> items;
  final String? selectedId;
  final ValueChanged<String> onSelect;

  /// The profile picture (any widget; drawn in a 56 px circle).
  final Widget avatar;
  final VoidCallback onAvatarSelect;

  /// D-pad Down from the bar.
  final VoidCallback onDown;

  @override
  State<KTvTopBar> createState() => KTvTopBarState();
}

class KTvTopBarState extends State<KTvTopBar> {
  /// How much the capsule grows while the bar has focus.
  static const double grownScale = 1.15;
  static const Duration _growDuration = Duration(milliseconds: 180);

  final Map<String, FocusNode> _nodes = {};
  final FocusNode _avatarNode = FocusNode(debugLabel: 'ktv-bar-avatar');
  String? _lastFocusedId;
  bool _grown = false;
  bool _away = KTvChrome.barAway.value;

  @override
  void initState() {
    super.initState();
    KTvChrome.barAway.addListener(_onAway);
  }

  void _onAway() {
    final away = KTvChrome.barAway.value;
    if (mounted && away != _away) setState(() => _away = away);
  }

  void _onBarFocus(bool focused) {
    if (focused != _grown && mounted) setState(() => _grown = focused);
    if (KTvChrome.barFocused.value != focused) KTvChrome.barFocused.value = focused;
  }

  /// Whether the bar is drawn grown (it has the D-pad); tests.
  @visibleForTesting
  bool get grown => _grown;

  FocusNode _nodeFor(String id) => _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ktv-bar-$id'));

  /// Whether focus is anywhere in the bar.
  bool get hasFocus => _avatarNode.hasFocus || _nodes.values.any((node) => node.hasFocus);

  /// Focuses the pill of [id] (the selected one when null or unknown).
  void focusItem([String? id]) {
    final target = id ?? _lastFocusedId ?? widget.selectedId;
    final node = _nodes[target] ?? (widget.items.isEmpty ? null : _nodes[widget.items.first.id]);
    node?.requestFocus();
  }

  /// Focuses the pill of the open destination.
  void focusSelected() => focusItem(widget.selectedId);

  /// Focuses the first pill (Home).
  void focusFirst() {
    if (widget.items.isNotEmpty) focusItem(widget.items.first.id);
  }

  @override
  void dispose() {
    KTvChrome.barAway.removeListener(_onAway);
    if (_grown) KTvChrome.clearBarFocusedSoon();
    for (final node in _nodes.values) {
      node.dispose();
    }
    _avatarNode.dispose();
    super.dispose();
  }

  /// Left / Right across the pills and the avatar; Down into the page.
  KeyEventResult _onKey(int position, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final order = <FocusNode>[for (final item in widget.items) _nodeFor(item.id), _avatarNode];
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (position > 0) order[position - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (position < order.length - 1) order[position + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      widget.onDown();
      return KeyEventResult.handled;
    }
    // Nothing above the bar: Up stays where it is.
    if (key == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final duration = KMotion.d(context, _growDuration);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onBarFocus,
      child: Padding(
        padding: const EdgeInsets.only(left: KTv.padH, right: KTv.padH, top: KTv.barTop),
        child: SizedBox(
          height: KTv.barHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // The logo stays; away from the bar it shrinks a little.
              AnimatedScale(
                scale: _away ? 0.8 : 1,
                alignment: Alignment.centerLeft,
                duration: duration,
                curve: Curves.easeOutCubic,
                child: const KinoraLogo(height: KTv.logoSize, semanticLabel: 'Kinora'),
              ),
              _Away(
                away: _away,
                duration: duration,
                child: AnimatedScale(
                  key: const ValueKey('ktv-bar-capsule'),
                  scale: _grown ? grownScale : 1,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    // The glass capsule without a blur: a translucent tint, a
                    // hairline rim and a shadow, so it reads over any artwork
                    // and costs the GPU nothing. Brighter, with a deeper
                    // shadow, while it has the D-pad.
                    decoration: BoxDecoration(
                      color: _grown ? const Color(0xB3303036) : const Color(0x8C1E1E22),
                      borderRadius: const BorderRadius.all(Radius.circular(34)),
                      border: Border.fromBorderSide(
                        BorderSide(color: _grown ? const Color(0x3DFFFFFF) : const Color(0x24FFFFFF)),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _grown ? const Color(0x8C000000) : const Color(0x4D000000),
                          blurRadius: _grown ? 40 : 24,
                          offset: Offset(0, _grown ? 14 : 6),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < items.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            _Pill(
                              item: items[i],
                              selected: items[i].id == widget.selectedId,
                              focusNode: _nodeFor(items[i].id),
                              onFocusChange: (focused) {
                                if (focused) _lastFocusedId = items[i].id;
                              },
                              onKeyEvent: (_, event) => _onKey(i, event),
                              onSelect: () => widget.onSelect(items[i].id),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _Away(
                away: _away,
                duration: duration,
                child: KTvFocusable(
                  focusNode: _avatarNode,
                  scrollIntoView: false,
                  borderRadius: const BorderRadius.all(Radius.circular(KTv.avatarSize / 2)),
                  semanticLabel: t.screens.switchProfile,
                  onSelect: widget.onAvatarSelect,
                  onKeyEvent: (_, event) => _onKey(items.length, event),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.fromBorderSide(BorderSide(color: Color(0x33FFFFFF), width: 2)),
                    ),
                    child: ClipOval(
                      child: SizedBox.square(dimension: KTv.avatarSize, child: widget.avatar),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Slides its child up and fades it out while [away] (an opacity and a
/// translation: no layout, no layer for the child but the fade itself).
class _Away extends StatelessWidget {
  const _Away({required this.away, required this.duration, required this.child});

  final bool away;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: away,
      child: AnimatedSlide(
        offset: away ? const Offset(0, -0.5) : Offset.zero,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(opacity: away ? 0 : 1, duration: duration, curve: Curves.easeOutCubic, child: child),
      ),
    );
  }
}

class _Pill extends StatefulWidget {
  const _Pill({
    required this.item,
    required this.selected,
    required this.focusNode,
    required this.onFocusChange,
    required this.onKeyEvent,
    required this.onSelect,
  });

  final KTvBarItem item;
  final bool selected;
  final FocusNode focusNode;
  final ValueChanged<bool> onFocusChange;
  final FocusOnKeyEventCallback onKeyEvent;
  final VoidCallback onSelect;

  @override
  State<_Pill> createState() => _PillState();
}

class _PillState extends State<_Pill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    // Focused: solid white, black text. Open but not focused: a quiet tint.
    final fg = _focused ? const Color(0xFF000000) : (selected ? KColors.text : const Color(0xBFFFFFFF));
    final fill = _focused ? const Color(0xFFFFFFFF) : (selected ? const Color(0x38FFFFFF) : const Color(0x00000000));
    return KTvFocusable(
      focusNode: widget.focusNode,
      scrollIntoView: false,
      shadow: false,
      ring: false,
      scale: 1,
      borderRadius: const BorderRadius.all(Radius.circular(KTv.pillHeight / 2)),
      semanticLabel: item.label,
      onSelect: widget.onSelect,
      onKeyEvent: widget.onKeyEvent,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        widget.onFocusChange(focused);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: const BorderRadius.all(Radius.circular(KTv.pillHeight / 2)),
          // A soft halo around the white pill, drawn without a blur.
          boxShadow: _focused ? const [BoxShadow(color: Color(0x40FFFFFF), spreadRadius: 4)] : null,
        ),
        child: SizedBox(
          height: KTv.pillHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: item.icon != null ? 18 : 28),
            child: Center(
              widthFactor: 1,
              child: item.icon != null
                  ? AppIcon(item.icon!, fill: 0, weight: 600, size: 26, color: fg)
                  : Text(
                      item.label,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        height: 1,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pills of the Kinora TV bar for the app's tabs: the ids are
/// `NavigationTabId` names. Icons only where the design has them.
const kinoraTvSearchIcon = Symbols.search_rounded;
