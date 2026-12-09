import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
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
import '../../search/search_result_sections.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

/// The on-screen keys of the TV search, row by row: 36 keys in six columns
/// (A to Z with the Ñ, then 1 to 9), then 0, space and delete.
const String kTvKeyboardLetters = 'ABCDEFGHIJKLMNÑOPQRSTUVWXYZ123456789';

/// A genre tile of the empty search (the screen opens its titles on select).
class KTvSearchGenre {
  const KTvSearchGenre({required this.title, required this.colors, required this.onSelect});

  final String title;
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

/// The keyboard of the TV search: a 6 column grid of keys on the left, the
/// Kinora look (96 x 80 keys, 18 px corners), moved with the D-pad.
///
/// Left / Right walk a row (Left from the first key stays), Up from the top
/// row is [onUp], Right from the end of a row is [onRight] (into the results),
/// Select presses the key.
class KTvKeyboard extends StatefulWidget {
  const KTvKeyboard({
    super.key,
    required this.onChar,
    required this.onSpace,
    required this.onDelete,
    required this.onUp,
    required this.onRight,
  });

  final ValueChanged<String> onChar;
  final VoidCallback onSpace;
  final VoidCallback onDelete;
  final VoidCallback onUp;
  final VoidCallback onRight;

  static const double keyW = 96;
  static const double keyH = 80;
  static const double gap = 12;
  static const double width = 6 * keyW + 5 * gap;

  @override
  State<KTvKeyboard> createState() => KTvKeyboardState();
}

class KTvKeyboardState extends State<KTvKeyboard> {
  late final List<List<_KeyDef>> _rows = _layout();
  late final List<List<FocusNode>> _nodes = [
    for (var r = 0; r < _rows.length; r++)
      [for (var c = 0; c < _rows[r].length; c++) FocusNode(debugLabel: 'ktv-key-$r-$c')],
  ];
  int _lastRow = 0;
  int _lastCol = 0;

  static List<List<_KeyDef>> _layout() {
    const step = KTvKeyboard.keyW + KTvKeyboard.gap;
    final letters = kTvKeyboardLetters.split('');
    final rows = <List<_KeyDef>>[];
    for (var i = 0; i < letters.length; i += 6) {
      final slice = letters.sublist(i, i + 6 > letters.length ? letters.length : i + 6);
      rows.add([for (var c = 0; c < slice.length; c++) _KeyDef(_KeyKind.char, slice[c], c * step, KTvKeyboard.keyW)]);
    }
    rows.add([
      const _KeyDef(_KeyKind.char, '0', 0, KTvKeyboard.keyW),
      const _KeyDef(_KeyKind.space, '', step, 312),
      const _KeyDef(_KeyKind.delete, '', step + 312 + KTvKeyboard.gap, 204),
    ]);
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

  /// Focuses the key focus rested on last (the A on the first visit).
  void focusInitial() => _nodes[_lastRow][_lastCol].requestFocus();

  /// Focuses the last key of the row focus rested on.
  void focusRowEnd() {
    final row = _lastRow.clamp(0, _rows.length - 1);
    _nodes[row][_rows[row].length - 1].requestFocus();
  }

  void _press(_KeyDef key) {
    switch (key.kind) {
      case _KeyKind.char:
        widget.onChar(key.label.toLowerCase());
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
      } else if (to < _rows.length) {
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
    final fg = _focused ? const Color(0xFF000000) : KColors.text;
    final def = widget.def;
    return KTvFocusable(
      focusNode: widget.node,
      scrollIntoView: false,
      borderRadius: BorderRadius.circular(18),
      semanticLabel: switch (def.kind) {
        _KeyKind.char => def.label,
        _KeyKind.space => '␣',
        _KeyKind.delete => t.common.delete,
      },
      onSelect: widget.onPress,
      onKeyEvent: (_, event) => widget.onKey(event),
      onFocusChange: (focused) {
        if (focused) widget.onFocus();
        setState(() => _focused = focused);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFFFFFFFF) : const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Center(
          child: switch (def.kind) {
            _KeyKind.delete => Icon(Symbols.backspace_rounded, size: 32, color: fg),
            _KeyKind.space => Icon(Symbols.space_bar_rounded, size: 36, color: fg),
            _KeyKind.char => Text(
              def.label,
              maxLines: 1,
              style: KText.button.copyWith(fontSize: 32, fontWeight: FontWeight.w600, color: fg, height: 1),
            ),
          },
        ),
      ),
    );
  }
}

/// One row of the results panel: a title over a horizontal shelf.
class _PanelRow {
  const _PanelRow({
    required this.id,
    required this.title,
    required this.count,
    required this.height,
    required this.builder,
  });

  final String id;
  final String title;
  final int count;
  final double height;
  final Widget Function(BuildContext context, int index) builder;
}

/// The Buscar page of the Kinora TV design (1920 x 1080): the query field on
/// top, the on-screen keyboard on the left, and on the right the recent
/// searches and genre tiles (empty query) or the results by kind and the
/// people.
///
/// Data-less: [controller] is the screen's search field (the screen's
/// debounced search listens to it), the rest is what the screen found. Typing
/// on a keyboard attached to the TV works too while the page has focus.
///
/// D-pad: Up from the keyboard goes to the top bar ([onFocusTopBar]), Right
/// from a row's last key goes into the results, Left from a result's first
/// card goes back to the keys. Drawn at canvas size: put it in a [KTvCanvas].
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
  });

  final TextEditingController controller;
  final KTvSearchState state;
  final List<SearchHit> hits;
  final List<String> recents;
  final List<KTvSearchGenre> genres;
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

  final GlobalKey<KTvKeyboardState> _keyboard = GlobalKey();
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  final ScrollController _scroll = ScrollController();

  KTvRowFocus _rowFocus(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'search-$id'));

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _nav.onTopBoundary = widget.onFocusTopBar;
    _nav.nudge = _nudge;
  }

  @override
  void didUpdateWidget(KinoraTvSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
    _nav.onTopBoundary = widget.onFocusTopBar;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    for (final row in _rows.values) {
      row.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  void _nudge(int dir) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo((_scroll.offset + dir * 400).clamp(0.0, _scroll.position.maxScrollExtent));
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
  bool get hasFocus => (_keyboard.currentState?.hasFocus ?? false) || _rows.values.any((row) => row.hasFocus);

  void _focusResults() {
    for (final target in _nav.targets) {
      if (target.canFocus && target.requestFocus()) return;
    }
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

  Widget _field(BuildContext context) {
    final text = widget.controller.text;
    return Positioned(
      left: KTv.padH,
      right: KTv.padH,
      top: 150,
      height: 88,
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xBF3C3C42), borderRadius: BorderRadius.circular(44)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Row(
            children: [
              const Icon(Symbols.search_rounded, size: 40, color: KColors.textSecondary),
              const SizedBox(width: 20),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        text.isEmpty ? t.search.hint : text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KText.body.copyWith(
                          fontSize: 36,
                          fontWeight: FontWeight.w500,
                          color: text.isEmpty ? const Color(0x73FFFFFF) : KColors.text,
                        ),
                      ),
                    ),
                    Container(width: 3, height: 42, margin: const EdgeInsets.only(left: 3), color: KColors.text),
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
                        dimension: 48,
                        child: Icon(Symbols.close_rounded, size: 28, color: KColors.text),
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

  Widget _message(String title, [String? subtitle]) => Padding(
    padding: const EdgeInsets.only(top: 120),
    child: Column(
      children: [
        Text(
          title,
          style: KText.title.copyWith(fontSize: 36, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              subtitle,
              style: KText.callout.copyWith(fontSize: 24, color: KColors.textTertiary),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    ),
  );

  KeyEventResult _firstCardKey(KeyEvent event, int index) {
    // Left from a row's first card returns to the keys (the row traps the key).
    if (index == 0 && event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _keyboard.currentState?.focusRowEnd();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  List<_PanelRow> _panelRows() {
    switch (widget.state) {
      case KTvSearchState.empty:
        return [
          if (widget.recents.isNotEmpty)
            _PanelRow(
              id: 'recents',
              title: t.search.recentSearches,
              count: widget.recents.length,
              height: 56,
              builder: (context, i) => _RecentChip(
                label: widget.recents[i],
                index: i,
                onSelect: () => widget.onRunRecent(widget.recents[i]),
                onKey: (event) => _firstCardKey(event, i),
              ),
            ),
          if (widget.genres.isNotEmpty)
            _PanelRow(
              id: 'genres',
              title: t.search.exploreServer,
              count: widget.genres.length,
              height: 130,
              builder: (context, i) =>
                  _GenreTile(genre: widget.genres[i], index: i, onKey: (event) => _firstCardKey(event, i)),
            ),
        ];
      case KTvSearchState.results:
        final rows = <_PanelRow>[];
        for (final section in groupSearchHits(widget.hits)) {
          switch (section) {
            case KMediaSection(:final kind, :final items):
              final shape = _shapeOf(kind);
              rows.add(
                _PanelRow(
                  id: 'kind:${kind.id}',
                  title: _kindTitle(kind),
                  count: items.length,
                  height: shape.height,
                  builder: (context, i) => _ResultCard(
                    item: items[i],
                    index: i,
                    shape: shape,
                    client: widget.clientForServer(items[i].serverId),
                    onSelect: () => widget.onOpenItem(items[i]),
                    onKey: (event) => _firstCardKey(event, i),
                  ),
                ),
              );
            case KPeopleSection(:final people):
              rows.add(
                _PanelRow(
                  id: 'people',
                  title: t.search.people,
                  count: people.length,
                  height: 130 + 12 + 28,
                  builder: (context, i) => _PersonCard(
                    person: people[i],
                    index: i,
                    client: widget.clientForServer(people[i].serverId.value),
                    onSelect: () => widget.onOpenPerson(people[i]),
                    onKey: (event) => _firstCardKey(event, i),
                  ),
                ),
              );
          }
        }
        return rows;
      default:
        return const [];
    }
  }

  String _kindTitle(MediaKind kind) => switch (kind) {
    MediaKind.movie => t.libraries.groupings.movies,
    MediaKind.show => t.libraries.groupings.shows,
    MediaKind.season => t.libraries.groupings.seasons,
    MediaKind.episode => t.libraries.groupings.episodes,
    MediaKind.artist => t.libraries.groupings.artists,
    MediaKind.album => t.libraries.groupings.albums,
    MediaKind.track => t.libraries.groupings.tracks,
    MediaKind.collection => t.libraries.tabs.collections,
    MediaKind.playlist => t.libraries.tabs.playlists,
    MediaKind.clip || MediaKind.photo || MediaKind.folder || MediaKind.unknown => kind.id,
  };

  _CardShape _shapeOf(MediaKind kind) => switch (kind) {
    MediaKind.episode || MediaKind.clip => _CardShape.wide,
    MediaKind.artist || MediaKind.album || MediaKind.track || MediaKind.photo => _CardShape.square,
    _ => _CardShape.poster,
  };

  Widget _panel(BuildContext context) {
    switch (widget.state) {
      case KTvSearchState.searching:
        return const Padding(
          padding: EdgeInsets.only(top: 160),
          child: Align(
            alignment: Alignment.topCenter,
            child: CupertinoActivityIndicator(color: KColors.text, radius: 18),
          ),
        );
      case KTvSearchState.failed:
        return _message(t.explore.searchFailed);
      case KTvSearchState.none:
        return _message(t.messages.noResultsFound, t.search.tryDifferentTerm);
      case KTvSearchState.empty || KTvSearchState.results:
        break;
    }
    final rows = _panelRows();
    if (rows.isEmpty) return _message(t.search.searchYourMedia, t.search.enterTitleActorOrKeyword);
    _nav.targets = [for (final row in rows) _rowFocus(row.id)];
    return ListView.builder(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.only(bottom: KTv.padV),
      addAutomaticKeepAlives: false,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        final focus = _rowFocus(row.id);
        focus.count = row.count;
        return KTvRowHost(
          key: ValueKey(row.id),
          focus: focus,
          nav: _nav,
          child: Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 20),
                  child: Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KText.section.copyWith(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.4),
                  ),
                ),
                SizedBox(
                  height: row.height + 2 * KTv.focusBleed,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    addAutomaticKeepAlives: false,
                    addSemanticIndexes: false,
                    padding: const EdgeInsets.fromLTRB(20, KTv.focusBleed, 0, KTv.focusBleed),
                    itemCount: row.count,
                    itemBuilder: (context, i) =>
                        Padding(padding: const EdgeInsets.only(right: 24), child: row.builder(context, i)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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
            _field(context),
            Positioned(
              left: KTv.padH,
              top: 280,
              child: KTvKeyboard(
                key: _keyboard,
                onChar: _type,
                onSpace: () => _type(' '),
                onDelete: _backspace,
                onUp: widget.onFocusTopBar,
                onRight: _focusResults,
              ),
            ),
            Positioned(left: 760, top: 280, right: KTv.padH, bottom: 0, child: _panel(context)),
          ],
        ),
      ),
    );
  }
}

class _RecentChip extends StatelessWidget {
  const _RecentChip({required this.label, required this.index, required this.onSelect, required this.onKey});

  final String label;
  final int index;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: index,
      borderRadius: BorderRadius.circular(28),
      semanticLabel: label,
      onSelect: onSelect,
      onKeyEvent: (_, event) => onKey(event),
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(28)),
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: KText.button.copyWith(fontSize: 22, fontWeight: FontWeight.w600, height: 1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.genre, required this.index, required this.onKey});

  final KTvSearchGenre genre;
  final int index;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  Widget build(BuildContext context) {
    final (light, dark) = genre.colors;
    return KTvFocusable(
      index: index,
      borderRadius: BorderRadius.circular(18),
      semanticLabel: genre.title,
      onSelect: genre.onSelect,
      onKeyEvent: (_, event) => onKey(event),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: const Alignment(-0.6, -1),
            end: const Alignment(0.6, 1),
            colors: [light, dark],
          ),
        ),
        child: SizedBox(
          width: 280,
          height: 130,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                genre.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KText.section.copyWith(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _CardShape {
  poster(200, 300),
  square(200, 200),
  wide(320, 180);

  const _CardShape(this.width, this.height);
  final double width;
  final double height;
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.item,
    required this.index,
    required this.shape,
    required this.client,
    required this.onSelect,
    required this.onKey,
  });

  final MediaItem item;
  final int index;
  final _CardShape shape;
  final MediaServerClient? client;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(KTv.posterRadius);
    final art = kinoraTvArtwork(item, wide: shape == _CardShape.wide);
    final year = item.year;
    final meta = year != null && (item.kind == MediaKind.movie || item.kind == MediaKind.show)
        ? t.search.kindYear(kind: item.kind.label, year: year)
        : year?.toString() ?? item.displaySubtitle;
    return KTvFocusable(
      index: index,
      borderRadius: radius,
      semanticLabel: item.displayTitle,
      onSelect: onSelect,
      onKeyEvent: (_, event) => onKey(event),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: shape.width,
          height: shape.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: OptimizedMediaImage(
                  client: client,
                  imagePath: art.path,
                  width: shape.width,
                  height: shape.height,
                  imageType: art.type,
                  fadeInDuration: const Duration(milliseconds: 120),
                  placeholder: (_, _) => const PlaceholderContainer(),
                  errorWidget: (_, _, _) => const PlaceholderContainer(),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.5, 1],
                    colors: [Color(0x00000000), Color(0xD9000000)],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KText.section.copyWith(fontSize: 21, fontWeight: FontWeight.w700, height: 1.1),
                    ),
                    if (meta != null && meta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KText.callout.copyWith(fontSize: 16, color: KColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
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
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.person,
    required this.index,
    required this.client,
    required this.onSelect,
    required this.onKey,
  });

  final MediaPerson person;
  final int index;
  final MediaServerClient? client;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KTvFocusable(
            index: index,
            scale: 1.1,
            borderRadius: BorderRadius.circular(65),
            semanticLabel: person.name,
            onSelect: onSelect,
            onKeyEvent: (_, event) => onKey(event),
            child: ClipOval(
              child: SizedBox.square(
                dimension: 130,
                child: ColoredBox(
                  color: KColors.surface,
                  child: OptimizedMediaImage(
                    client: client,
                    imagePath: person.thumbPath,
                    width: 130,
                    height: 130,
                    fit: BoxFit.cover,
                    fallbackIcon: Symbols.person_rounded,
                    imageType: ImageType.avatar,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            person.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: KText.callout.copyWith(fontSize: 20, fontWeight: FontWeight.w600, color: KColors.text),
          ),
        ],
      ),
    );
  }
}
