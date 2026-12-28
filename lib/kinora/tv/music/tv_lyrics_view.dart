import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/lyrics.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../widgets/app_icon.dart';
import '../../loader.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';
import 'tv_music_widgets.dart';

/// The lyrics of the TV now-playing page: large lines in the right half, the
/// line being sung white and the rest grey, dimmer the further they are (so
/// none is cut at the edges), scrolled to keep it under the top third. Unsynced lyrics are all white and scroll with the D-pad.
///
/// The view and the highlighted line follow the song. Up / Down move the
/// highlight (synced) or scroll (unsynced): from then on the view stays where
/// the reader took it, and follows again at the first new line sung after
/// [resumeAfter] without a key. Select seeks to the highlighted line, and
/// follows from there. Back is the host's (it closes the pane).
/// The view only changes when the sung line does: nothing repaints per frame.
class KTvLyricsView extends StatefulWidget {
  const KTvLyricsView({super.key, required this.lyricsFuture, required this.focusNode});

  final Future<Lyrics?> lyricsFuture;
  final FocusNode focusNode;

  /// How long after the last Up / Down the view goes back to the sung line.
  static const Duration resumeAfter = Duration(seconds: 5);

  @override
  State<KTvLyricsView> createState() => _KTvLyricsViewState();
}

class _KTvLyricsViewState extends State<KTvLyricsView> {
  static const double _unsyncedStep = 120;

  /// Opacity of a line 1, 2, ... away from the current one. By the distances where the pane's edges are (four lines
  /// up, eight down) there is almost nothing left to cut, without a mask over half the screen.
  static const List<double> _dimAbove = [0.40, 0.30, 0.16, 0.05];
  static const List<double> _dimBelow = [0.45, 0.42, 0.38, 0.32, 0.25, 0.17, 0.09, 0.04];

  static double _dim(int distance) {
    final steps = distance < 0 ? _dimAbove : _dimBelow;
    final i = distance.abs() - 1;
    return i < steps.length ? steps[i] : steps.last;
  }

  final ScrollController _scroll = ScrollController();
  Lyrics? _lyrics;
  bool _loading = true;
  List<GlobalKey> _keys = const [];
  StreamSubscription<Duration>? _sub;
  int _active = -1;
  int _highlight = 0;
  late bool _focused = widget.focusNode.hasFocus;

  /// Reading another part of the lyrics with the D-pad: the song does not move the view.
  bool _browsing = false;
  Timer? _browseTimer;

  @override
  void initState() {
    super.initState();
    _resolve(widget.lyricsFuture);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= context.read<MusicPlaybackService>().positionStream.listen(_onPosition);
  }

  @override
  void didUpdateWidget(KTvLyricsView old) {
    super.didUpdateWidget(old);
    if (widget.lyricsFuture == old.lyricsFuture) return;
    _stopBrowsing();
    setState(() {
      _lyrics = null;
      _loading = true;
      _active = -1;
      _highlight = 0;
      _keys = const [];
    });
    _resolve(widget.lyricsFuture);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _browseTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _resolve(Future<Lyrics?> future) {
    future
        .then((lyrics) {
          if (!mounted || widget.lyricsFuture != future) return;
          setState(() {
            _lyrics = lyrics;
            _loading = false;
            _keys = List.generate(lyrics?.lines.length ?? 0, (_) => GlobalKey());
          });
          _onPosition(context.read<MusicPlaybackService>().position, animate: false);
        })
        .catchError((Object _) {
          if (!mounted || widget.lyricsFuture != future) return;
          setState(() {
            _lyrics = null;
            _loading = false;
          });
        });
  }

  int _activeFor(Duration position) {
    final lines = _lyrics?.lines;
    if (lines == null) return -1;
    final ms = position.inMilliseconds;
    var best = -1;
    for (var i = 0; i < lines.length; i++) {
      final start = lines[i].startMs;
      if (start != null && start <= ms) best = i;
    }
    return best;
  }

  void _onPosition(Duration position, {bool animate = true}) {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced) return;
    final index = _activeFor(position);
    if (index == _active) return;
    setState(() {
      _active = index;
      if (!_browsing) _highlight = math.max(0, index);
    });
    if (!_browsing) _reveal(_highlight, animate: animate);
  }

  /// Each Up / Down starts the wait again. Its end moves nothing by itself: the next line sung does, so a paused song
  /// never takes the reader away.
  void _browse() {
    _browsing = true;
    _browseTimer?.cancel();
    _browseTimer = Timer(KTvLyricsView.resumeAfter, () => _browsing = false);
  }

  void _stopBrowsing() {
    _browsing = false;
    _browseTimer?.cancel();
    _browseTimer = null;
  }

  void _reveal(int index, {bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || index >= _keys.length) return;
      final lineContext = _keys[index].currentContext;
      if (lineContext == null) return;
      unawaited(
        Scrollable.ensureVisible(
          lineContext,
          alignment: 0.33,
          duration: animate ? KTv.scrollDuration : Duration.zero,
          curve: KTvKeyRepeat.curve,
        ),
      );
    });
  }

  void _move(int delta) {
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.lines.isEmpty) return;
    if (!lyrics.synced) {
      if (!_scroll.hasClients) return;
      final target = (_scroll.offset + delta * _unsyncedStep).clamp(
        _scroll.position.minScrollExtent,
        _scroll.position.maxScrollExtent,
      );
      unawaited(
        _scroll.animateTo(
          target,
          duration: KTvKeyRepeat.pick(KTv.scrollDuration, KTvKeyRepeat.fastScroll),
          curve: KTvKeyRepeat.curve,
        ),
      );
      return;
    }
    _browse();
    final next = (_highlight + delta).clamp(0, lyrics.lines.length - 1);
    if (next == _highlight) return;
    setState(() => _highlight = next);
    _reveal(next);
  }

  void _seekTo(int index) {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced || index < 0 || index >= lyrics.lines.length) return;
    final start = lyrics.lines[index].startMs;
    if (start == null) return;
    _stopBrowsing();
    unawaited(context.read<MusicPlaybackService>().seek(Duration(milliseconds: start)));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key.isUpKey) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    if (key.isSelectKey && event is KeyDownEvent) {
      _seekTo(_highlight);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    final lyrics = _lyrics;
    if (_loading) {
      body = const Center(child: KLoader(size: 48, color: KTvMusic.quiet));
    } else if (lyrics == null || lyrics.isEmpty) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Symbols.lyrics_rounded, size: 72, fill: 1, color: KTvMusic.quiet),
            const SizedBox(height: 20),
            Text(
              t.music.noLyrics,
              style: KTvMusic.text(32, weight: FontWeight.w600, color: KTvMusic.quiet),
            ),
          ],
        ),
      );
    } else {
      body = SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(0, 180, 0, 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (var i = 0; i < lyrics.lines.length; i++) _line(lyrics, i)],
        ),
      );
    }
    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() {
        _focused = focused;
        _stopBrowsing();
        if (focused && _active >= 0) _highlight = _active;
      }),
      child: ClipRect(child: body),
    );
  }

  Widget _line(Lyrics lyrics, int index) {
    final line = lyrics.lines[index];
    final synced = lyrics.synced;
    final active = synced && index == _active;
    final highlighted = synced && _focused && index == _highlight;
    final from = _focused ? _highlight : math.max(0, _active);
    final color = !synced
        ? const Color(0xE6FFFFFF)
        : active
        ? KTvMusic.white
        : index == from
        ? KTvMusic.grey
        : KTvMusic.white.withValues(alpha: _dim(index - from));
    return KeyedSubtree(
      key: _keys[index],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: highlighted ? const Color(0x1FFFFFFF) : const Color(0x00000000),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
        ),
        child: Text(
          line.text.isEmpty ? '…' : line.text,
          style: KTvMusic.text(
            synced ? 46 : 38,
            weight: active ? FontWeight.w800 : FontWeight.w700,
            color: color,
            height: 1.25,
          ),
        ),
      ),
    );
  }
}
