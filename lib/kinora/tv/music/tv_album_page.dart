import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/media_context_menu.dart';
import '../../loader.dart';
import '../tv_button.dart';
import '../tv_text_swap.dart';
import '../tv_tokens.dart';
import 'tv_music_art.dart';
import 'tv_music_widgets.dart';
import 'tv_track_row.dart';

/// The TV album page (draw it in a [KTvCanvas]): the cover large at the left
/// over its own colours (one baked, blurred and darkened bitmap), the title,
/// the artist, "year · songs · duration" and the buttons "Reproducir",
/// "Aleatorio" and "…" (the album's menu: instant mix, download, mark as
/// played); at the right the track list with number, title and duration, the
/// song that is playing marked with the equalizer.
///
/// D-pad: focus starts on "Reproducir". Down (or Right from the last button)
/// reaches the tracks, Left or Back from a track returns to the buttons, Back
/// from the buttons leaves. Select on a track plays the album from it; Right on
/// a track moves to its "…" (that song's menu).
class KTvAlbumPage extends StatefulWidget {
  const KTvAlbumPage({
    super.key,
    required this.album,
    required this.client,
    required this.tracks,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onPlay,
    required this.onShuffle,
    required this.onPlayTrack,
    required this.onBack,
    this.onRefresh,
    this.isOffline = false,
  });

  final MediaItem album;
  final MediaServerClient? client;
  final List<MediaItem> tracks;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final void Function(MediaItem track) onPlayTrack;
  final VoidCallback onBack;

  /// A track's menu changed it (marked as played, ...).
  final void Function(MediaItem source)? onRefresh;
  final bool isOffline;

  @override
  State<KTvAlbumPage> createState() => KTvAlbumPageState();
}

/// A row of the list: a disc header ([disc] set) or the track at [track].
class _Entry {
  const _Entry.header(int this.disc) : track = null;
  const _Entry.track(int this.track) : disc = null;

  final int? disc;
  final int? track;
}

class KTvAlbumPageState extends State<KTvAlbumPage> with SingleTickerProviderStateMixin {
  static const double _extent = 80;
  static const double _cover = 440;
  static const double _listPadding = 24;

  late final KTvMusicArt _art = KTvMusicArt(vsync: this);
  final ScrollController _scroll = ScrollController();
  late final KTvIndexFocus _rows = KTvIndexFocus(scroll: _scroll, extent: _extent, debugLabel: 'album_row');
  final FocusNode _play = FocusNode(debugLabel: 'tv_album_play');
  final FocusNode _shuffle = FocusNode(debugLabel: 'tv_album_shuffle');
  final FocusNode _more = FocusNode(debugLabel: 'tv_album_more');
  final FocusNode _retry = FocusNode(debugLabel: 'tv_album_retry');
  final GlobalKey<MediaContextMenuState> _albumMenu = GlobalKey<MediaContextMenuState>();
  final Map<String, GlobalKey<MediaContextMenuState>> _trackMenus = {};

  /// The button focus last rested on (where Left / Back from the tracks returns).
  late FocusNode _lastButton;
  List<_Entry> _entries = const [];

  /// The page's artwork (tests).
  @visibleForTesting
  KTvMusicArt get art => _art;

  @override
  void initState() {
    super.initState();
    _lastButton = _play;
    _buildEntries();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncArt();
  }

  @override
  void didUpdateWidget(KTvAlbumPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tracks, widget.tracks)) _buildEntries();
    _syncArt();
  }

  void _syncArt() {
    final path = widget.album.thumbPath;
    if (_art.isShowing(path)) return;
    _art.show(
      context,
      KTvMusicArt.providerFor(context, client: widget.client, imagePath: path, side: _cover),
      key: path,
    );
  }

  @override
  void dispose() {
    _art.dispose();
    _rows.dispose();
    _scroll.dispose();
    for (final node in [_play, _shuffle, _more, _retry]) {
      node.dispose();
    }
    super.dispose();
  }

  void _buildEntries() {
    final tracks = widget.tracks;
    final multiDisc = tracks.map((t) => t.discNumber ?? 1).toSet().length > 1;
    final entries = <_Entry>[];
    for (var i = 0; i < tracks.length; i++) {
      final disc = tracks[i].discNumber ?? 1;
      final previous = i > 0 ? (tracks[i - 1].discNumber ?? 1) : null;
      if (multiDisc && disc != previous) entries.add(_Entry.header(disc));
      entries.add(_Entry.track(i));
    }
    _entries = entries;
    _rows.count = entries.length;
  }

  int get _firstTrackEntry => _entries.indexWhere((e) => e.track != null);

  /// Focus the track list (or the Retry button of a failed load): the song playing now when it is on this page, else the one focus rested on,
  /// else the first.
  void _focusTracks() {
    if (_entries.isEmpty) {
      if (widget.error != null) _retry.requestFocus();
      return;
    }
    final current = context.read<MusicPlaybackService>().currentTrack?.globalKey;
    var target = _rows.last;
    if (target < 0 || target >= _entries.length || _entries[target].track == null) {
      target = _entries.indexWhere((e) => e.track != null && widget.tracks[e.track!].globalKey == current);
      if (target < 0) target = _firstTrackEntry;
    }
    _rows.focus(target);
  }

  void _focusButtons() => _lastButton.requestFocus();

  /// The Retry button goes away with the error: focus waits on "Reproducir".
  void _retryLoad() {
    _play.requestFocus();
    widget.onRetry();
  }

  void _back() {
    if (_rows.hasFocus) {
      _focusButtons();
    } else {
      widget.onBack();
    }
  }

  KeyEventResult _rootKey(FocusNode node, KeyEvent event) => handleBackKeyAction(event, _back);

  /// Moves from the row [entry] to the next / previous track (skipping disc headers).
  void _stepRow(int entry, int delta) {
    var j = entry + delta;
    while (j >= 0 && j < _entries.length && _entries[j].track == null) {
      j += delta;
    }
    if (j < 0) {
      if (delta < 0) _focusButtons();
      return;
    }
    if (j >= _entries.length) return;
    // A disc header above the first track of a disc scrolls into view with it.
    _rows.focus(j);
  }

  GlobalKey<MediaContextMenuState> _menuKeyFor(MediaItem track) =>
      _trackMenus.putIfAbsent(track.globalKey, GlobalKey<MediaContextMenuState>.new);

  void _showAlbumMenu() => _albumMenu.currentState?.showContextMenu(context);

  @override
  Widget build(BuildContext context) {
    final album = widget.album;
    final artist = album.albumArtistTitle;
    final tracks = widget.tracks;
    final totalMs = tracks.fold<int>(0, (sum, item) => sum + (item.durationMs ?? 0));
    final meta = <String>[
      if (album.year != null) '${album.year}',
      if (tracks.isNotEmpty) t.music.trackCount(n: tracks.length),
      if (totalMs > 0) formatDurationTextual(totalMs),
    ];

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _rootKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: KTvMusicBackdrop(art: _art)),
          Positioned(
            left: KTv.padH,
            top: 0,
            bottom: 0,
            width: 680,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KTvMusicCover(art: _art, side: _cover, radius: 28, fallbackIcon: Symbols.album_rounded),
                const SizedBox(height: 32),
                Text(
                  album.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KTvMusic.text(52, weight: FontWeight.w800, height: 1.1),
                ),
                if (artist != null && artist.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KTvMusic.text(30, weight: FontWeight.w500, color: KTvMusic.grey),
                    ),
                  ),
                if (meta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    // The count and the length arrive with the tracks.
                    child: KTvTextSwap(
                      child: Text(
                        toBulletedString(meta),
                        key: ValueKey(toBulletedString(meta)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KTvMusic.text(24, weight: FontWeight.w500, color: KTvMusic.quiet),
                      ),
                    ),
                  ),
                const SizedBox(height: 32),
                _buttons(),
              ],
            ),
          ),
          Positioned(left: 800, right: KTv.padH, top: 40, bottom: 40, child: _right(context)),
        ],
      ),
    );
  }

  Widget _buttons() {
    ValueChanged<bool> remember(FocusNode node) => (focused) {
      if (focused) _lastButton = node;
    };
    return Row(
      children: [
        Flexible(
          child: KTvButton(
            label: t.common.play,
            icon: Symbols.play_arrow_rounded,
            autofocus: true,
            focusNode: _play,
            onFocusChange: remember(_play),
            onSelect: widget.onPlay,
            onKeyEvent: kTvMusicKeys(
              right: _shuffle.requestFocus,
              down: _focusTracks,
              trap: {LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowLeft},
            ),
          ),
        ),
        const SizedBox(width: KTv.buttonGap),
        Flexible(
          child: KTvButton(
            label: t.music.shuffleShort,
            icon: Symbols.shuffle_rounded,
            focusNode: _shuffle,
            onFocusChange: remember(_shuffle),
            onSelect: widget.onShuffle,
            onKeyEvent: kTvMusicKeys(
              left: _play.requestFocus,
              right: _more.requestFocus,
              down: _focusTracks,
              trap: {LogicalKeyboardKey.arrowUp},
            ),
          ),
        ),
        const SizedBox(width: KTv.buttonGap),
        MediaContextMenu(
          key: _albumMenu,
          item: widget.album,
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
            onSelect: _showAlbumMenu,
            onKeyEvent: kTvMusicKeys(
              left: _shuffle.requestFocus,
              right: _focusTracks,
              down: _focusTracks,
              trap: {LogicalKeyboardKey.arrowUp},
            ),
          ),
        ),
      ],
    );
  }

  Widget _right(BuildContext context) {
    if (widget.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.error!,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: KTvMusic.text(28, weight: FontWeight.w500, color: KTvMusic.grey),
            ),
            const SizedBox(height: 28),
            KTvButton(
              label: t.common.retry,
              icon: Symbols.refresh_rounded,
              focusNode: _retry,
              onSelect: _retryLoad,
              onKeyEvent: kTvMusicKeys(left: _play.requestFocus),
            ),
          ],
        ),
      );
    }
    if (widget.tracks.isEmpty) {
      return Center(
        child: widget.loading
            ? const KLoader(size: 56, color: KTvMusic.quiet)
            : Text(
                t.messages.noItemsAvailable,
                textAlign: TextAlign.center,
                style: KTvMusic.text(28, weight: FontWeight.w500, color: KTvMusic.quiet),
              ),
      );
    }
    final current = context.select<MusicPlaybackService, String?>((s) => s.currentTrack?.globalKey);
    final tracks = widget.tracks;
    final list = ListView.builder(
      controller: _scroll,
      itemExtent: _extent,
      padding: const EdgeInsets.symmetric(vertical: _listPadding),
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final entry = _entries[index];
        final disc = entry.disc;
        if (disc != null) {
          return Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Text(
                t.music.discNumber(n: disc),
                style: KTvMusic.text(24, weight: FontWeight.w700, color: KTvMusic.quiet),
              ),
            ),
          );
        }
        final item = tracks[entry.track!];
        final trackArtist = item.trackArtistTitle;
        final subtitle = trackArtist != null && trackArtist.isNotEmpty && trackArtist != item.albumArtistTitle
            ? trackArtist
            : null;
        final length = item.durationMs;
        final menuKey = _menuKeyFor(item);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: MediaContextMenu(
            key: menuKey,
            item: item,
            isOffline: widget.isOffline,
            onRefresh: widget.onRefresh,
            child: KTvTrackRow(
              title: item.title ?? '',
              subtitle: subtitle,
              lead: item.trackNumber != null ? '${item.trackNumber}' : '${entry.track! + 1}',
              trailing: length != null && length > 0 ? formatDurationTimestamp(Duration(milliseconds: length)) : null,
              current: item.globalKey == current,
              height: _extent - 4,
              focusNode: _rows.nodeAt(index),
              actionIcon: kTvTrackMoreIcon,
              actionLabel: MaterialLocalizations.of(context).showMenuTooltip,
              onAction: () => menuKey.currentState?.showContextMenu(context),
              onSelect: () => widget.onPlayTrack(item),
              onLeft: _focusButtons,
              onKeyEvent: kTvMusicKeys(up: () => _stepRow(index, -1), down: () => _stepRow(index, 1)),
            ),
          ),
        );
      },
    );
    // A list that fits sits in the middle, level with the cover and the buttons at its left.
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: _entries.length * _extent + 2 * _listPadding),
        child: list,
      ),
    );
  }
}
