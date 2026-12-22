import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The desktop sidebar's search field and what drives it.
///
/// One [TextEditingController] and one [FocusNode] shared by the sidebar field
/// and the Search page, so a key press repaints only those two (the shell, the
/// sidebar and the page around them are never rebuilt for it). The shell
/// listens to two edges only: the first character ([onEngage], show the
/// results page) and the field going empty again ([onDisengage], back to where
/// the user was).
class KinoraDesktopSearch {
  KinoraDesktopSearch() {
    text.addListener(_onText);
  }

  final TextEditingController text = TextEditingController();

  /// Keys are read on the node itself: the text field's own shortcuts (arrow
  /// down moves its caret) sit between it and any ancestor.
  late final FocusNode focus = FocusNode(debugLabel: 'KinoraSidebarSearch', onKeyEvent: onKey);

  /// The field went from empty to a query.
  VoidCallback? onEngage;

  /// The field went from a query to empty (not for [clearSilently]).
  VoidCallback? onDisengage;

  /// Enter in the field.
  VoidCallback? onSubmit;

  /// Arrow Down in the field: hand the focus to the first result. Returns
  /// whether there was one.
  bool Function()? onFocusResults;

  /// Esc on an empty field: the focus leaves it (to the page).
  VoidCallback? onLeave;

  /// Whether the sidebar's text field is on screen (it is not on the rail): the
  /// Search page draws its own then.
  final ValueNotifier<bool> sidebarFieldShown = ValueNotifier<bool>(false);
  int _fieldMounts = 0;
  bool _disposed = false;

  /// The sidebar field mounted / went away. Published after the frame: both
  /// happen while the tree is being built or torn down.
  void sidebarFieldMounted(bool mounted) {
    _fieldMounts += mounted ? 1 : -1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) sidebarFieldShown.value = _fieldMounts > 0;
    });
  }

  bool _had = false;
  bool _silent = false;
  bool _pendingFocus = false;

  /// Whether there is a query (whitespace only is none).
  bool get hasQuery => text.text.trim().isNotEmpty;

  void _onText() {
    final has = hasQuery;
    if (has == _had) return;
    _had = has;
    if (_silent) return;
    if (has) {
      onEngage?.call();
    } else {
      onDisengage?.call();
    }
  }

  /// Empties the field without telling the shell (it is already leaving).
  void clearSilently() {
    if (text.text.isEmpty) return;
    _silent = true;
    try {
      text.clear();
    } finally {
      _silent = false;
    }
  }

  /// Clear button / Esc: empty it and keep the focus in the field.
  void clear() {
    text.clear();
    focus.requestFocus();
  }

  /// Focus the field; with [select] its text is selected (Ctrl/Cmd+F).
  void focusField({bool select = false}) {
    if (!focus.hasFocus) focus.requestFocus();
    if (select && text.text.isNotEmpty) {
      text.selection = TextSelection(baseOffset: 0, extentOffset: text.text.length);
    }
  }

  /// The field is not on screen yet (the rail is unfolding): focus it as soon
  /// as it mounts.
  void focusWhenMounted() => _pendingFocus = true;

  bool consumePendingFocus() {
    final pending = _pendingFocus;
    _pendingFocus = false;
    return pending;
  }

  /// Key handling of the field. IME: while a composition is under way (accents,
  /// Japanese) Esc, Enter and the arrows belong to the input method.
  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final composing = text.value.composing.isValid && !text.value.composing.isCollapsed;
    if (key == LogicalKeyboardKey.escape) {
      if (composing) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        _escClearedText = text.text.isNotEmpty;
        if (_escClearedText) clear();
      } else if (event is KeyUpEvent && !_escClearedText) {
        // The focus leaves on the key-up: the down alone must not let the Esc
        // reach the shell's "back to Home".
        onLeave?.call();
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (composing) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      return (onFocusResults?.call() ?? false) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  bool _escClearedText = false;

  /// Cmd+F (macOS) / Ctrl+F (elsewhere), and Cmd/Ctrl+K which the field's hint
  /// shows: focus the field and select its text. [enabled] is false while a
  /// page, dialog or the player covers the shell (the chord is swallowed, not
  /// acted on). Ignored when the field is not on screen (the rail), so the
  /// caller can open the Search page instead.
  KeyEventResult handleShortcut(KeyEvent event, {required bool enabled}) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.keyF && key != LogicalKeyboardKey.keyK) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final chord = mac
        ? keyboard.isMetaPressed && !keyboard.isControlPressed
        : keyboard.isControlPressed && !keyboard.isMetaPressed;
    if (!chord || focus.context == null) return KeyEventResult.ignored;
    if (enabled) focusField(select: true);
    return KeyEventResult.handled;
  }

  void dispose() {
    text.removeListener(_onText);
    _disposed = true;
    sidebarFieldShown.dispose();
    text.dispose();
    focus.dispose();
  }
}

/// Hands the [KinoraDesktopSearch] to the Search page under the desktop shell.
class KinoraDesktopSearchScope extends InheritedWidget {
  const KinoraDesktopSearchScope({super.key, required this.search, required super.child});

  final KinoraDesktopSearch search;

  static KinoraDesktopSearch? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KinoraDesktopSearchScope>()?.search;

  @override
  bool updateShouldNotify(KinoraDesktopSearchScope oldWidget) => search != oldWidget.search;
}

/// Where the user was before searching, to put them back when the field is
/// emptied. [T] is the destination type of the shell (tabs).
class KinoraSearchReturn<T> {
  KinoraSearchReturn({required this.search, required this.searchTab, required this.current, required this.select});

  final KinoraDesktopSearch search;
  final T searchTab;
  final T Function() current;

  /// Shows [tab]; [keepFocus] leaves the keyboard focus where it is.
  final void Function(T tab, {bool keepFocus}) select;

  T? _before;

  /// The first character: show the results page, remembering the page under it.
  void engage() {
    final now = current();
    if (now == searchTab) return;
    _before = now;
    select(searchTab, keepFocus: true);
  }

  /// The field is empty again: back to the remembered page.
  void disengage() {
    final back = _before;
    _before = null;
    if (back != null && current() == searchTab) select(back, keepFocus: true);
  }

  /// The user picked another destination: search is over, the field is emptied.
  void leftFor(T tab) {
    if (tab == searchTab) return;
    _before = null;
    search.clearSilently();
  }
}

/// The Search page's own field, for a window too narrow to unfold the sidebar
/// (its rail has no room for a text field). Same controller and focus node as
/// the sidebar's.
class KinoraDesktopInlineSearchField extends StatefulWidget {
  const KinoraDesktopInlineSearchField({super.key, required this.search, required this.hint});

  final KinoraDesktopSearch search;
  final String hint;

  @override
  State<KinoraDesktopInlineSearchField> createState() => _KinoraDesktopInlineSearchFieldState();
}

class _KinoraDesktopInlineSearchFieldState extends State<KinoraDesktopInlineSearchField> {
  @override
  void initState() {
    super.initState();
    if (widget.search.consumePendingFocus()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.search.focusField();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = widget.search;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: ListenableBuilder(
        listenable: Listenable.merge([search.focus, search.text]),
        builder: (context, _) {
          final focused = search.focus.hasFocus;
          return Container(
            height: 40,
            padding: const EdgeInsets.only(left: 14),
            decoration: ShapeDecoration(
              color: focused ? const Color(0x29FFFFFF) : const Color(0x17FFFFFF),
              shape: StadiumBorder(
                side: focused
                    ? const BorderSide(color: Color(0xE6FFFFFF), width: 1.5)
                    : const BorderSide(color: Color(0x14FFFFFF)),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, size: 18, color: Color(0x99EBEBF5)),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextField(
                      controller: search.text,
                      focusNode: search.focus,
                      textInputAction: TextInputAction.search,
                      onEditingComplete: () {},
                      onSubmitted: (_) => search.onSubmit?.call(),
                      textAlignVertical: TextAlignVertical.center,
                      cursorColor: Colors.white,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: Colors.white),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        hintText: widget.hint,
                        hintStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: Color(0x99EBEBF5)),
                      ),
                    ),
                  ),
                ),
                if (search.text.text.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: search.clear,
                    child: const SizedBox(
                      width: 36,
                      height: 40,
                      child: Icon(Icons.cancel_rounded, size: 17, color: Color(0x99EBEBF5)),
                    ),
                  )
                else
                  const SizedBox(width: 14),
              ],
            ),
          );
        },
      ),
    );
  }
}
