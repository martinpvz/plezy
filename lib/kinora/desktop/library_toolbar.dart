import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../tokens.dart';
import 'geometry.dart';

/// One icon button of the [KDesktopLibraryToolbar]'s action capsule.
class KToolbarButton {
  const KToolbarButton({required this.icon, required this.tooltip, required this.onPressed, this.badge = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// A dot on the icon (active filters).
  final bool badge;
}

/// The Kinora desktop library toolbar (Biblioteca.dc.html): the library's
/// title, the tabs as a glass segmented capsule, and the actions in a glass
/// capsule, pinned over the grid under a top scrim. Rests on the page inset
/// (sidebar clear on the start side, [KSpace.screenH] + 20 on the end).
///
/// Only the small controls read the backdrop; the scrim is a plain gradient,
/// so scrolling content costs nothing.
class KDesktopLibraryToolbar extends StatelessWidget {
  const KDesktopLibraryToolbar({
    super.key,
    required this.title,
    required this.tabs,
    required this.selectedTab,
    required this.onSelectTab,
    required this.actions,
    this.extraActions = const [],
  });

  /// Space the toolbar takes at the top of the page; the content starts below.
  static const double height = 112;

  /// The least width the title keeps before the tabs start to scroll.
  static const double _minTitle = 120;

  final Widget title;
  final List<String> tabs;
  final int selectedTab;
  final ValueChanged<int> onSelectTab;
  final List<KToolbarButton> actions;

  /// Ready-made widgets (a menu button) shown after [actions] in the capsule.
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    final inset = kinoraSidebarInset(context);
    return SizedBox(
      height: height + 38,
      child: Stack(
        children: [
          // Top scrim: opaque-ish black fading out, behind the controls.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [Color(0x99000000), Color(0x40000000), Color(0x00000000)],
                    stops: const [0, 0.55, 1],
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: inset + KSpace.screenH,
            end: 40,
            top: 38,
            height: 52,
            child: Row(
              children: [
                // The title and the tabs share what the actions leave. The
                // tabs go first, capped so the title keeps [_minTitle]; past
                // the cap they scroll inside their capsule.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final tabsMax = (box.maxWidth - _minTitle - 12).clamp(0.0, double.infinity);
                      return Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: DefaultTextStyle.merge(
                                style: KText.largeTitle.copyWith(fontWeight: FontWeight.w800),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                child: Semantics(header: true, child: title),
                              ),
                            ),
                          ),
                          if (tabs.length > 1) ...[
                            const SizedBox(width: 12),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: tabsMax),
                              child: KDesktopSegmented(labels: tabs, selected: selectedTab, onSelect: onSelectTab),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
                if (actions.isNotEmpty || extraActions.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  GlassSurface.nav(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final a in actions) _ToolbarIcon(button: a),
                        ...extraActions,
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A glass capsule with one segment per label; the selected one is lifted.
///
/// When its parent leaves it less room than the labels need, the segments
/// scroll horizontally inside the capsule (the selected one is kept in view).
class KDesktopSegmented extends StatelessWidget {
  const KDesktopSegmented({super.key, required this.labels, required this.selected, required this.onSelect});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return GlassSurface.nav(
      padding: const EdgeInsets.all(4),
      child: Semantics(
        container: true,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < labels.length; i++)
                _Segment(label: labels[i], selected: i == selected, onTap: () => onSelect(i)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatefulWidget {
  const _Segment({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal();
  }

  @override
  void didUpdateWidget(_Segment old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Only the capsule's own scroller: the page's must stay where it is.
      final scrollable = Scrollable.maybeOf(context);
      final box = context.findRenderObject();
      if (scrollable == null || box == null) return;
      unawaited(scrollable.position.ensureVisible(box, duration: const Duration(milliseconds: 150)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.selected;
    final fill = on
        ? const Color(0x2EFFFFFF)
        : _hover
        ? const Color(0x14FFFFFF)
        : const Color(0x00FFFFFF);
    return Semantics(
      button: true,
      selected: on,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: KMotion.d(context, const Duration(milliseconds: 150)),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(18)),
            child: Text(
              widget.label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: on ? KColors.text : const Color(0xDBFFFFFF),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarIcon extends StatefulWidget {
  const _ToolbarIcon({required this.button});

  final KToolbarButton button;

  @override
  State<_ToolbarIcon> createState() => _ToolbarIconState();
}

class _ToolbarIconState extends State<_ToolbarIcon> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.button;
    return Tooltip(
      message: b.tooltip,
      child: Semantics(
        button: true,
        label: b.tooltip,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: b.onPressed == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: b.onPressed,
            child: AnimatedContainer(
              duration: KMotion.d(context, const Duration(milliseconds: 150)),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hover ? const Color(0x24FFFFFF) : const Color(0x00FFFFFF),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AppIcon(b.icon, size: 20, fill: 1, color: KColors.text),
                  if (b.badge)
                    const Positioned(
                      top: 7,
                      right: 7,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: KColors.text, shape: BoxShape.circle),
                        child: SizedBox(width: 8, height: 8),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
