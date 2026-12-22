import 'dart:async';

import 'package:flutter/material.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../widgets/app_icon.dart';
import '../motion.dart';
import '../tokens.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_tokens.dart';
import '../../utils/route_lookup.dart';

/// One section of the two-column TV settings (Ajustes.dc.html): an entry of
/// the list on the left and, built only while selected, the page on the right.
class KTvSettingsSection {
  const KTvSettingsSection({
    required this.id,
    required this.label,
    required this.icon,
    required this.builder,
    this.subtitle,
    this.group = 0,
  });

  final String id;
  final String label;
  final IconData icon;

  /// One line under the label (the desktop list shows it; the TV does not).
  final String? subtitle;

  /// Sections of one group share a card in the desktop list.
  final int group;

  /// The section's page. Settings screens may be returned as they are: inside
  /// the pane they draw only their rows (see [KTvSettingsPaneScope]).
  final WidgetBuilder builder;
}

/// The look of the TV settings pane (Ajustes.dc.html): translucent rounded
/// cards of 84 px rows, and the coloured squares of the section list.
abstract final class KTvSettingsPane {
  static const double rowHeight = 84;
  static const double groupRadius = 24;
  static const Color groupFill = Color(0x12FFFFFF);
  static const Color groupBorder = Color(0x14FFFFFF);
  static const Color separator = Color(0x12FFFFFF);

  /// The grey square of a section with no colour of its own.
  static const Color defaultIconColor = Color(0xFF8E8E93);

  /// The colour of each section's square (iOS Settings style), by section id.
  static const Map<String, Color> iconColors = {
    'general': Color(0xFF8E8E93),
    'appearance': Color(0xFF5E5CE6),
    'playback': Color(0xFFFF453A),
    'libraries': Color(0xFFBF5AF2),
    'services': Color(0xFFFF9F0A),
    'connections': Color(0xFF30B0C7),
    'downloads': Color(0xFF32ADE6),
    'controls': Color(0xFF34C759),
    'backup': Color(0xFFAC8E68),
    'advanced': Color(0xFF636366),
    'updates': Color(0xFFFF375F),
    'about': Color(0xFF0A84FF),
  };

  static Color iconColor(String sectionId) => iconColors[sectionId] ?? defaultIconColor;
}

/// Builds the profile card at the top of the TV settings list. [node] and
/// [onKey] are the list's: the card takes the D-pad like a list entry.
typedef KTvSettingsProfileBuilder =
    Widget Function(BuildContext context, FocusNode node, FocusOnKeyEventCallback onKey);

/// Marks the subtree as hosted in the right pane of the TV settings: the
/// settings scaffolds (`SettingsPage`, `FocusedScrollScaffold`) then build
/// only their slivers, with no canvas, title, back handling or scaffold of
/// their own, so every existing settings screen is the pane's content.
class KTvSettingsPaneScope extends InheritedWidget {
  const KTvSettingsPaneScope({super.key, required super.child});

  static bool isHosted(BuildContext context) => context.getInheritedWidgetOfExactType<KTvSettingsPaneScope>() != null;

  @override
  bool updateShouldNotify(KTvSettingsPaneScope oldWidget) => false;
}

/// The scrolling body of a pane: the slivers of a settings page, with room to
/// scroll the last row clear of the screen edge.
class KTvSettingsPaneBody extends StatefulWidget {
  const KTvSettingsPaneBody({super.key, required this.slivers});

  /// A plain list of rows and groups.
  KTvSettingsPaneBody.list({Key? key, required List<Widget> children})
    : this(
        key: key,
        slivers: [SliverList(delegate: SliverChildListDelegate(children))],
      );

  final List<Widget> slivers;

  @override
  State<KTvSettingsPaneBody> createState() => _KTvSettingsPaneBodyState();
}

class _KTvSettingsPaneBodyState extends State<KTvSettingsPaneBody> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: _controller,
      slivers: [
        ...widget.slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }
}

/// The TV settings page: "Configuración" over a list of sections (left) and
/// the selected section's rows (right).
///
/// D-pad: Up / Down in the list select a section once focus has rested
/// ([restDuration]); the page on the right is built only for the selected
/// section, and only then, so a run of keys costs nothing. Right or select
/// enters the rows, Left from a row returns to the list, Back goes rows ->
/// list -> out of settings.
///
/// Paint is flat: no blur, a transform and an opacity on the pane's arrival.
class KinoraTvSettings extends StatefulWidget {
  const KinoraTvSettings({
    super.key,
    required this.title,
    required this.sections,
    this.profileBuilder,
    this.restDuration = const Duration(milliseconds: 180),
  });

  final String title;
  final List<KTvSettingsSection> sections;

  /// The profile card between the title and the section list (none when null).
  final KTvSettingsProfileBuilder? profileBuilder;

  /// How long focus rests on a section before its page replaces the current one.
  final Duration restDuration;

  @override
  State<KinoraTvSettings> createState() => _KinoraTvSettingsState();
}

class _KinoraTvSettingsState extends State<KinoraTvSettings> {
  static const double _navWidth = 560;
  static const double _paneLeft = 740;

  final FocusScopeNode _pane = FocusScopeNode(debugLabel: 'ktv-settings-pane');
  final List<FocusNode> _navNodes = [];
  final FocusNode _profileNode = FocusNode(debugLabel: 'ktv-settings-profile');
  Timer? _rest;
  int _selected = 0;
  int _focused = 0;

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(KinoraTvSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
    final last = widget.sections.isEmpty ? 0 : widget.sections.length - 1;
    if (_selected > last || _focused > last) {
      // A pending commit pointed past the new end: drop it.
      _rest?.cancel();
      _rest = null;
      _selected = _selected.clamp(0, last);
      _focused = _focused.clamp(0, last);
    }
  }

  void _syncNodes() {
    while (_navNodes.length < widget.sections.length) {
      _navNodes.add(FocusNode(debugLabel: 'ktv-settings-nav[${_navNodes.length}]'));
    }
    while (_navNodes.length > widget.sections.length) {
      _navNodes.removeLast().dispose();
    }
  }

  @override
  void dispose() {
    _rest?.cancel();
    _pane.dispose();
    _profileNode.dispose();
    for (final node in _navNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onNavFocus(int index) {
    _focused = index;
    _rest?.cancel();
    if (index == _selected) return;
    _rest = Timer(widget.restDuration, _commit);
  }

  /// Shows the focused section's page now.
  void _commit() {
    _rest?.cancel();
    _rest = null;
    if (!mounted || _focused == _selected || _focused < 0 || _focused >= widget.sections.length) return;
    setState(() => _selected = _focused);
  }

  void _moveNav(int index, int delta) {
    final to = index + delta;
    if (to < 0) {
      // Above the first section: the profile card, when there is one.
      if (_profileNode.context != null) _profileNode.requestFocus();
      return;
    }
    if (to < _navNodes.length) _navNodes[to].requestFocus();
  }

  KeyEventResult _onProfileKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key.isDownKey) {
      if (_navNodes.isNotEmpty) _navNodes[_selected.clamp(0, _navNodes.length - 1)].requestFocus();
      return KeyEventResult.handled;
    }
    if (key.isRightKey) {
      _enterPane();
      return KeyEventResult.handled;
    }
    // The card is the top-left corner: Up and Left have nowhere to go.
    if (key.isUpKey || key.isLeftKey) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  void _enterPane([int tries = 0]) {
    if (tries == 0) _commit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final first = _pane.traversalDescendants.where((n) => n.canRequestFocus && n.context != null).firstOrNull;
      if (first != null) {
        first.requestFocus();
      } else if (tries < 60) {
        // A page that loads its rows (a future) is not focusable yet: keep
        // looking, a frame at a time, for about a second.
        _enterPane(tries + 1);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _leavePane() {
    if (_selected >= 0 && _selected < _navNodes.length) _navNodes[_selected].requestFocus();
  }

  KeyEventResult _onPaneKey(FocusNode node, KeyEvent event) {
    // Left, from a row that did not use it: back to the list.
    if (event.isActionable && event.logicalKey.isLeftKey) {
      _leavePane();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!event.logicalKey.isBackKey) return KeyEventResult.ignored;
    if (_pane.hasFocus && routeOf(context)?.isCurrent != false) {
      return handleBackKeyAction(event, _leavePane);
    }
    return handleBackKeyNavigation(context, event);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.sections.isEmpty) {
      return KTvCanvas(
        child: Scaffold(
          backgroundColor: KColors.bg,
          body: Padding(
            padding: const EdgeInsets.fromLTRB(KTv.padH, 52, KTv.padH, 0),
            child: Text(
              widget.title,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 52,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.5,
                color: KColors.text,
              ),
            ),
          ),
        ),
      );
    }
    final section = widget.sections[_selected.clamp(0, widget.sections.length - 1)];
    return KTvCanvas(
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: KColors.bg,
          body: Stack(
            children: [
              Positioned(
                left: KTv.padH,
                top: 52,
                width: _navWidth,
                height: 70,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 52,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.5,
                    color: KColors.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Semantics(header: true, child: Text(widget.title)),
                ),
              ),
              Positioned(
                left: KTv.padH,
                top: 150,
                width: _navWidth,
                bottom: 0,
                child: FocusScope(
                  debugLabel: 'ktv-settings-nav',
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 40),
                    child: Column(
                      children: [
                        if (widget.profileBuilder != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: widget.profileBuilder!(context, _profileNode, _onProfileKey),
                          ),
                        for (var i = 0; i < widget.sections.length; i++)
                          _NavItem(
                            key: ValueKey(widget.sections[i].id),
                            section: widget.sections[i],
                            node: _navNodes[i],
                            selected: i == _selected,
                            autofocus: i == 0,
                            onFocus: () => _onNavFocus(i),
                            onUp: () => _moveNav(i, -1),
                            onDown: () => _moveNav(i, 1),
                            onEnter: _enterPane,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: _paneLeft,
                top: 52,
                width: 1100,
                bottom: 0,
                child: FocusScope(
                  node: _pane,
                  onKeyEvent: _onPaneKey,
                  child: _PaneArrival(
                    key: ValueKey(section.id),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 70,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 30),
                            child: Text(
                              section.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: KColors.text,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: KTvSettingsPaneScope(
                            child: Material(
                              type: MaterialType.transparency,
                              child: Builder(builder: section.builder),
                            ),
                          ),
                        ),
                      ],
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

/// The pane arriving: 12 px up and a fade (a transform and an opacity).
class _PaneArrival extends StatefulWidget {
  const _PaneArrival({super.key, required this.child});

  final Widget child;

  @override
  State<_PaneArrival> createState() => _PaneArrivalState();
}

class _PaneArrivalState extends State<_PaneArrival> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KMotion.reduced(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) => Opacity(
          opacity: _t.value,
          child: Transform.translate(offset: Offset(0, 12 * (1 - _t.value)), child: child),
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    super.key,
    required this.section,
    required this.node,
    required this.selected,
    required this.autofocus,
    required this.onFocus,
    required this.onUp,
    required this.onDown,
    required this.onEnter,
  });

  final KTvSettingsSection section;
  final FocusNode node;
  final bool selected;
  final bool autofocus;
  final VoidCallback onFocus;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onEnter;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _focused = false;

  void _onFocusChange(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
    if (!focused) return;
    widget.onFocus();
    if (mounted) {
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: KMotion.d(context, const Duration(milliseconds: 120)),
        curve: Curves.easeOut,
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key.isUpKey) {
      widget.onUp();
      return KeyEventResult.handled;
    }
    if (key.isDownKey) {
      widget.onDown();
      return KeyEventResult.handled;
    }
    if (key.isRightKey) {
      widget.onEnter();
      return KeyEventResult.handled;
    }
    // The list is the left edge: Left has nowhere to go.
    if (key.isLeftKey) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final on = _focused;
    // Only focus is solid white; the open section is a translucent fill once focus is in the pane.
    final fg = on ? const Color(0xFF000000) : (widget.selected ? const Color(0xFFFFFFFF) : const Color(0xD9FFFFFF));
    final bg = on ? const Color(0xFFFFFFFF) : (widget.selected ? const Color(0x3DFFFFFF) : const Color(0x00000000));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: KTvFocusable(
        focusNode: widget.node,
        autofocus: widget.autofocus,
        ring: false,
        shadow: false,
        scrollIntoView: false,
        scale: 1.03,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        semanticLabel: widget.section.label,
        onSelect: widget.onEnter,
        onFocusChange: _onFocusChange,
        onKeyEvent: _onKey,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.all(Radius.circular(18))),
          child: Row(
            children: [
              // The section's coloured square, iOS Settings style.
              DecoratedBox(
                decoration: BoxDecoration(
                  color: KTvSettingsPane.iconColor(widget.section.id),
                  borderRadius: const BorderRadius.all(Radius.circular(11)),
                ),
                child: SizedBox.square(
                  dimension: 40,
                  child: Center(
                    child: AppIcon(widget.section.icon, size: 26, weight: 500, fill: 0, color: const Color(0xFFFFFFFF)),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Text(
                  widget.section.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w600, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
