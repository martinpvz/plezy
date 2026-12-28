import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../widgets/app_icon.dart';
import '../tv_list.dart';
import '../tv_tokens.dart';
import 'tv_music_widgets.dart';

/// One row of a TV music list (an album's tracks, the queue), built on
/// [KTvListRow]: a white row with black text when focused.
///
/// `[number | equalizer] [title + subtitle] [duration] [action]`. The song
/// that is playing has the equalizer (white, still) where the number is. The
/// row has two columns like the touch rows: Right moves the highlight to the
/// action button ([actionIcon]: "…" or "×"; Left returns, Select runs
/// [onAction]), and the context-menu key runs it from anywhere in the row.
class KTvTrackRow extends StatefulWidget {
  const KTvTrackRow({
    super.key,
    required this.title,
    required this.onSelect,
    required this.focusNode,
    this.subtitle,
    this.lead,
    this.trailing,
    this.current = false,
    this.dimmed = false,
    this.actionIcon,
    this.actionLabel,
    this.onAction,
    this.onKeyEvent,
    this.onLeft,
    this.height = 76,
  });

  final String title;
  final String? subtitle;

  /// The track number ("3"); replaced by the equalizer when [current].
  final String? lead;

  /// Right-aligned text (the duration).
  final String? trailing;
  final bool current;

  /// A track already played (the queue's history): its text is quieter.
  final bool dimmed;
  final IconData? actionIcon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onSelect;
  final FocusNode focusNode;

  /// Up / Down / Back and the like: asked first when the row is not moving its own highlight.
  final FocusOnKeyEventCallback? onKeyEvent;

  /// Left from the first column (null: the key goes on to the focus traversal).
  final VoidCallback? onLeft;
  final double height;

  @override
  State<KTvTrackRow> createState() => _KTvTrackRowState();
}

class _KTvTrackRowState extends State<KTvTrackRow> {
  /// 0: the row, 1: its action button.
  int _column = 0;

  bool get _hasAction => widget.onAction != null && widget.actionIcon != null;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(KTvTrackRow old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    if (!widget.focusNode.hasFocus && _column != 0) setState(() => _column = 0);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event.isActionable && _hasAction) {
      if (key == LogicalKeyboardKey.arrowRight) {
        if (_column == 0) setState(() => _column = 1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft && _column == 1) {
        setState(() => _column = 0);
        return KeyEventResult.handled;
      }
      if (key.isContextMenuKey && event is KeyDownEvent) {
        widget.onAction!();
        return KeyEventResult.handled;
      }
    }
    if (event.isActionable && key == LogicalKeyboardKey.arrowLeft && _column == 0 && widget.onLeft != null) {
      widget.onLeft!();
      return KeyEventResult.handled;
    }
    if (event.isActionable && key == LogicalKeyboardKey.arrowRight && !_hasAction) return KeyEventResult.handled;
    return widget.onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return KTvListRow(
      focusNode: widget.focusNode,
      height: widget.height,
      radius: 18,
      horizontalPadding: 24,
      semanticLabel: widget.title,
      onKeyEvent: _onKey,
      onSelect: () {
        if (_column == 1 && _hasAction) {
          widget.onAction!();
        } else {
          widget.onSelect();
        }
      },
      child: _Body(
        title: widget.title,
        subtitle: widget.subtitle,
        lead: widget.lead,
        trailing: widget.trailing,
        current: widget.current,
        dimmed: widget.dimmed,
        actionIcon: _hasAction ? widget.actionIcon : null,
        actionLabel: widget.actionLabel,
        actionActive: _column == 1,
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.title,
    required this.subtitle,
    required this.lead,
    required this.trailing,
    required this.current,
    required this.dimmed,
    required this.actionIcon,
    required this.actionLabel,
    required this.actionActive,
  });

  final String title;
  final String? subtitle;
  final String? lead;
  final String? trailing;
  final bool current;
  final bool dimmed;
  final IconData? actionIcon;
  final String? actionLabel;
  final bool actionActive;

  @override
  Widget build(BuildContext context) {
    final on = KTvRowFocused.of(context);
    final fg = on ? KTvMusic.black : KTvMusic.white;
    final soft = fg.withValues(alpha: 0.6);
    return Row(
      children: [
        SizedBox(
          width: 60,
          child: current
              ? const Align(alignment: Alignment.centerLeft, child: KTvEqualizerMark())
              : Text(
                  lead ?? '',
                  maxLines: 1,
                  style: KTvMusic.text(24, weight: FontWeight.w600, color: soft),
                ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KTvMusic.text(
                  27,
                  weight: current ? FontWeight.w800 : FontWeight.w600,
                  color: dimmed ? fg.withValues(alpha: 0.55) : fg,
                  height: 1.2,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KTvMusic.text(KTv.textSmall, weight: FontWeight.w500, color: soft, height: 1.25),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 20),
          Text(
            trailing!,
            maxLines: 1,
            style: KTvMusic.text(24, weight: FontWeight.w500, color: soft),
          ),
        ],
        if (actionIcon != null) ...[
          const SizedBox(width: 16),
          // On the focused (white) row the action is a faint disc; one step right and it is the solid black one.
          Semantics(
            label: actionLabel,
            child: SizedBox(
              width: 52,
              height: 52,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: actionActive ? KTvMusic.black : const Color(0x00000000),
                ),
                child: Center(
                  child: AppIcon(
                    actionIcon!,
                    size: 32,
                    fill: 1,
                    color: !on ? const Color(0x00000000) : (actionActive ? KTvMusic.white : KTvMusic.black),
                  ),
                ),
              ),
            ),
          ),
        ] else
          const SizedBox(width: 0),
      ],
    );
  }
}

/// The "…" of a track row.
const IconData kTvTrackMoreIcon = Symbols.more_horiz_rounded;
