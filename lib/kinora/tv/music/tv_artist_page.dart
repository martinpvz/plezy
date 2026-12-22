import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/artist_discography.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/formatters.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/media_context_menu.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../loader.dart';
import '../tv_focus.dart';
import 'tv_music_art.dart';
import 'tv_music_widgets.dart';

/// The TV artist page (draw it in a [KTvCanvas]): the portrait round at the left over its own colours (one baked
/// backdrop), the name, genres, a short bio and the buttons "Reproducir", "Aleatorio", "Mezcla instantánea" (when the
/// server can) and "…"; under them the discography, one TV row of square album cards per group (Álbumes, Sencillos y
/// EP, ...).
///
/// D-pad: focus starts on "Reproducir"; Down reaches the first row (at the album it was last on), Up goes back to
/// the buttons; Left / Right walk a row; Select opens the album. Back from a row returns to the buttons, from the
/// buttons it leaves.
class KTvArtistPage extends StatefulWidget {
  const KTvArtistPage({
    super.key,
    required this.artist,
    required this.client,
    required this.groups,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onPlay,
    required this.onShuffle,
    required this.onOpenAlbum,
    required this.onBack,
    this.onInstantMix,
    this.onRefresh,
    this.isOffline = false,
  });

  final MediaItem artist;
  final MediaServerClient? client;
  final List<ArtistDiscographyGroup> groups;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// Null when the server has no instant mix: the button is left out.
  final VoidCallback? onInstantMix;
  final void Function(MediaItem album) onOpenAlbum;
  final VoidCallback onBack;
  final void Function(MediaItem source)? onRefresh;
  final bool isOffline;

  @override
  State<KTvArtistPage> createState() => KTvArtistPageState();
}

class KTvArtistPageState extends State<KTvArtistPage> with SingleTickerProviderStateMixin {
  static const double _portrait = 280;
  static const double _card = 220;
  static const double _gap = 24;
  static const double _slot = _card + _gap;
  static const double _side = 120;
  static const double _headerH = 470;
  static const double _groupH = 380;

  late final KTvMusicArt _art = KTvMusicArt(vsync: this);
  final ScrollController _page = ScrollController();
  final List<KTvIndexFocus> _rows = [];
  final List<ScrollController> _rowScrolls = [];
  final FocusNode _play = FocusNode(debugLabel: 'tv_artist_play');
  final FocusNode _shuffle = FocusNode(debugLabel: 'tv_artist_shuffle');
  final FocusNode _mix = FocusNode(debugLabel: 'tv_artist_mix');
  final FocusNode _more = FocusNode(debugLabel: 'tv_artist_more');
  final FocusNode _retry = FocusNode(debugLabel: 'tv_artist_retry');
  final GlobalKey<MediaContextMenuState> _artistMenu = GlobalKey<MediaContextMenuState>();
  final Map<String, GlobalKey<MediaContextMenuState>> _albumMenus = {};
  late FocusNode _lastButton;

  /// The album each row was last on, so that Down from the buttons lands back where it left.
  final List<int> _lastIndex = [];

  @visibleForTesting
  KTvMusicArt get art => _art;

  @override
  void initState() {
    super.initState();
    _lastButton = _play;
    _syncRows();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncArt();
  }

  @override
  void didUpdateWidget(KTvArtistPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.groups, widget.groups)) _syncRows();
    _syncArt();
  }

  void _syncArt() {
    final path = widget.artist.thumbPath;
    if (_art.isShowing(path)) return;
    _art.show(
      context,
      KTvMusicArt.providerFor(context, client: widget.client, imagePath: path, side: _portrait),
      key: path,
    );
  }

  void _syncRows() {
    while (_rows.length < widget.groups.length) {
      final scroll = ScrollController();
      _rowScrolls.add(scroll);
      _rows.add(KTvIndexFocus(scroll: scroll, extent: _slot, debugLabel: 'artist_row${_rows.length}'));
      _lastIndex.add(0);
    }
    for (var g = 0; g < widget.groups.length; g++) {
      _rows[g].count = widget.groups[g].items.length;
    }
  }

  @override
  void dispose() {
    _art.dispose();
    _page.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    for (final scroll in _rowScrolls) {
      scroll.dispose();
    }
    for (final node in [_play, _shuffle, _mix, _more, _retry]) {
      node.dispose();
    }
    super.dispose();
  }

  bool get _inRows => _rows.any((row) => row.hasFocus);

  void _focusButtons() {
    _scrollPageTo(0);
    _lastButton.requestFocus();
  }

  void _focusRow(int group, {int? index}) {
    if (group < 0 || group >= widget.groups.length) return;
    final count = widget.groups[group].items.length;
    if (count == 0) return;
    final to = (index ?? _lastIndex[group]).clamp(0, count - 1);
    _scrollToGroup(group);
    _rows[group].focus(to);
  }

  void _focusFirstRow() {
    if (widget.groups.isEmpty) {
      if (widget.error != null) _retry.requestFocus();
      return;
    }
    _focusRow(0);
  }

  void _scrollPageTo(double offset) {
    if (!_page.hasClients) return;
    final position = _page.position;
    final to = offset.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((to - position.pixels).abs() < 1) return;
    _page.animateTo(to, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  /// Keeps the row of [group] whole on the screen (the first one stays under the header).
  void _scrollToGroup(int group) {
    final top = _headerH + group * _groupH;
    final position = _page.hasClients ? _page.position : null;
    final view = position?.viewportDimension ?? 1080;
    _scrollPageTo(top + _groupH - (view - 40));
  }

  void _back() {
    if (_inRows) {
      _focusButtons();
    } else {
      widget.onBack();
    }
  }

  KeyEventResult _rootKey(FocusNode node, KeyEvent event) => handleBackKeyAction(event, _back);

  void _rowStep(int group, int index, int delta) {
    final row = _rows[group];
    row.step(index, delta);
  }

  void _rowVertical(int group, int index, int delta) {
    final to = group + delta;
    if (to < 0) {
      _focusButtons();
      return;
    }
    if (to >= widget.groups.length) return;
    _focusRow(to, index: index);
  }

  void _keepInView(int group, int index) {
    _lastIndex[group] = index;
    final scroll = _rowScrolls[group];
    if (!scroll.hasClients) return;
    final position = scroll.position;
    final left = _side + index * _slot;
    final right = left + _card;
    double? to;
    if (left - position.pixels < _side) {
      to = left - _side;
    } else if (right - position.pixels > position.viewportDimension - _side) {
      to = right - position.viewportDimension + _side;
    }
    if (to == null) return;
    scroll.animateTo(
      to.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  GlobalKey<MediaContextMenuState> _menuKeyFor(MediaItem album) =>
      _albumMenus.putIfAbsent(album.globalKey, GlobalKey<MediaContextMenuState>.new);

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _rootKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: KTvMusicBackdrop(art: _art)),
          ListView(
            controller: _page,
            physics: const NeverScrollableScrollPhysics(),
            scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
            padding: EdgeInsets.zero,
            children: [
              SizedBox(height: _headerH, child: _header()),
              ..._body(),
              const SizedBox(height: 40),
            ],
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final artist = widget.artist;
    final genres = artist.genres ?? const <String>[];
    final summary = artist.summary;
    return Padding(
      padding: const EdgeInsets.only(left: _side, right: 160, top: 90),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KTvMusicCover(art: _art, side: _portrait, circle: true, fallbackIcon: Symbols.artist_rounded),
          const SizedBox(width: 56),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                Text(
                  artist.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KTvMusic.text(60, weight: FontWeight.w800, height: 1.08),
                ),
                if (genres.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      toBulletedString(genres),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KTvMusic.text(26, weight: FontWeight.w500, color: KTvMusic.grey),
                    ),
                  ),
                if (summary != null && summary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KTvMusic.text(22, weight: FontWeight.w400, color: KTvMusic.quiet, height: 1.35),
                    ),
                  ),
                const Spacer(),
                _buttons(),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buttons() {
    ValueChanged<bool> remember(FocusNode node) => (focused) {
      if (focused) _lastButton = node;
    };
    final mix = widget.onInstantMix;
    final order = <FocusNode>[_play, _shuffle, if (mix != null) _mix, _more];
    FocusOnKeyEventCallback keys(FocusNode self) {
      final i = order.indexOf(self);
      return kTvMusicKeys(
        left: i > 0 ? order[i - 1].requestFocus : null,
        right: i < order.length - 1 ? order[i + 1].requestFocus : _focusFirstRow,
        down: _focusFirstRow,
        trap: {LogicalKeyboardKey.arrowUp, if (i == 0) LogicalKeyboardKey.arrowLeft},
      );
    }

    return Row(
      children: [
        KTvMusicPill(
          label: t.common.play,
          icon: Symbols.play_arrow_rounded,
          height: 68,
          fontSize: 26,
          autofocus: true,
          focusNode: _play,
          onFocusChange: remember(_play),
          onSelect: widget.onPlay,
          onKeyEvent: keys(_play),
        ),
        const SizedBox(width: 20),
        KTvMusicPill(
          label: t.music.shuffleShort,
          icon: Symbols.shuffle_rounded,
          height: 68,
          fontSize: 26,
          focusNode: _shuffle,
          onFocusChange: remember(_shuffle),
          onSelect: widget.onShuffle,
          onKeyEvent: keys(_shuffle),
        ),
        if (mix != null) ...[
          const SizedBox(width: 20),
          KTvMusicPill(
            label: t.music.instantMix,
            icon: Symbols.auto_awesome_rounded,
            height: 68,
            fontSize: 26,
            focusNode: _mix,
            onFocusChange: remember(_mix),
            onSelect: mix,
            onKeyEvent: keys(_mix),
          ),
        ],
        const SizedBox(width: 20),
        MediaContextMenu(
          key: _artistMenu,
          item: widget.artist,
          isOffline: widget.isOffline,
          onRefresh: widget.onRefresh,
          child: KTvMusicButton(
            icon: Symbols.more_horiz_rounded,
            label: MaterialLocalizations.of(context).showMenuTooltip,
            diameter: 68,
            glyph: 38,
            fill: KTvMusic.fill,
            focusNode: _more,
            onFocusChange: remember(_more),
            onSelect: () => _artistMenu.currentState?.showContextMenu(context),
            onKeyEvent: keys(_more),
          ),
        ),
      ],
    );
  }

  List<Widget> _body() {
    if (widget.error != null) {
      return [
        SizedBox(
          height: _groupH,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.error!,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: KTvMusic.text(28, weight: FontWeight.w500, color: KTvMusic.grey),
                ),
                const SizedBox(height: 24),
                KTvMusicPill(
                  label: t.common.retry,
                  icon: Symbols.refresh_rounded,
                  height: 68,
                  fontSize: 26,
                  focusNode: _retry,
                  onSelect: () {
                    // The button goes away with the error: focus waits on "Reproducir".
                    _play.requestFocus();
                    widget.onRetry();
                  },
                  onKeyEvent: kTvMusicKeys(up: _focusButtons, trap: {LogicalKeyboardKey.arrowDown}),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (widget.groups.isEmpty) {
      return [
        SizedBox(
          height: _groupH,
          child: Center(
            child: widget.loading
                ? const KLoader(size: 56, color: KTvMusic.quiet)
                : Text(
                    t.messages.noItemsAvailable,
                    style: KTvMusic.text(28, weight: FontWeight.w500, color: KTvMusic.quiet),
                  ),
          ),
        ),
      ];
    }
    return [for (var g = 0; g < widget.groups.length; g++) _group(g, widget.groups[g])];
  }

  String _title(DiscographyGroupKind kind) => switch (kind) {
    DiscographyGroupKind.albums => t.libraries.groupings.albums,
    DiscographyGroupKind.singlesAndEps => t.music.discography.singlesAndEps,
    DiscographyGroupKind.live => t.music.discography.live,
    DiscographyGroupKind.compilations => t.music.discography.compilations,
  };

  Widget _group(int g, ArtistDiscographyGroup group) {
    final row = _rows[g];
    return SizedBox(
      height: _groupH,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(_side, 0, _side, 16),
            child: Text(_title(group.kind), style: KTvMusic.text(30, weight: FontWeight.w700)),
          ),
          SizedBox(
            height: _groupH - 60,
            child: ListView.builder(
              controller: _rowScrolls[g],
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
              itemExtent: _slot,
              padding: const EdgeInsets.symmetric(horizontal: _side),
              clipBehavior: Clip.none,
              itemCount: group.items.length,
              itemBuilder: (context, i) => _albumCard(g, i, group.items[i], row),
            ),
          ),
        ],
      ),
    );
  }

  Widget _albumCard(int g, int i, MediaItem album, KTvIndexFocus row) {
    final count = widget.groups[g].items.length;
    final menuKey = _menuKeyFor(album);
    final year = album.year;
    return Padding(
      padding: const EdgeInsets.only(right: _gap, top: 12),
      child: MediaContextMenu(
        key: menuKey,
        item: album,
        isOffline: widget.isOffline,
        onRefresh: widget.onRefresh,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KTvFocusable(
                  focusNode: row.nodeAt(i),
                  scrollIntoView: false,
                  borderRadius: const BorderRadius.all(Radius.circular(22)),
                  onSelect: () => widget.onOpenAlbum(album),
                  onFocusChange: (focused) {
                    if (focused) _keepInView(g, i);
                  },
                  semanticLabel: album.displayTitle,
                  onKeyEvent: kTvMusicKeys(
                    left: i > 0 ? () => _rowStep(g, i, -1) : null,
                    right: i < count - 1 ? () => _rowStep(g, i, 1) : null,
                    up: () => _rowVertical(g, i, -1),
                    down: () => _rowVertical(g, i, 1),
                    contextMenu: () => menuKey.currentState?.showContextMenu(context),
                    trap: {LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowDown},
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(22)),
                    child: SizedBox(
                      width: _card,
                      height: _card,
                      child: OptimizedMediaImage(
                        client: widget.client,
                        imagePath: album.thumbPath,
                        imageType: ImageType.square,
                        width: _card,
                        height: _card,
                        fallbackIcon: Symbols.album_rounded,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  album.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KTvMusic.text(24, weight: FontWeight.w600),
                ),
                if (year != null)
                  Text(
                    '$year',
                    style: KTvMusic.text(21, weight: FontWeight.w500, color: KTvMusic.quiet),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
