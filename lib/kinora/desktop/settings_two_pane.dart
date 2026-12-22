import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../phone_layout.dart';
import '../settings/settings_style.dart';
import '../settings/tv_settings.dart';
import '../tokens.dart';
import 'geometry.dart';

/// Lets the page that hosts [KinoraDesktopSettings] choose its category from
/// outside (a page that was open in the single column when the tablet turned).
class KinoraSettingsController extends ChangeNotifier {
  String? _requested;

  /// The last category asked for.
  String? get requested => _requested;

  void select(String id) {
    _requested = id;
    notifyListeners();
  }
}

/// The Kinora desktop settings (Ajustes.dc.html): "Ajustes" over two panes,
/// the categories in grouped cards on the left and the selected category's
/// page on the right, inline. The pages are the very same settings screens the
/// phone pushes ([KTvSettingsSection.builder]); hosted here they draw only
/// their rows (see [KTvSettingsPaneScope]). A row that opens a deeper page
/// pushes it inside the right pane, so the list stays put.
class KinoraDesktopSettings extends StatefulWidget {
  const KinoraDesktopSettings({
    super.key,
    required this.title,
    required this.sections,
    this.initial = 0,
    this.tablet = false,
    this.initialId,
    this.onOpened,
    this.listHeader,
    this.controller,
  });

  final String title;
  final List<KTvSettingsSection> sections;
  final int initial;

  /// Tablet in landscape instead of the desktop window: a glass back button
  /// and the large title as the phone pages have them, touch-sized rows with
  /// no hover state, and the page in a readable column. The page is a route
  /// of the app, so Back first closes what is open in the pane.
  final bool tablet;

  /// The category shown first (over [initial]).
  final String? initialId;

  /// A category was chosen by the user (not the first one, shown by default).
  final ValueChanged<String>? onOpened;

  /// Above the category groups (the profile card), tablet only.
  final Widget? listHeader;

  final KinoraSettingsController? controller;

  /// Tablet layout: the two panes need a window this wide.
  static const double tabletMinWidth = 900;

  /// Widest cards of the page in the tablet right pane.
  static const double tabletPageMaxWidth = 780;

  /// Space between the list and the page's cards on a tablet (the page's own
  /// 16 px margin included).
  static const double tabletPaneGap = 28;

  /// Widest category list on a tablet.
  static const double tabletNavMaxWidth = 360;

  /// Whether Settings is shown as two columns: a tablet held landscape with
  /// room for both (split screen and Stage Manager windows that are narrower,
  /// or portrait, keep the single column).
  static bool tabletTwoPane(BuildContext context) =>
      kinoraTabletLandscape(context) && !kinoraDesktop(context) && MediaQuery.sizeOf(context).width >= tabletMinWidth;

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
      : widget.sections.any((s) => s.id == widget.initialId)
      ? widget.initialId
      : widget.sections[widget.initial.clamp(0, widget.sections.length - 1)].id;

  /// Tablet: whether the pane's navigator has a page above its first.
  final ValueNotifier<bool> _paneCanPop = ValueNotifier(false);

  /// The mounted pane's page navigator (see [_PaneState]).
  GlobalKey<NavigatorState>? _paneNavigator;

  /// Single-column mode: the chosen page is open over the list.
  bool _pageOpen = false;
  bool _narrow = false;

  @override
  void initState() {
    super.initState();
    KinoraDesktopSettings._current = this;
    widget.controller?.addListener(_onRequested);
  }

  @override
  void didUpdateWidget(KinoraDesktopSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onRequested);
      widget.controller?.addListener(_onRequested);
    }
  }

  void _onRequested() {
    final id = widget.controller?.requested;
    if (id == null || !widget.sections.any((s) => s.id == id)) return;
    _paneCanPop.value = false;
    setState(() {
      _selected = id;
      _pageOpen = true;
    });
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onRequested);
    _paneCanPop.dispose();
    if (identical(KinoraDesktopSettings._current, this)) KinoraDesktopSettings._current = null;
    super.dispose();
  }

  void _choose(KTvSettingsSection s) {
    if (widget.tablet && _selected == s.id) {
      // The open category again: back to its first page.
      _paneNavigator?.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    _paneCanPop.value = false;
    setState(() {
      _selected = s.id;
      _pageOpen = true;
    });
    widget.onOpened?.call(s.id);
  }

  Widget _buildTablet(BuildContext context, List<List<KTvSettingsSection>> groups, KTvSettingsSection? section) {
    final mq = MediaQuery.of(context);
    final width = mq.size.width;
    final left = mq.padding.left + KSpace.screenH;
    final right = mq.padding.right + KSpace.screenH;
    final barTop = mq.padding.top + 6;
    final titleTop = barTop + 60;
    // The list sits under the title, the page beside it from the same line.
    final bodyTop = titleTop + 34 * 1.1 * mq.textScaler.scale(1) + 14;
    final navWidth = ((width - left - right) * 0.34).clamp(280.0, KinoraDesktopSettings.tabletNavMaxWidth).toDouble();
    final paneLeft = left + navWidth + KinoraDesktopSettings.tabletPaneGap - KSettings.groupMarginH;
    final body = SizedBox.expand(
      child: ColoredBox(
        color: KColors.bg,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned(
                left: left - 2,
                top: barTop,
                child: const FlatGlassScope(child: KGlassBackButton()),
              ),
              Positioned(
                left: left,
                right: right,
                top: titleTop,
                child: Semantics(
                  header: true,
                  child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: KText.largeTitle),
                ),
              ),
              Positioned(
                left: left,
                width: navWidth,
                top: bodyTop,
                bottom: 0,
                child: ListView(
                  padding: EdgeInsets.only(bottom: mq.padding.bottom + 30),
                  children: [
                    if (widget.listHeader != null) ...[widget.listHeader!, const SizedBox(height: 12)],
                    for (final group in groups) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: KSettings.groupFill,
                          borderRadius: BorderRadius.circular(KSettings.groupRadius),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(KSettings.groupRadius),
                          child: Column(
                            children: [
                              for (var i = 0; i < group.length; i++)
                                _NavRow(
                                  section: group[i],
                                  selected: group[i].id == section?.id,
                                  last: i == group.length - 1,
                                  tablet: true,
                                  onTap: () => _choose(group[i]),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
              ),
              if (section != null)
                Positioned(
                  left: paneLeft,
                  // The cards (16 px inside the page) end on the page margin.
                  right: right - KSettings.groupMarginH,
                  top: bodyTop - 10,
                  bottom: 0,
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: KinoraDesktopSettings.tabletPageMaxWidth + 2 * KSettings.groupMarginH,
                      ),
                      child: _Pane(
                        key: ValueKey(section.id),
                        section: section,
                        tablet: true,
                        onMount: (key) => _paneNavigator = key,
                        onUnmount: (key) {
                          if (identical(_paneNavigator, key)) _paneNavigator = null;
                        },
                        onDepth: (deeper) => _paneCanPop.value = deeper,
                      ),
                    ),
                  ),
                ),
              // A page open in the pane: a swipe from the screen's left edge
              // closes it first (the route's own swipe would leave Settings).
              ValueListenableBuilder<bool>(
                valueListenable: _paneCanPop,
                builder: (context, deeper, _) => deeper
                    ? Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 28,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragEnd: (d) {
                            if ((d.primaryVelocity ?? 0) > 250) unawaited(_popPane());
                          },
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _paneCanPop,
      builder: (context, deeper, child) => PopScope(
        canPop: !deeper,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_popPane());
        },
        child: child!,
      ),
      child: body,
    );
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
    if (widget.tablet) {
      _narrow = false;
      final tabletGroups = <List<KTvSettingsSection>>[];
      for (final s in widget.sections) {
        if (tabletGroups.isEmpty || tabletGroups.last.first.group != s.group) tabletGroups.add([]);
        tabletGroups.last.add(s);
      }
      return _buildTablet(context, tabletGroups, _section);
    }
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
                                  onTap: () => _choose(group[i]),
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
  const _NavRow({
    required this.section,
    required this.selected,
    required this.last,
    required this.onTap,
    this.tablet = false,
  });

  /// Touch rows: at least 52 px, no hover state, no chevron.
  final bool tablet;

  final KTvSettingsSection section;
  final bool selected;
  final bool last;
  final VoidCallback onTap;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hover = false;

  Widget _tabletRow(BuildContext context, KTvSettingsSection s) {
    return Semantics(
      button: true,
      selected: widget.selected,
      label: s.label,
      excludeSemantics: true,
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: KMotion.d(context, const Duration(milliseconds: 120)),
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: KSettings.rowPaddingH, vertical: 10),
            decoration: BoxDecoration(
              color: widget.selected ? const Color(0x24FFFFFF) : const Color(0x00FFFFFF),
              border: widget.last ? null : const Border(bottom: BorderSide(color: KSettings.separator, width: 0.5)),
            ),
            child: Row(
              children: [
                SettingsIconBadge(icon: s.icon),
                const SizedBox(width: KSettings.iconGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(s.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: KSettings.title),
                      if (s.subtitle != null)
                        Text(s.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: KSettings.subtitle),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.section;
    if (widget.tablet) return _tabletRow(context, s);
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
  const _Pane({
    super.key,
    required this.section,
    required this.onMount,
    required this.onUnmount,
    this.onBack,
    this.tablet = false,
    this.onDepth,
  });

  /// Tablet: the page's title is its 22 pt header with no top gap, and
  /// [onDepth] hears whether a page is open above the first.
  final bool tablet;
  final ValueChanged<bool>? onDepth;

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
  late final _Depth _depth = _Depth((deeper) => widget.onDepth?.call(deeper));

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
                padding: EdgeInsets.fromLTRB(
                  widget.tablet ? KSettings.groupMarginH : (widget.onBack == null ? 4 : 0),
                  widget.tablet ? 0 : 18,
                  0,
                  6,
                ),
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
                  observers: widget.tablet ? [_depth] : const [],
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

/// Tells whether the pane's navigator has a page above its first.
class _Depth extends NavigatorObserver {
  _Depth(this.onChange);

  final ValueChanged<bool> onChange;

  void _report() {
    final nav = navigator;
    if (nav == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator != null) onChange(navigator!.canPop());
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _report();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _report();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _report();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _report();
}
