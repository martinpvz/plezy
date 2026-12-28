import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_person.dart';
import '../../../media/media_server_client.dart';
import '../../../media/search_hit.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../loader.dart';
import '../../search/search_result_sections.dart';
import '../../tokens.dart';
import '../browse/tv_browse_kit.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// The on-screen keys of the TV search, row by row after the Space / Delete
/// row: a to z with the ñ, then the digits, six to a row.
const String kTvKeyboardLetters = 'abcdefghijklmnñopqrstuvwxyz1234567890';

/// How recent an item's `addedAt` must be to wear the "Recién agregado" chip.
const Duration kTvSearchRecentWindow = Duration(days: 14);

/// The label chip over a result's poster: "Recién agregada/o" when the item was
/// added to the server within [kTvSearchRecentWindow], otherwise null (a chip
/// only ever comes from real data).
String? kTvSearchChip(MediaItem item, {DateTime? now}) {
  final added = item.addedAt;
  if (added == null || added <= 0) return null;
  final ms = added < 100000000000 ? added * 1000 : added;
  final age = (now ?? DateTime.now()).difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (age.isNegative || age >= kTvSearchRecentWindow) return null;
  return switch (item.kind) {
    MediaKind.movie || MediaKind.show || MediaKind.season => t.tvSearch.addedFeminine,
    _ => t.tvSearch.addedMasculine,
  };
}

/// A genre shortcut of the empty search (the screen opens its titles on select).
class KTvSearchGenre {
  const KTvSearchGenre({required this.title, required this.colors, required this.onSelect});

  final String title;

  /// Unused by the minimal list; kept so callers keep their palette.
  final (Color, Color) colors;
  final VoidCallback onSelect;
}

/// What the search page shows below the field.
enum KTvSearchState { empty, searching, failed, none, results }

enum _KeyKind { char, space, delete }

class _KeyDef {
  const _KeyDef(this.kind, this.label, this.x, this.width);

  final _KeyKind kind;
  final String label;
  final double x;
  final double width;

  double get center => x + width / 2;
}

/// The keyboard of the TV search: a 6 column grid, Space and Delete as two
/// wide keys on top, then the letters and the digits. The focused key is solid
/// white with dark text and a slight scale.
///
/// Left / Right walk a row (Left from the first key stays), Up from the top
/// row is [onUp], Down from the last row is [onDown], Right from the end of a
/// row is [onRight] (into the results), Select presses the key.
class KTvKeyboard extends StatefulWidget {
  const KTvKeyboard({
    super.key,
    required this.onChar,
    required this.onSpace,
    required this.onDelete,
    required this.onUp,
    required this.onDown,
    required this.onRight,
  });

  final ValueChanged<String> onChar;
  final VoidCallback onSpace;
  final VoidCallback onDelete;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRight;

  static const double width = 480;
  static const double keyH = 58;
  static const double gap = 8;
  static const double keyW = (width - 5 * gap) / 6;

  @override
  State<KTvKeyboard> createState() => KTvKeyboardState();
}

class KTvKeyboardState extends State<KTvKeyboard> {
  late final List<List<_KeyDef>> _rows = _layout();
  late final List<List<FocusNode>> _nodes = [
    for (var r = 0; r < _rows.length; r++)
      [for (var c = 0; c < _rows[r].length; c++) FocusNode(debugLabel: 'ktv-key-$r-$c')],
  ];
  // The first visit lands on the first letter, under Space.
  int _lastRow = 1;
  int _lastCol = 0;

  static List<List<_KeyDef>> _layout() {
    const step = KTvKeyboard.keyW + KTvKeyboard.gap;
    const wide = 3 * KTvKeyboard.keyW + 2 * KTvKeyboard.gap;
    final letters = kTvKeyboardLetters.split('');
    final rows = <List<_KeyDef>>[
      [const _KeyDef(_KeyKind.space, '', 0, wide), const _KeyDef(_KeyKind.delete, '', 3 * step, wide)],
    ];
    for (var i = 0; i < letters.length; i += 6) {
      final slice = letters.sublist(i, i + 6 > letters.length ? letters.length : i + 6);
      rows.add([for (var c = 0; c < slice.length; c++) _KeyDef(_KeyKind.char, slice[c], c * step, KTvKeyboard.keyW)]);
    }
    return rows;
  }

  @override
  void dispose() {
    for (final row in _nodes) {
      for (final node in row) {
        node.dispose();
      }
    }
    super.dispose();
  }

  bool get hasFocus => _nodes.any((row) => row.any((node) => node.hasFocus));

  /// Focuses the key focus rested on last (the first letter on the first visit).
  void focusInitial() => _nodes[_lastRow][_lastCol].requestFocus();

  /// Focuses the last key of the row focus rested on.
  void focusRowEnd() {
    final row = _lastRow.clamp(0, _rows.length - 1);
    _nodes[row][_rows[row].length - 1].requestFocus();
  }

  /// Focuses the first key of the bottom row.
  void focusBottom() => _nodes.last.first.requestFocus();

  void _press(_KeyDef key) {
    switch (key.kind) {
      case _KeyKind.char:
        widget.onChar(key.label);
      case _KeyKind.space:
        widget.onSpace();
      case _KeyKind.delete:
        widget.onDelete();
    }
  }

  KeyEventResult _onKey(int r, int c, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final row = _rows[r];
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (c > 0) _nodes[r][c - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (c < row.length - 1) {
        _nodes[r][c + 1].requestFocus();
      } else {
        widget.onRight();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      final to = r + (key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      if (to < 0) {
        widget.onUp();
      } else if (to >= _rows.length) {
        widget.onDown();
      } else {
        // The key of the next row nearest to this one's centre.
        final center = row[c].center;
        var best = 0;
        for (var i = 1; i < _rows[to].length; i++) {
          if ((_rows[to][i].center - center).abs() < (_rows[to][best].center - center).abs()) best = i;
        }
        _nodes[to][best].requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final rowCount = _rows.length;
    return SizedBox(
      width: KTvKeyboard.width,
      height: rowCount * KTvKeyboard.keyH + (rowCount - 1) * KTvKeyboard.gap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var r = 0; r < rowCount; r++)
            for (var c = 0; c < _rows[r].length; c++)
              Positioned(
                left: _rows[r][c].x,
                top: r * (KTvKeyboard.keyH + KTvKeyboard.gap),
                width: _rows[r][c].width,
                height: KTvKeyboard.keyH,
                child: _KeyCap(
                  def: _rows[r][c],
                  node: _nodes[r][c],
                  onFocus: () {
                    _lastRow = r;
                    _lastCol = c;
                  },
                  onKey: (event) => _onKey(r, c, event),
                  onPress: () => _press(_rows[r][c]),
                ),
              ),
        ],
      ),
    );
  }
}

class _KeyCap extends StatefulWidget {
  const _KeyCap({
    required this.def,
    required this.node,
    required this.onFocus,
    required this.onKey,
    required this.onPress,
  });

  final _KeyDef def;
  final FocusNode node;
  final VoidCallback onFocus;
  final KeyEventResult Function(KeyEvent event) onKey;
  final VoidCallback onPress;

  @override
  State<_KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<_KeyCap> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? const Color(0xFF000000) : const Color(0xEBFFFFFF);
    final def = widget.def;
    return KTvFocusable(
      focusNode: widget.node,
      scrollIntoView: false,
      ring: false,
      shadow: false,
      // The wide keys grow less: at the letters' scale they would cover each other.
      scale: def.kind == _KeyKind.char ? 1.1 : KTv.wideButtonFocusScale,
      borderRadius: BorderRadius.circular(12),
      semanticLabel: switch (def.kind) {
        _KeyKind.char => def.label,
        _KeyKind.space => t.tvSearch.space,
        _KeyKind.delete => t.common.delete,
      },
      onSelect: widget.onPress,
      onKeyEvent: (_, event) => widget.onKey(event),
      onFocusChange: (focused) {
        if (focused) widget.onFocus();
        setState(() => _focused = focused);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(color: _focused ? KTv.focusFill : KTv.glass, borderRadius: BorderRadius.circular(12)),
        child: Center(
          child: switch (def.kind) {
            _KeyKind.delete => Icon(Symbols.backspace_rounded, size: 30, color: fg),
            _KeyKind.space => Icon(Symbols.space_bar_rounded, size: 34, color: fg),
            _KeyKind.char => Text(
              def.label,
              maxLines: 1,
              style: KText.button.copyWith(fontSize: 26, fontWeight: FontWeight.w600, color: fg, height: 1),
            ),
          },
        ),
      ),
    );
  }
}

/// One entry of the shortcut list under the keyboard (a genre or a recent search).
class _ListEntry {
  const _ListEntry(this.label, this.onSelect, {this.icon});

  final String label;
  final VoidCallback onSelect;
  final IconData? icon;
}

enum _CardShape { poster, square, wide }

/// The Buscar page of the Kinora TV design (1920 x 1080): the query field and
/// the on-screen keyboard on the left, under them a list of genre shortcuts
/// (or the recent searches), and on the right a large poster grid: the results
/// for the query, or what was added recently while the query is empty.
///
/// Data-less: [controller] is the screen's search field (the screen's
/// debounced search listens to it), the rest is what the screen found. Typing
/// on a keyboard attached to the TV works too while the page has focus.
///
/// D-pad: Up from the keyboard goes to the top bar ([onFocusTopBar]), Right
/// from a row's last key (or from a shortcut) goes into the results, Left from
/// a result's first column goes back to the keys. Drawn at canvas size: put it
/// in a [KTvCanvas].
class KinoraTvSearch extends StatefulWidget {
  const KinoraTvSearch({
    super.key,
    required this.controller,
    required this.state,
    required this.hits,
    required this.recents,
    required this.genres,
    required this.clientForServer,
    required this.onOpenItem,
    required this.onOpenPerson,
    required this.onRunRecent,
    required this.onFocusTopBar,
    this.recentItems = const [],
  });

  final TextEditingController controller;
  final KTvSearchState state;
  final List<SearchHit> hits;
  final List<String> recents;
  final List<KTvSearchGenre> genres;

  /// What the server added lately: the default grid of the empty search.
  final List<MediaItem> recentItems;
  final MediaServerClient? Function(String? serverId) clientForServer;
  final void Function(MediaItem item) onOpenItem;
  final void Function(MediaPerson person) onOpenPerson;
  final void Function(String query) onRunRecent;
  final VoidCallback onFocusTopBar;

  @override
  State<KinoraTvSearch> createState() => KinoraTvSearchState();
}

class KinoraTvSearchState extends State<KinoraTvSearch> {
  static const int _maxLength = 60;
  static const int _columns = 5;
  static const int _maxRecents = 3;
  static const double _leftW = KTvKeyboard.width;
  static const double _top = 136;
  static const double _paneLeft = 588;
  static const double _cardW = 231;
  static const double _cardH = 347;
  static const double _captionH = 56;
  static const double _gridGapX = 18;
  static const double _gridGapY = 26;
  static const double _peopleExtent = 232;
  static const double _fadeH = 96;

  /// Room on each side of the shortcut list for the focused pill to grow into.
  static const double _listBleed = 8;

  final GlobalKey<KTvKeyboardState> _keyboard = GlobalKey();
  final GlobalKey<KTvFocusGridState> _grid = GlobalKey();
  final List<FocusNode> _listNodes = [];
  final List<FocusNode> _personNodes = [];
  final ScrollController _listScroll = ScrollController();
  final ScrollController _peopleScroll = ScrollController();

  /// The entry of each lazy list focus rested on last: coming back to a list
  /// that was left scrolled lands there (its first widget may not be built).
  int _lastList = 0;
  int _lastPerson = 0;
  int _people = 0;

  /// Whether the shortcut list has more entries under what is visible (the soft fade at its bottom).
  final ValueNotifier<bool> _moreBelow = ValueNotifier(false);

  @override
  void dispose() {
    _listScroll.dispose();
    _peopleScroll.dispose();
    _moreBelow.dispose();
    for (final node in _listNodes) {
      node.dispose();
    }
    for (final node in _personNodes) {
      node.dispose();
    }
    super.dispose();
  }

  static void _sync(List<FocusNode> nodes, int count, String label, [void Function(int index)? onFocus]) {
    while (nodes.length < count) {
      final index = nodes.length;
      final node = FocusNode(debugLabel: '$label[$index]');
      if (onFocus != null) {
        node.addListener(() {
          if (node.hasFocus) onFocus(index);
        });
      }
      nodes.add(node);
    }
    // Never shrunk: a node may still sit under a widget that is leaving.
  }

  /// Focuses entry [index] of a lazy list. A list left scrolled has not built
  /// its first widgets, and a node that is not in the tree takes no focus (and
  /// would steal it later, when built): when the entry is not there the list
  /// goes back to its start and focus follows next frame.
  void _focusLazy(List<FocusNode> nodes, int index, ScrollController scroll, {bool reset = false}) {
    if (nodes.isEmpty) return;
    final node = nodes[reset ? 0 : index.clamp(0, nodes.length - 1)];
    // A scrolled-away item leaves its node with a defunct context, not null.
    if ((node.context?.mounted ?? false) && node.canRequestFocus) {
      node.requestFocus();
      return;
    }
    if (reset || !scroll.hasClients) return;
    scroll.jumpTo(0);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _focusLazy(nodes, 0, scroll, reset: true);
      })
      ..scheduleFrame();
  }

  // ----------------------------------------------------------------- focus ---

  /// The D-pad into the page: the keyboard.
  bool focusInitial() {
    final keyboard = _keyboard.currentState;
    if (keyboard == null) return false;
    keyboard.focusInitial();
    return true;
  }

  /// Whether the D-pad is anywhere on the page.
  bool get hasFocus =>
      (_keyboard.currentState?.hasFocus ?? false) ||
      (_grid.currentState?.hasFocus ?? false) ||
      _listNodes.any((n) => n.hasFocus) ||
      _personNodes.any((n) => n.hasFocus);

  void _focusResults() {
    if (_grid.currentState?.focusInitial() ?? false) return;
    if (_people > 0) _focusPeople();
  }

  void _focusPeople() => _focusLazy(_personNodes.sublist(0, _people), _lastPerson, _peopleScroll);

  void _focusList() {
    final count = _entries().length;
    if (count > 0) _focusLazy(_listNodes.sublist(0, count), _lastList, _listScroll);
  }

  // ----------------------------------------------------------------- typing ---

  void _setText(String text) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _type(String ch) {
    final text = widget.controller.text;
    if (text.length >= _maxLength) return;
    _setText(text + ch);
  }

  void _backspace() {
    final text = widget.controller.text;
    if (text.isEmpty) return;
    _setText(text.substring(0, text.length - 1));
  }

  /// A keyboard attached to the TV: characters and Backspace edit the query.
  KeyEventResult _onHardwareKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key.isReservedControlKey) return KeyEventResult.ignored;
    final ch = event.character;
    if (ch == null || ch.isEmpty || ch.runes.length != 1 || ch.codeUnitAt(0) < 32 || ch.codeUnitAt(0) == 127) {
      return KeyEventResult.ignored;
    }
    // D-pad centre and gamepad A carry no character (a key's own handler
    // takes them first); a typed character edits the query.
    _type(ch);
    return KeyEventResult.handled;
  }

  // ------------------------------------------------------------------ build ---

  Widget _field() {
    // Only the field repaints while typing: the grid is not rebuilt.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final text = value.text;
        return SizedBox(
          height: 68,
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(34)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  const Icon(Symbols.search_rounded, size: 30, color: Color(0xB3FFFFFF)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            text.isEmpty ? t.common.search : text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KText.body.copyWith(
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              color: text.isEmpty ? const Color(0x73FFFFFF) : KColors.text,
                            ),
                          ),
                        ),
                        Container(width: 3, height: 32, margin: const EdgeInsets.only(left: 3), color: KColors.text),
                      ],
                    ),
                  ),
                  if (text.isNotEmpty)
                    GestureDetector(
                      onTap: () => _setText(''),
                      child: Semantics(
                        button: true,
                        label: t.common.clear,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(color: Color(0x40FFFFFF), shape: BoxShape.circle),
                          child: SizedBox.square(
                            dimension: 40,
                            child: Icon(Symbols.close_rounded, size: 24, color: KColors.text),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<_ListEntry> _entries() {
    // The latest searches first (a few), then the genres.
    return [
      for (final q in widget.recents.take(_maxRecents))
        _ListEntry(q, () => widget.onRunRecent(q), icon: Symbols.history_rounded),
      for (final g in widget.genres) _ListEntry(g.title, g.onSelect),
    ];
  }

  Widget _shortcuts() {
    final entries = _entries();
    _sync(_listNodes, entries.length, 'ktv-search-list', (i) => _lastList = i);
    if (entries.isEmpty) return const SizedBox.shrink();
    final list = ListView.builder(
      controller: _listScroll,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.fromLTRB(_listBleed, 8, _listBleed, _fadeH),
      addAutomaticKeepAlives: false,
      itemCount: entries.length,
      itemBuilder: (context, i) => _ShortcutButton(
        label: entries[i].label,
        icon: entries[i].icon,
        node: _listNodes[i],
        onSelect: entries[i].onSelect,
        onKey: (event) {
          if (!event.isActionable) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.arrowUp) {
            if (i == 0) {
              _keyboard.currentState?.focusBottom();
            } else {
              _listNodes[i - 1].requestFocus();
            }
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowDown) {
            if (i < entries.length - 1) _listNodes[i + 1].requestFocus();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowRight) {
            _focusResults();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowLeft) return KeyEventResult.handled;
          return KeyEventResult.ignored;
        },
      ),
    );
    bool update(ScrollMetrics m) {
      _moreBelow.value = m.extentAfter > 1;
      return false;
    }

    final fading = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => update(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => update(n.metrics),
        child: Stack(
          children: [
            Positioned.fill(child: list),
            // Soft fade into the page colour while there is more under it (one gradient, no layer to blend).
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _fadeH,
              child: IgnorePointer(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _moreBelow,
                  builder: (context, more, child) =>
                      AnimatedOpacity(opacity: more ? 1 : 0, duration: const Duration(milliseconds: 150), child: child),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), KColors.bg],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // Wider than the keyboard by the bleed, so the pills line up with the keys.
    return OverflowBox(minWidth: _leftW + 2 * _listBleed, maxWidth: _leftW + 2 * _listBleed, child: fading);
  }

  Widget _heading(String text) => SizedBox(
    height: 44,
    child: Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: KText.section.copyWith(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.4),
      ),
    ),
  );

  Widget _message(String title, [String? subtitle]) => KTvPageMessage(
    title,
    subtitle: subtitle,
    // At the height of the browse pages' messages.
    top: kTvPageHeaderHeight + KTvPageMessage.defaultTop - _top,
  );

  _CardShape _shapeOf(MediaKind kind) => switch (kind) {
    MediaKind.episode || MediaKind.clip => _CardShape.wide,
    MediaKind.artist || MediaKind.album || MediaKind.track || MediaKind.photo => _CardShape.square,
    _ => _CardShape.poster,
  };

  KeyEventResult _leftEdgeKey(KeyEvent event, int index) {
    // Left from the first column returns to the keys (the grid traps the key).
    if (index % _columns == 0 && event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _keyboard.currentState?.focusRowEnd();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The title grid, with the people (when there are any) above its first row.
  Widget _grid5(List<MediaItem> items, List<MediaPerson> people) {
    _sync(_personNodes, people.length, 'ktv-search-person', (i) => _lastPerson = i);
    _people = people.length;
    return KTvFocusGrid(
      key: _grid,
      itemCount: items.length,
      columns: _columns,
      cellHeight: _cardH + _captionH,
      crossSpacing: _gridGapX,
      mainSpacing: _gridGapY,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, KTv.padV),
      onTopBoundary: () {
        if (_people > 0) {
          _focusPeople();
        } else {
          widget.onFocusTopBar();
        }
      },
      headerExtent: people.isEmpty ? 0 : _peopleExtent,
      header: people.isEmpty
          ? null
          : _PeopleShelf(
              people: people,
              nodes: _personNodes.sublist(0, people.length),
              controller: _peopleScroll,
              clientForServer: widget.clientForServer,
              onOpen: widget.onOpenPerson,
              onLeftEdge: () => _keyboard.currentState?.focusRowEnd(),
              onUp: widget.onFocusTopBar,
              onDown: () => _grid.currentState?.focusInitial(),
            ),
      itemBuilder: (context, index, node) {
        final item = items[index];
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) => _leftEdgeKey(event, index),
          child: _ResultCard(
            item: item,
            node: node,
            shape: _shapeOf(item.kind),
            client: widget.clientForServer(item.serverId),
            chip: kTvSearchChip(item),
            onSelect: () => widget.onOpenItem(item),
          ),
        );
      },
    );
  }

  Widget _gridWith(Widget heading, Widget grid) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading,
      Expanded(child: grid),
    ],
  );

  Widget _panel() {
    switch (widget.state) {
      case KTvSearchState.searching:
        return const Padding(
          padding: EdgeInsets.only(top: 160),
          child: Align(alignment: Alignment.topCenter, child: KLoader(size: 40)),
        );
      case KTvSearchState.failed:
        return _message(t.explore.searchFailed);
      case KTvSearchState.none:
        return _message(t.messages.noResultsFound, t.search.tryDifferentTerm);
      case KTvSearchState.empty:
        if (widget.recentItems.isEmpty) {
          _people = 0;
          return _message(t.search.searchYourMedia, t.search.enterTitleActorOrKeyword);
        }
        return _gridWith(_heading(t.tvSearch.recentlyAddedTitle), _grid5(widget.recentItems, const []));
      case KTvSearchState.results:
        final items = <MediaItem>[];
        final people = <MediaPerson>[];
        for (final section in groupSearchHits(widget.hits)) {
          switch (section) {
            case KMediaSection(items: final found):
              items.addAll(found);
            case KPeopleSection(people: final found):
              people.addAll(found);
          }
        }
        return _gridWith(
          // Only the heading follows the typing.
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (context, value, _) => _heading(t.tvSearch.resultsFor(query: value.text.trim())),
          ),
          _grid5(items, people),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onHardwareKey,
      child: SizedBox(
        width: KTv.designWidth,
        height: KTv.designHeight,
        child: Stack(
          children: [
            Positioned(
              left: KTv.padH,
              top: _top,
              width: _leftW,
              bottom: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _field(),
                  const SizedBox(height: 22),
                  KTvKeyboard(
                    key: _keyboard,
                    onChar: _type,
                    onSpace: () => _type(' '),
                    onDelete: _backspace,
                    onUp: widget.onFocusTopBar,
                    onDown: _focusList,
                    onRight: _focusResults,
                  ),
                  Expanded(child: _shortcuts()),
                ],
              ),
            ),
            Positioned(left: _paneLeft, top: _top, right: KTv.padH, bottom: 0, child: _panel()),
          ],
        ),
      ),
    );
  }
}

/// One line of the shortcut list: dim text at rest, a white pill with dark
/// text focused.
class _ShortcutButton extends StatefulWidget {
  const _ShortcutButton({
    required this.label,
    required this.node,
    required this.onSelect,
    required this.onKey,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final FocusNode node;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_ShortcutButton> createState() => _ShortcutButtonState();
}

class _ShortcutButtonState extends State<_ShortcutButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: KTvFocusable(
        focusNode: widget.node,
        ring: false,
        shadow: false,
        scrollIntoView: false,
        scale: KTv.wideButtonFocusScale,
        borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
        semanticLabel: widget.label,
        onSelect: widget.onSelect,
        onKeyEvent: (_, event) => widget.onKey(event),
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          if (focused && mounted) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              duration: KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll),
              curve: KTvKeyRepeat.curve,
            );
          }
        },
        child: Container(
          height: KTv.pillHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: _focused ? KTv.focusFill : const Color(0x00000000),
            borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 26, color: _focused ? KTv.onFocus : const Color(0x99FFFFFF)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: KTv.textBody,
                    fontWeight: FontWeight.w600,
                    color: _focused ? KTv.onFocus : const Color(0xCCFFFFFF),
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

/// A result: the poster (decoded at the size it is shown) with its label chip,
/// the title under it. The title brightens once the card has focus.
class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.item,
    required this.node,
    required this.shape,
    required this.client,
    required this.chip,
    required this.onSelect,
  });

  final MediaItem item;
  final FocusNode node;
  final _CardShape shape;
  final MediaServerClient? client;
  final String? chip;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    const w = KinoraTvSearchState._cardW;
    const h = KinoraTvSearchState._cardH;
    final radius = BorderRadius.circular(KTv.posterRadius);
    final art = kinoraTvArtwork(item, wide: shape == _CardShape.wide);
    final (imageW, imageH) = switch (shape) {
      _CardShape.poster => (w, h),
      _CardShape.square => (w, w),
      _CardShape.wide => (w, (w * 9 / 16).roundToDouble()),
    };
    return SizedBox(
      width: w,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KTvFocusable(
            focusNode: node,
            scrollIntoView: false,
            borderRadius: radius,
            semanticLabel: item.displayTitle,
            onSelect: onSelect,
            child: ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: KColors.surface),
                    Center(
                      child: SizedBox(
                        width: imageW,
                        height: imageH,
                        child: OptimizedMediaImage(
                          client: client,
                          imagePath: art.path,
                          width: imageW,
                          height: imageH,
                          imageType: shape == _CardShape.square ? ImageType.square : art.type,
                          fadeInDuration: const Duration(milliseconds: 120),
                          placeholder: (_, _) => const PlaceholderContainer(),
                          errorWidget: (_, _, _) => const PlaceholderContainer(),
                        ),
                      ),
                    ),
                    if (chip != null) Positioned(left: 8, right: 8, bottom: 10, child: Center(child: _Chip(chip!))),
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          border: const Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Clears the focused poster's scale and ring (they grow ~14 px past it).
          const SizedBox(height: 24),
          ListenableBuilder(
            listenable: node,
            builder: (context, _) => Text(
              item.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KText.callout.copyWith(
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: node.hasFocus ? KColors.text : KColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The light label over the bottom of a poster.
class _Chip extends StatelessWidget {
  const _Chip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(9)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: Color(0xFF000000),
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

/// The people the search found, a horizontal shelf above the first grid row.
class _PeopleShelf extends StatelessWidget {
  const _PeopleShelf({
    required this.people,
    required this.nodes,
    required this.controller,
    required this.clientForServer,
    required this.onOpen,
    required this.onLeftEdge,
    required this.onUp,
    required this.onDown,
  });

  final List<MediaPerson> people;
  final List<FocusNode> nodes;
  final ScrollController controller;
  final MediaServerClient? Function(String? serverId) clientForServer;
  final void Function(MediaPerson person) onOpen;
  final VoidCallback onLeftEdge;
  final VoidCallback onUp;
  final VoidCallback onDown;

  KeyEventResult _onKey(int i, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (i == 0) {
        onLeftEdge();
      } else {
        nodes[i - 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (i < nodes.length - 1) nodes[i + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      onUp();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      onDown();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: KinoraTvSearchState._peopleExtent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t.search.people,
              style: KText.section.copyWith(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.3),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView.builder(
                controller: controller,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                addAutomaticKeepAlives: false,
                itemCount: people.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(right: KTv.chipGap),
                  child: _PersonCard(
                    person: people[i],
                    node: nodes[i],
                    client: clientForServer(people[i].serverId.value),
                    onSelect: () => onOpen(people[i]),
                    onKey: (event) => _onKey(i, event),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.person,
    required this.node,
    required this.client,
    required this.onSelect,
    required this.onKey,
  });

  final MediaPerson person;
  final FocusNode node;
  final MediaServerClient? client;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  static const double _photo = 104;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 176,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KTvFocusable(
            focusNode: node,
            scrollIntoView: false,
            scale: 1.1,
            borderRadius: BorderRadius.circular(_photo / 2),
            semanticLabel: person.name,
            onSelect: onSelect,
            onKeyEvent: (_, event) => onKey(event),
            onFocusChange: (focused) {
              if (focused) {
                // The shelf sits above the first row: bring the grid's top back.
                Scrollable.ensureVisible(
                  node.context ?? context,
                  alignment: 0.2,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                );
              }
            },
            child: ClipOval(
              child: SizedBox.square(
                dimension: _photo,
                child: ColoredBox(
                  color: KColors.surface,
                  child: OptimizedMediaImage(
                    client: client,
                    imagePath: person.thumbPath,
                    width: _photo,
                    height: _photo,
                    fit: BoxFit.cover,
                    fallbackIcon: Symbols.person_rounded,
                    imageType: ImageType.avatar,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            person.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: KText.callout.copyWith(fontSize: KTv.textSmall, fontWeight: FontWeight.w600, color: KColors.text),
          ),
        ],
      ),
    );
  }
}
