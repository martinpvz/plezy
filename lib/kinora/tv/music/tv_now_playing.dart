import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/lyrics.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../widgets/media_context_menu.dart';
import '../../../widgets/music/repeat_mode.dart';
import '../tv_button.dart';
import '../tv_text_swap.dart';
import '../tv_tokens.dart';
import 'tv_lyrics_view.dart';
import 'tv_music_art.dart';
import 'tv_music_widgets.dart';
import 'tv_queue_panel.dart';
import 'tv_seek_bar.dart';

/// The TV now-playing page (draw it in a [KTvCanvas]): the cover large at the
/// left over its own colours, blurred and darkened (one baked bitmap), and at
/// the right "album · year", the song, the artist, the progress line and the
/// controls, with "Letra" and "A continuación" under them.
///
/// D-pad: play / pause has focus first. Left / Right rove the controls, Up goes
/// to the progress line (Left / Right there seek 10 s) and from it to "…"
/// (the song's menu and the sleep timer), Down goes to the two pills. "Letra"
/// puts the lyrics in the right half (Back closes them), "A continuación" opens
/// the queue as a side panel. The focus nodes live as long as the page, so a
/// song change keeps focus where it was.
class KTvNowPlayingPage extends StatefulWidget {
  const KTvNowPlayingPage({
    super.key,
    required this.service,
    required this.track,
    required this.client,
    required this.source,
    required this.lyricsFor,
    required this.onBack,
    this.sourceLabel,
    this.menuEntries = const [],
  });

  final MusicPlaybackService service;
  final MediaItem track;
  final MediaServerClient? client;

  /// "Costa · 2021": where the queue comes from (null: nothing to show).
  final String? source;

  /// Its spoken form ("Reproduciendo desde Costa · 2021").
  final String? sourceLabel;
  final Future<Lyrics?> Function(MediaItem track) lyricsFor;
  final VoidCallback onBack;

  /// Added to the song's menu ("…"): the sleep timer.
  final List<MediaMenuExtraEntry> menuEntries;

  @override
  State<KTvNowPlayingPage> createState() => KTvNowPlayingPageState();
}

class KTvNowPlayingPageState extends State<KTvNowPlayingPage> with SingleTickerProviderStateMixin {
  /// Both halves keep the page margin: the cover on the left one, the text column on the right one.
  static const double _coverSide = 640;
  static const double _textLeft = KTv.padH + _coverSide + 120;

  late final KTvMusicArt _art = KTvMusicArt(vsync: this);

  /// The page's artwork (tests).
  @visibleForTesting
  KTvMusicArt get art => _art;
  final GlobalKey<MediaContextMenuState> _menuKey = GlobalKey<MediaContextMenuState>();

  final FocusNode _overflow = FocusNode(debugLabel: 'tv_np_overflow');
  final FocusNode _seek = FocusNode(debugLabel: 'tv_np_seek');
  final FocusNode _shuffle = FocusNode(debugLabel: 'tv_np_shuffle');
  final FocusNode _previous = FocusNode(debugLabel: 'tv_np_previous');
  final FocusNode _play = FocusNode(debugLabel: 'tv_np_play');
  final FocusNode _next = FocusNode(debugLabel: 'tv_np_next');
  final FocusNode _repeat = FocusNode(debugLabel: 'tv_np_repeat');
  final FocusNode _lyricsPill = FocusNode(debugLabel: 'tv_np_lyrics_pill');
  final FocusNode _queuePill = FocusNode(debugLabel: 'tv_np_queue_pill');
  final FocusNode _lyricsPane = FocusNode(debugLabel: 'tv_np_lyrics_pane');

  bool _showLyrics = false;

  /// Whether the lyrics are open (tests).
  @visibleForTesting
  bool get lyricsOpen => _showLyrics;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncArt();
  }

  @override
  void didUpdateWidget(KTvNowPlayingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncArt();
  }

  void _syncArt() {
    final path = widget.track.thumbPath;
    if (_art.isShowing(path)) return;
    _art.show(
      context,
      KTvMusicArt.providerFor(context, client: widget.client, imagePath: path, side: _coverSide),
      key: path,
    );
  }

  @override
  void dispose() {
    _art.dispose();
    for (final node in [
      _overflow,
      _seek,
      _shuffle,
      _previous,
      _play,
      _next,
      _repeat,
      _lyricsPill,
      _queuePill,
      _lyricsPane,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  MusicPlaybackService get _service => widget.service;

  void _openLyrics() {
    setState(() => _showLyrics = true);
    kTvMusicAfterFrame(() {
      if (mounted && _showLyrics) _lyricsPane.requestFocus();
    });
  }

  void _closeLyrics() {
    if (!_showLyrics) return;
    setState(() => _showLyrics = false);
    kTvMusicAfterFrame(() {
      if (mounted) _lyricsPill.requestFocus();
    });
  }

  void _back() {
    if (_showLyrics) {
      _closeLyrics();
    } else {
      widget.onBack();
    }
  }

  void _showMenu() => _menuKey.currentState?.showContextMenu(context);

  Future<void> _seekBy(Duration delta) async {
    final length = _service.duration ?? Duration.zero;
    var target = _service.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (length > Duration.zero && target > length) target = length;
    await _service.seek(target);
  }

  KeyEventResult _rootKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.mediaPlayPause) {
        unawaited(_service.togglePlayPause());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaPlay) {
        unawaited(_service.play());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaPause) {
        unawaited(_service.pause());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaTrackNext) {
        unawaited(_service.next());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaTrackPrevious) {
        unawaited(_service.previous());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaFastForward) {
        unawaited(_seekBy(const Duration(seconds: 10)));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaRewind) {
        unawaited(_seekBy(const Duration(seconds: -10)));
        return KeyEventResult.handled;
      }
    }
    return handleBackKeyAction(event, _back);
  }

  /// D-pad for a control of the transport row: Left / Right to its neighbours (null: the edge), Up to the
  /// progress line and Down to a pill.
  FocusOnKeyEventCallback _transportKeys({FocusNode? left, FocusNode? right, required FocusNode down}) => kTvMusicKeys(
    up: _seek.requestFocus,
    down: down.requestFocus,
    left: left?.requestFocus ?? () {},
    right: right?.requestFocus ?? () {},
  );

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final service = _service;
    final source = widget.source;
    final artist = track.trackArtistTitle;
    final loading = service.status == MusicPlaybackStatus.loading;

    return PopScope(
      canPop: !_showLyrics,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showLyrics) _closeLyrics();
      },
      child: Focus(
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
              width: _coverSide,
              child: Center(
                child: KTvMusicCover(art: _art, side: _coverSide, fallbackIcon: Symbols.music_note_rounded),
              ),
            ),
            Positioned(
              left: _textLeft,
              right: KTv.padH,
              top: 0,
              bottom: 0,
              child: _showLyrics ? _lyricsColumn(track, artist) : _controlsColumn(track, artist, source, loading),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lyricsColumn(MediaItem track, String? artist) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 96),
        KTvTextSwap(
          child: Column(
            key: ValueKey(track.globalKey),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KTvMusic.text(40, weight: FontWeight.w800, height: 1.15),
              ),
              if (artist != null && artist.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KTvMusic.text(26, weight: FontWeight.w500, color: KTvMusic.grey),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: KTvLyricsView(lyricsFuture: widget.lyricsFor(track), focusNode: _lyricsPane),
        ),
      ],
    );
  }

  Widget _controlsColumn(MediaItem track, String? artist, String? source, bool loading) {
    final service = _service;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: source == null
                  ? const SizedBox(height: 40)
                  : Semantics(
                      label: widget.sourceLabel,
                      excludeSemantics: widget.sourceLabel != null,
                      child: KTvTextSwap(
                        child: Text(
                          source,
                          key: ValueKey(source),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KTvMusic.text(26, weight: FontWeight.w600, color: KTvMusic.quiet),
                        ),
                      ),
                    ),
            ),
            MediaContextMenu(
              key: _menuKey,
              item: track,
              extraEntries: widget.menuEntries,
              child: KTvMusicButton(
                icon: Symbols.more_horiz_rounded,
                label: MaterialLocalizations.of(context).showMenuTooltip,
                diameter: 72,
                glyph: 40,
                focusNode: _overflow,
                onSelect: _showMenu,
                onKeyEvent: kTvMusicKeys(
                  down: _seek.requestFocus,
                  trap: {LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight},
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        KTvTextSwap(
          child: Column(
            key: ValueKey(track.globalKey),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                track.title ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KTvMusic.text(64, weight: FontWeight.w800, height: 1.1),
              ),
              if (artist != null && artist.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KTvMusic.text(34, weight: FontWeight.w500, color: KTvMusic.grey),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 40),
        Align(
          alignment: Alignment.centerLeft,
          child: KTvSeekBar(
            width: double.infinity,
            trackKey: track.globalKey,
            focusNode: _seek,
            onUp: _overflow.requestFocus,
            onDown: _play.requestFocus,
          ),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            KTvMusicButton(
              icon: Symbols.shuffle_rounded,
              label: t.common.shuffle,
              diameter: 96,
              glyph: 44,
              toggle: true,
              on: service.shuffled,
              focusNode: _shuffle,
              onSelect: service.toggleShuffle,
              onKeyEvent: _transportKeys(right: _previous, down: _lyricsPill),
            ),
            KTvMusicButton(
              icon: Symbols.skip_previous_rounded,
              label: t.music.previousTrack,
              diameter: 96,
              glyph: 48,
              fill: KTvMusic.fillLight,
              focusNode: _previous,
              onSelect: () => unawaited(service.previous()),
              onKeyEvent: _transportKeys(left: _shuffle, right: _play, down: _lyricsPill),
            ),
            KTvMusicButton(
              icon: service.isPlaying ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
              label: service.isPlaying ? t.common.pause : t.common.play,
              diameter: 120,
              glyph: 60,
              fill: KTvMusic.fill,
              loading: loading,
              autofocus: true,
              focusNode: _play,
              onSelect: () => unawaited(service.togglePlayPause()),
              onKeyEvent: _transportKeys(left: _previous, right: _next, down: _lyricsPill),
            ),
            KTvMusicButton(
              icon: Symbols.skip_next_rounded,
              label: t.music.nextTrack,
              diameter: 96,
              glyph: 48,
              fill: KTvMusic.fillLight,
              focusNode: _next,
              onSelect: () => unawaited(service.next()),
              onKeyEvent: _transportKeys(left: _play, right: _repeat, down: _queuePill),
            ),
            KTvMusicButton(
              icon: service.repeatMode == MusicRepeatMode.one ? Symbols.repeat_one_rounded : Symbols.repeat_rounded,
              label: repeatModeLabel(service.repeatMode),
              diameter: 96,
              glyph: 44,
              toggle: true,
              on: service.repeatMode != MusicRepeatMode.off,
              focusNode: _repeat,
              onSelect: () => service.setRepeatMode(nextRepeatMode(service.repeatMode)),
              onKeyEvent: _transportKeys(left: _next, down: _queuePill),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KTvButton(
              label: t.music.lyrics,
              icon: Symbols.lyrics_rounded,
              focusNode: _lyricsPill,
              onSelect: _openLyrics,
              onKeyEvent: kTvMusicKeys(
                up: _play.requestFocus,
                right: _queuePill.requestFocus,
                trap: {LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowDown},
              ),
            ),
            const SizedBox(width: KTv.buttonGap),
            KTvButton(
              label: t.music.upNext,
              icon: Symbols.queue_music_rounded,
              focusNode: _queuePill,
              onSelect: () => unawaited(showKTvQueuePanel(context)),
              onKeyEvent: kTvMusicKeys(
                up: _play.requestFocus,
                left: _lyricsPill.requestFocus,
                trap: {LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowDown},
              ),
            ),
          ],
        ),
      ],
    );
  }
}
