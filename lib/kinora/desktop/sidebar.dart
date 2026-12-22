import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../widgets/app_icon.dart';
import '../glass.dart';
import '../motion.dart';
import '../splash/kinora_logo.dart';
import '../tokens.dart';
import 'desktop_search.dart';
import 'geometry.dart';
import 'hover.dart';

/// A destination of [KinoraSidebar] (Inicio, Películas, Series, TV en vivo…).
@immutable
class KinoraSidebarItem {
  const KinoraSidebarItem({required this.id, required this.icon, required this.label});

  /// Identity handed back to [KinoraSidebar.onSelectItem].
  final String id;

  /// Material Symbols glyph; outlined when idle, filled when selected.
  final IconData icon;
  final String label;
}

/// A library listed under the sidebar's "Bibliotecas" heading.
@immutable
class KinoraSidebarLibrary {
  const KinoraSidebarLibrary({required this.id, required this.title, required this.icon, this.thumbnail});

  final String id;
  final String title;

  /// Glyph on the thumbnail when there is no [thumbnail].
  final IconData icon;

  /// Artwork for the 26 px thumbnail, when the library has any.
  final ImageProvider? thumbnail;
}

/// The Kinora desktop app's floating Liquid Glass sidebar: collapse button,
/// the K and wordmark, a search field, the main destinations, the user's
/// libraries and, at the bottom, the profile with a settings button.
///
/// Real backdrop glass: it floats over the full-bleed hero. [collapsed] folds
/// it to a [KDesktop.railWidth] icon rail (animated). With
/// [reserveLightsRow] (macOS) the top [KDesktop.lightsRow] px are left empty
/// for the native traffic lights.
///
/// Stateless about navigation: the owner says what is selected and handles
/// the callbacks. Every control takes mouse (hover, pointer cursor) and
/// keyboard (Tab, Enter / Space).
class KinoraSidebar extends StatelessWidget {
  const KinoraSidebar({
    super.key,
    required this.collapsed,
    required this.onToggleCollapsed,
    required this.items,
    required this.onSelectItem,
    required this.onSearch,
    required this.onSettings,
    required this.avatar,
    required this.profileName,
    required this.searchLabel,
    required this.librariesLabel,
    required this.settingsLabel,
    required this.collapseLabel,
    required this.expandLabel,
    this.selectedItemId,
    this.libraries = const [],
    this.selectedLibraryId,
    this.onSelectLibrary,
    this.searchSelected = false,
    this.search,
    this.onExpandForSearch,
    this.clearLabel = '',
    this.settingsSelected = false,
    this.profileSubtitle,
    this.onProfile,
    this.searchHint = '',
    this.reserveLightsRow = false,
  });

  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final List<KinoraSidebarItem> items;
  final String? selectedItemId;
  final ValueChanged<String> onSelectItem;
  final List<KinoraSidebarLibrary> libraries;
  final String? selectedLibraryId;
  final ValueChanged<String>? onSelectLibrary;

  /// Null hides the search field (offline: there is no Search).
  final VoidCallback? onSearch;
  final bool searchSelected;

  /// A real text field in place of the search button: typed here, shown on the
  /// Search page. When set, [onSearch] is what the rail's icon does when the
  /// sidebar cannot unfold (a narrow window); otherwise the rail's icon calls
  /// [onExpandForSearch] and the field takes the focus once it is there.
  final KinoraDesktopSearch? search;
  final VoidCallback? onExpandForSearch;
  final String clearLabel;

  /// Null hides the settings buttons.
  final VoidCallback? onSettings;
  final bool settingsSelected;

  /// The profile picture (a circle the sidebar sizes to 34 px).
  final Widget avatar;
  final String profileName;
  final String? profileSubtitle;
  final VoidCallback? onProfile;

  /// Keyboard hint inside the search field: "⌘K" / "Ctrl K".
  final String searchHint;
  final bool reserveLightsRow;

  final String searchLabel;
  final String librariesLabel;
  final String settingsLabel;
  final String collapseLabel;
  final String expandLabel;

  static const Color _muted = Color(0x99EBEBF5); // rgba(235,235,245,.6)
  static const Color _faint = Color(0x80EBEBF5); // rgba(235,235,245,.5)

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        container: true,
        label: 'Kinora',
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: collapsed ? 1 : 0),
              duration: KMotion.d(context, const Duration(milliseconds: 260)),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                final width = KDesktop.width + (KDesktop.railWidth - KDesktop.width) * t;
                // The labels are laid out at the expanded width and clipped by
                // the narrowing glass, fading out in the first half of the fold.
                final labelOpacity = (1 - t * 2).clamp(0.0, 1.0);
                final railOpacity = ((t - 0.5) * 2).clamp(0.0, 1.0);
                return SizedBox(
                  width: width,
                  height: height,
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(KDesktop.radius),
                    blur: 34,
                    saturation: 1.9,
                    tint: const Color(0x6B1C1C20), // rgba(28,28,32,.42)
                    stableBackdropBounds: true,
                    backdropCoverage: BackdropCoverage(Rect.fromLTWH(0, 0, KDesktop.width, height)),
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: rtl ? Alignment.centerRight : Alignment.centerLeft,
                        minWidth: KDesktop.width,
                        maxWidth: KDesktop.width,
                        child: _content(context, t, labelOpacity, railOpacity),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// The sidebar at its expanded width, with every label faded by
  /// [labelOpacity] and the rail-only parts by [railOpacity]. [t] is the fold
  /// (0 expanded, 1 rail): rows centre their icon on the rail's axis by
  /// sliding.
  Widget _content(BuildContext context, double t, double labelOpacity, double railOpacity) {
    // The icon column sits at x = 10 + 13 (row padding) when expanded; on the
    // rail the icons are centred in the 68 px glass.
    final lightsShown = reserveLightsRow;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lightsShown)
            SizedBox(
              height: KDesktop.lightsRow,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Opacity(
                  opacity: labelOpacity,
                  child: IgnorePointer(
                    ignoring: labelOpacity < 0.5,
                    child: _IconButton(
                      icon: Symbols.left_panel_close_rounded,
                      label: collapseLabel,
                      onTap: onToggleCollapsed,
                    ),
                  ),
                ),
              ),
            ),
          _brand(context, t, labelOpacity),
          if (search != null)
            _SearchInput(
              t: t,
              labelOpacity: labelOpacity,
              search: search!,
              label: searchLabel,
              hint: searchHint,
              clearLabel: clearLabel,
              onRailTap: () {
                // A window under the auto-fold width cannot unfold the rail:
                // Search opens as a page with its own field then.
                if (MediaQuery.sizeOf(context).width < KDesktop.autoCollapseWidth) {
                  onSearch?.call();
                } else {
                  search!.focusWhenMounted();
                  (onExpandForSearch ?? onToggleCollapsed).call();
                }
              },
            )
          else if (onSearch != null)
            _SearchField(
              t: t,
              labelOpacity: labelOpacity,
              label: searchLabel,
              hint: searchHint,
              selected: searchSelected,
              onTap: onSearch!,
            ),
          const SizedBox(height: 14),
          for (final item in items)
            _NavRow(
              t: t,
              labelOpacity: labelOpacity,
              icon: item.icon,
              label: item.label,
              selected: item.id == selectedItemId,
              onTap: () => onSelectItem(item.id),
            ),
          if (libraries.isNotEmpty) ...[
            SizedBox(
              height: 40,
              child: Stack(
                children: [
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 8,
                    child: Opacity(
                      opacity: labelOpacity,
                      child: Text(
                        librariesLabel,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _faint,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 19,
                    child: Opacity(
                      opacity: railOpacity,
                      child: Center(
                        child: Container(width: 28 * railOpacity, height: 1, color: const Color(0x24FFFFFF)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final lib in libraries)
                    _LibraryRow(
                      t: t,
                      labelOpacity: labelOpacity,
                      library: lib,
                      selected: lib.id == selectedLibraryId,
                      onTap: () => onSelectLibrary?.call(lib.id),
                    ),
                ],
              ),
            ),
          ] else
            const Spacer(),
          if (onSettings != null) _railSettings(t, railOpacity),
          _profile(context, t, labelOpacity),
        ],
      ),
    );
  }

  Widget _brand(BuildContext context, double t, double labelOpacity) {
    // The K is the expand button on the rail (the collapse button is hidden
    // there) and a plain mark when the sidebar is open.
    final mark = SizedBox.square(dimension: 26, child: CustomPaint(painter: _MarkPainter()));
    final wordmark = Opacity(
      opacity: labelOpacity,
      child: const Text(
        'Kinora',
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: KColors.text,
        ),
      ),
    );
    final row = SizedBox(
      height: 26,
      child: Row(
        children: [
          // Slides from the row's start inset (8 + 10 → the K's left edge) to
          // the rail's centre.
          SizedBox(width: _lerp(8, (KDesktop.railWidth - 20 - 26) / 2, t)),
          mark,
          const SizedBox(width: 10),
          wordmark,
          // Without the macOS lights row the collapse button lives here, at
          // the end of the brand row (the K expands the rail again).
          if (!reserveLightsRow) ...[
            const Spacer(),
            Opacity(
              opacity: labelOpacity,
              child: IgnorePointer(
                ignoring: labelOpacity < 0.5,
                child: _IconButton(
                  icon: Symbols.left_panel_close_rounded,
                  label: collapseLabel,
                  onTap: onToggleCollapsed,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 18),
      child: Tooltip(
        message: collapsed ? expandLabel : '',
        child: MouseRegion(
          cursor: collapsed ? SystemMouseCursors.click : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: collapsed ? onToggleCollapsed : null,
            child: row,
          ),
        ),
      ),
    );
  }

  /// Settings on the rail, where the profile row has no room for its button:
  /// a row of its own above the avatar that grows in as the sidebar folds.
  Widget _railSettings(double t, double railOpacity) {
    const height = 45.0;
    if (t == 0) return const SizedBox.shrink();
    return ClipRect(
      child: SizedBox(
        height: height * t,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: Opacity(
            opacity: railOpacity,
            child: IgnorePointer(
              ignoring: railOpacity < 0.5,
              child: _NavRow(
                t: t,
                labelOpacity: 0,
                icon: Symbols.settings_rounded,
                label: settingsLabel,
                selected: settingsSelected,
                onTap: onSettings!,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _profile(BuildContext context, double t, double labelOpacity) {
    final avatarBox = SizedBox.square(
      dimension: 34,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          border: Border.fromBorderSide(BorderSide(color: Color(0x40FFFFFF))),
        ),
        child: ClipOval(child: avatar),
      ),
    );
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          SizedBox(width: _lerp(6, (KDesktop.railWidth - 20 - 34) / 2, t)),
          KDesktopHover(
            enabled: onProfile != null,
            onTap: onProfile,
            semanticLabel: profileName,
            builder: (hovered) => avatarBox,
          ),
          Expanded(
            child: Opacity(
              opacity: labelOpacity,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: KColors.text,
                      ),
                    ),
                    if (profileSubtitle != null)
                      Text(
                        profileSubtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: _muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (onSettings != null)
            IgnorePointer(
              ignoring: labelOpacity < 0.5,
              child: Opacity(
                opacity: labelOpacity,
                child: _IconButton(
                  icon: Symbols.settings_rounded,
                  label: settingsLabel,
                  onTap: onSettings!,
                  circle: true,
                  selected: settingsSelected,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// The K mark.
class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(KinoraLogoPath.fitted(Offset.zero & size), Paint()..color = KColors.text);
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}

/// The glass capsule behind the selected row (the tab bar's active pill).
const Color _pillFill = Color(0x29FFFFFF); // rgba(255,255,255,.16)
const Color _pillEdge = Color(0x14FFFFFF);
const Color _hoverFill = Color(0x14FFFFFF); // rgba(255,255,255,.08)

Decoration _rowDecoration({required bool selected, required bool hovered}) {
  if (selected) {
    return const ShapeDecoration(
      color: _pillFill,
      shape: StadiumBorder(side: BorderSide(color: _pillEdge, width: 1)),
      shadows: [BoxShadow(color: Color(0x38FFFFFF), blurRadius: 0, offset: Offset(0, 1), spreadRadius: -1)],
    );
  }
  return ShapeDecoration(color: hovered ? _hoverFill : const Color(0x00FFFFFF), shape: const StadiumBorder());
}

/// A main destination: 42 px capsule, 20 px glyph, 15 px label.
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.t,
    required this.labelOpacity,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final double t;
  final double labelOpacity;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Tooltip(
        message: t > 0.9 ? label : '',
        waitDuration: const Duration(milliseconds: 400),
        child: KDesktopHover(
          onTap: onTap,
          semanticLabel: label,
          selected: selected,
          builder: (hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 42,
            decoration: _rowDecoration(selected: selected, hovered: hovered),
            child: Row(
              children: [
                SizedBox(width: KinoraSidebar._lerp(13, (KDesktop.railWidth - 20 - 20) / 2, t)),
                AppIcon(
                  icon,
                  size: 20,
                  fill: selected ? 1 : 0,
                  weight: selected ? 600 : 500,
                  color: selected ? KColors.text : const Color(0xDBFFFFFF),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Opacity(
                    opacity: labelOpacity,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? KColors.text : const Color(0xDBFFFFFF),
                      ),
                    ),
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

/// A library: 40 px capsule, 26 px thumbnail, 14 px title.
class _LibraryRow extends StatelessWidget {
  const _LibraryRow({
    required this.t,
    required this.labelOpacity,
    required this.library,
    required this.selected,
    required this.onTap,
  });

  final double t;
  final double labelOpacity;
  final KinoraSidebarLibrary library;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumb = SizedBox.square(
      dimension: 26,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: library.thumbnail != null
            ? Image(image: library.thumbnail!, fit: BoxFit.cover)
            : DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF3A3A40), Color(0xFF1E1E22)],
                  ),
                ),
                child: Center(
                  child: AppIcon(library.icon, size: 15, fill: 1, weight: 500, color: const Color(0xCCFFFFFF)),
                ),
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Tooltip(
        message: t > 0.9 ? library.title : '',
        waitDuration: const Duration(milliseconds: 400),
        child: KDesktopHover(
          onTap: onTap,
          semanticLabel: library.title,
          selected: selected,
          builder: (hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 40,
            decoration: _rowDecoration(selected: selected, hovered: hovered),
            child: Row(
              children: [
                SizedBox(width: KinoraSidebar._lerp(9, (KDesktop.railWidth - 20 - 26) / 2, t)),
                thumb,
                const SizedBox(width: 12),
                Expanded(
                  child: Opacity(
                    opacity: labelOpacity,
                    child: Text(
                      library.title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? KColors.text : const Color(0xDBFFFFFF),
                      ),
                    ),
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

/// The search field: a 38 px capsule that opens Search (it is a button, not a
/// text field: typing happens on the Search screen).
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.t,
    required this.labelOpacity,
    required this.label,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final double t;
  final double labelOpacity;
  final String label;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: t > 0.9 ? label : '',
      waitDuration: const Duration(milliseconds: 400),
      child: KDesktopHover(
        onTap: onTap,
        semanticLabel: label,
        selected: selected,
        builder: (hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 38,
          decoration: ShapeDecoration(
            color: selected
                ? const Color(0x29FFFFFF)
                : hovered
                ? const Color(0x1AFFFFFF)
                : const Color(0x17FFFFFF), // rgba(255,255,255,.09)
            shape: const StadiumBorder(side: BorderSide(color: Color(0x14FFFFFF))),
          ),
          child: Row(
            children: [
              SizedBox(width: KinoraSidebar._lerp(12, (KDesktop.railWidth - 20 - 16) / 2, t)),
              const AppIcon(Symbols.search_rounded, size: 17, fill: 0, weight: 600, color: KinoraSidebar._muted),
              const SizedBox(width: 8),
              Expanded(
                child: Opacity(
                  opacity: labelOpacity,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: KinoraSidebar._muted),
                  ),
                ),
              ),
              if (hint.isNotEmpty)
                Opacity(
                  opacity: labelOpacity,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      hint,
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: KinoraSidebar._muted,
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

/// The search field: the same 38 px capsule, a real text field. Focused it is
/// lighter with a white ring; with text it shows a clear button. On the rail it
/// is the search glyph alone (a button: the field needs the width).
class _SearchInput extends StatefulWidget {
  const _SearchInput({
    required this.t,
    required this.labelOpacity,
    required this.search,
    required this.label,
    required this.hint,
    required this.clearLabel,
    required this.onRailTap,
  });

  final double t;
  final double labelOpacity;
  final KinoraDesktopSearch search;
  final String label;
  final String hint;
  final String clearLabel;
  final VoidCallback onRailTap;

  @override
  State<_SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<_SearchInput> {
  bool _hovered = false;

  late final KinoraDesktopSearch _search = widget.search;

  @override
  void initState() {
    super.initState();
    if (widget.search.consumePendingFocus()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.search.focusField();
      });
    }
  }

  bool _registered = false;

  void _register(bool shown) {
    if (shown == _registered) return;
    _registered = shown;
    _search.sidebarFieldMounted(shown);
  }

  @override
  void dispose() {
    _register(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    _register(t <= 0.5);
    if (t > 0.5) {
      // The rail: only the glyph, as a button.
      return _SearchField(
        t: t,
        labelOpacity: widget.labelOpacity,
        label: widget.label,
        hint: '',
        selected: false,
        onTap: widget.onRailTap,
      );
    }
    final search = widget.search;
    return Opacity(
      opacity: widget.labelOpacity.clamp(0.0, 1.0),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ListenableBuilder(
          listenable: Listenable.merge([search.focus, search.text]),
          builder: (context, _) {
            final focused = search.focus.hasFocus;
            final hasText = search.text.text.isNotEmpty;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => search.focusField(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 38,
                decoration: ShapeDecoration(
                  color: focused
                      ? const Color(0x29FFFFFF)
                      : _hovered
                      ? const Color(0x1AFFFFFF)
                      : const Color(0x17FFFFFF),
                  shape: StadiumBorder(
                    side: focused
                        ? const BorderSide(color: Color(0xE6FFFFFF), width: 1.5)
                        : const BorderSide(color: Color(0x14FFFFFF)),
                  ),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    const AppIcon(Symbols.search_rounded, size: 17, fill: 0, weight: 600, color: KinoraSidebar._muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        textField: true,
                        label: widget.label,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextField(
                            controller: search.text,
                            focusNode: search.focus,
                            textInputAction: TextInputAction.search,
                            // Keep the focus on Enter: the field is where the next query goes.
                            onEditingComplete: () {},
                            onSubmitted: (_) => search.onSubmit?.call(),
                            cursorColor: KColors.text,
                            cursorHeight: 16,
                            maxLines: 1,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: KColors.text),
                            decoration: InputDecoration(
                              isCollapsed: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              hintText: widget.label,
                              hintStyle: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: KinoraSidebar._muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasText)
                      Semantics(
                        button: true,
                        label: widget.clearLabel,
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: search.clear,
                          child: const SizedBox(
                            width: 32,
                            height: 38,
                            child: Center(
                              child: Icon(Symbols.cancel_rounded, size: 17, fill: 1, color: KinoraSidebar._muted),
                            ),
                          ),
                        ),
                      )
                    else if (widget.hint.isNotEmpty && !focused)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          widget.hint,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: KinoraSidebar._muted,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A 28 px square glyph button (collapse) or 34 px circle (settings).
class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.circle = false,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool circle;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = circle ? 34.0 : 28.0;
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 400),
      child: KDesktopHover(
        onTap: onTap,
        semanticLabel: label,
        selected: selected,
        builder: (hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: circle ? null : BorderRadius.circular(8),
            color: selected
                ? const Color(0x29FFFFFF)
                : hovered
                ? const Color(0x1FFFFFFF)
                : circle
                ? const Color(0x14FFFFFF)
                : const Color(0x00FFFFFF),
          ),
          child: Center(
            child: AppIcon(
              icon,
              size: circle ? 19 : 18,
              fill: 0,
              weight: 500,
              color: circle ? KColors.text : KinoraSidebar._muted,
            ),
          ),
        ),
      ),
    );
  }
}
