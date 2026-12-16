import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/app_icon.dart';
import '../motion.dart';
import '../settings/tv_settings.dart';
import '../tokens.dart';
import 'geometry.dart';

/// The Kinora desktop settings (Ajustes.dc.html): "Ajustes" over two panes,
/// the categories in grouped cards on the left and the selected category's
/// page on the right, inline. The pages are the very same settings screens the
/// phone pushes ([KTvSettingsSection.builder]); hosted here they draw only
/// their rows (see [KTvSettingsPaneScope]). A row that opens a deeper page
/// pushes it inside the right pane, so the list stays put.
class KinoraDesktopSettings extends StatefulWidget {
  const KinoraDesktopSettings({super.key, required this.title, required this.sections, this.initial = 0});

  final String title;
  final List<KTvSettingsSection> sections;
  final int initial;

  /// Widest the category list grows.
  static const double navMaxWidth = 400;

  /// Gap between the panes.
  static const double paneGap = 24;

  /// Space left of the page content from the window edge, besides the sidebar.
  static const double edgeInset = 10;

  /// Below this much room for the page the two panes give way to one column:
  /// the list, then the chosen page over it with a back button.
  static const double minPaneWidth = 360;

  static _KinoraDesktopSettingsState? _current;

  /// Whether Back would close something inside the visible settings: a page
  /// open in the pane or, in the narrow single column, the page itself.
  static bool get canPopPane => _current?._canPop ?? false;

  /// Closes the topmost thing [canPopPane] reports. Returns whether it did.
  /// Wired into the profile navigator's back (the mouse back button) and the
  /// desktop Esc, ahead of leaving Settings.
  static Future<bool> maybePopPane() async => await _current?._popPane() ?? false;

  @override
  State<KinoraDesktopSettings> createState() => _KinoraDesktopSettingsState();
}

class _KinoraDesktopSettingsState extends State<KinoraDesktopSettings> {
  late String? _selected = widget.sections.isEmpty
      ? null
      : widget.sections[widget.initial.clamp(0, widget.sections.length - 1)].id;

  /// The mounted pane's page navigator (see [_PaneState]).
  GlobalKey<NavigatorState>? _paneNavigator;

  /// Single-column mode: the chosen page is open over the list.
  bool _pageOpen = false;
  bool _narrow = false;

  @override
  void initState() {
    super.initState();
    KinoraDesktopSettings._current = this;
  }

  @override
  void dispose() {
    if (identical(KinoraDesktopSettings._current, this)) KinoraDesktopSettings._current = null;
    super.dispose();
  }

  bool get _canPop {
    if (!mounted || !TickerMode.getValuesNotifier(context).value.enabled) return false;
    return (_paneNavigator?.currentState?.canPop() ?? false) || (_narrow && _pageOpen);
  }

  Future<bool> _popPane() async {
    if (!_canPop) return false;
    final navigator = _paneNavigator?.currentState;
    if (navigator != null && navigator.canPop()) return navigator.maybePop();
    setState(() => _pageOpen = false);
    return true;
  }

  KTvSettingsSection? get _section {
    if (widget.sections.isEmpty) return null;
    return widget.sections.where((s) => s.id == _selected).firstOrNull ?? widget.sections.first;
  }

  @override
  Widget build(BuildContext context) {
    final inset = kinoraSidebarInset(context);
    final width = MediaQuery.sizeOf(context).width;
    final area = width - inset;
    final navWidth = (area * 0.36).clamp(240.0, KinoraDesktopSettings.navMaxWidth).toDouble();
    final navLeft = inset + KinoraDesktopSettings.edgeInset;
    final paneLeft = navLeft + navWidth + KinoraDesktopSettings.paneGap;
    final narrow = width - paneLeft - 40 < KinoraDesktopSettings.minPaneWidth;
    _narrow = narrow;
    final showList = !narrow || !_pageOpen;
    final section = _section;
    final groups = <List<KTvSettingsSection>>[];
    for (final s in widget.sections) {
      if (groups.isEmpty || groups.last.first.group != s.group) groups.add([]);
      groups.last.add(s);
    }
    return ColoredBox(
      color: KColors.bg,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            if (showList)
              Positioned(
                left: navLeft + 10,
                top: 40,
                right: 40,
                height: 46,
                child: DefaultTextStyle.merge(
                  style: KText.largeTitle.copyWith(fontWeight: FontWeight.w800),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Semantics(header: true, child: Text(widget.title)),
                ),
              ),
            if (showList)
              Positioned(
                left: navLeft,
                // One column: the list takes the whole width.
                width: narrow ? null : navWidth,
                right: narrow ? 40 : null,
                top: 100,
                bottom: 0,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 30),
                  children: [
                    for (final group in groups) ...[
                      const SizedBox(height: 16),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xE61C1C1E),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x0DFFFFFF)),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Column(
                            children: [
                              for (var i = 0; i < group.length; i++)
                                _NavRow(
                                  section: group[i],
                                  selected: group[i].id == section?.id,
                                  last: i == group.length - 1,
                                  onTap: () => setState(() {
                                    _selected = group[i].id;
                                    _pageOpen = true;
                                  }),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (section != null && (!narrow || _pageOpen))
              Positioned(
                left: narrow ? navLeft : paneLeft,
                right: 40,
                top: narrow ? 40 : 100,
                bottom: 0,
                child: _Pane(
                  key: ValueKey(section.id),
                  section: section,
                  onMount: (key) => _paneNavigator = key,
                  onUnmount: (key) {
                    if (identical(_paneNavigator, key)) _paneNavigator = null;
                  },
                  onBack: narrow ? () => unawaited(_popPane()) : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavRow extends StatefulWidget {
  const _NavRow({required this.section, required this.selected, required this.last, required this.onTap});

  final KTvSettingsSection section;
  final bool selected;
  final bool last;
  final VoidCallback onTap;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.section;
    final fill = widget.selected
        ? const Color(0x1AFFFFFF)
        : _hover
        ? const Color(0x0DFFFFFF)
        : const Color(0x00FFFFFF);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: s.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: KMotion.d(context, const Duration(milliseconds: 120)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: fill,
              border: widget.last ? null : const Border(bottom: BorderSide(color: Color(0x0FFFFFFF))),
            ),
            child: Row(
              children: [
                AppIcon(s.icon, size: 18, weight: 500, fill: 0, color: KColors.text),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: KColors.text,
                        ),
                      ),
                      if (s.subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            s.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: Color(0x99EBEBF5)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const AppIcon(Icons.chevron_right_rounded, size: 14, weight: 600, color: Color(0x73EBEBF5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The right pane: the category's title and its page in a navigator of its
/// own, so deeper pages open inside the pane and Back returns to the rows.
class _Pane extends StatefulWidget {
  const _Pane({super.key, required this.section, required this.onMount, required this.onUnmount, this.onBack});

  final KTvSettingsSection section;
  final ValueChanged<GlobalKey<NavigatorState>> onMount;
  final ValueChanged<GlobalKey<NavigatorState>> onUnmount;

  /// Single column: a back button over the page's title.
  final VoidCallback? onBack;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> {
  // Its own key per pane: a new category must not inherit the old one's pages.
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.onMount(_navigator);
  }

  @override
  void dispose() {
    widget.onUnmount(_navigator);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final mq = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // The pane is its own page: pages inside lay out on its real width,
        // with no sidebar to clear.
        final paneMq = mq.copyWith(
          size: Size(box.maxWidth, mq.size.height),
          padding: mq.padding.copyWith(left: 0, right: 0, top: 0),
          viewPadding: mq.viewPadding.copyWith(left: 0, right: 0, top: 0),
        );
        return MediaQuery(
          data: paneMq,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(widget.onBack == null ? 4 : 0, 18, 0, 6),
                child: Row(
                  children: [
                    if (widget.onBack != null)
                      IconButton(
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        onPressed: widget.onBack,
                        icon: const AppIcon(Icons.arrow_back_rounded, size: 22, color: KColors.text),
                      ),
                    Expanded(
                      child: Text(
                        section.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KText.title.copyWith(fontSize: 22),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Navigator(
                  key: _navigator,
                  onGenerateRoute: (_) => PageRouteBuilder<void>(
                    pageBuilder: (context, _, _) => KTvSettingsPaneScope(
                      child: Material(
                        type: MaterialType.transparency,
                        child: Builder(builder: section.builder),
                      ),
                    ),
                    transitionDuration: Duration.zero,
                    reverseTransitionDuration: Duration.zero,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
