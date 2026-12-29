import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../media/media_source_info.dart';
import '../../../mpv/mpv.dart';
import '../../../providers/playback_state_provider.dart';
import '../../../providers/watch_state_store.dart';
import '../../../services/download_storage_service.dart';
import '../../../services/settings_service.dart';
import '../../../utils/formatters.dart';
import '../../../utils/player_utils.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/placeholder_container.dart';
import '../../../widgets/settings_builder.dart';
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart' show kTvSpoilerArt;
import '../home/tv_rows.dart' show kinoraTvArtwork;
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_tokens.dart';

enum KTvStripTab { episodes, scenes }

const double _headerHeight = KTv.pillHeight;
const double _headerGap = 13;
const double _cardGap = 34;
const double _slot = KTv.wideCardW + _cardGap;
const double _captionGap = 24;
const double _metaHeight = 28;
const double _lineGap = 4;
const double _titleHeight = 32;
const double _listHeight = KTv.focusBleed + KTv.wideCardH + _captionGap + _metaHeight + _lineGap + _titleHeight;

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF), height: 1.2);

/// The row of episodes and scenes at the bottom of the TV player.
///
/// Laid out on the 1920 x 1080 canvas. Up from the top calls [onClose]; Back is the owner's.
class KTvPlayerStrip extends StatefulWidget {
  const KTvPlayerStrip({
    super.key,
    required this.player,
    required this.chapters,
    required this.showEpisodes,
    required this.onEpisodeSelected,
    required this.onClose,
    this.initialTab = KTvStripTab.episodes,
    this.serverId,
    this.canControl = true,
    this.onSeekRequested,
    this.onSeekCompleted,
    this.onActivity,
  });

  final Player player;
  final List<MediaChapter> chapters;

  /// The play queue may be shown.
  final bool showEpisodes;
  final ValueChanged<MediaItem> onEpisodeSelected;
  final VoidCallback onClose;
  final KTvStripTab initialTab;
  final String? serverId;

  /// Seeking allowed.
  final bool canControl;
  final Future<void> Function(Duration position)? onSeekRequested;
  final Function(Duration position)? onSeekCompleted;

  /// Called on every handled key.
  final VoidCallback? onActivity;

  /// What the row takes at the bottom of the canvas, for the owner's shade.
  static const double height = 480;

  @override
  State<KTvPlayerStrip> createState() => KTvPlayerStripState();
}

/// A row's scroll position, which can open anywhere: a long queue builds the cards round the episode playing, not
/// the ones on the way to it.
class _StripScroll extends ScrollController {
  _StripScroll() : super(keepScrollOffset: false);

  double? start;

  @override
  double get initialScrollOffset => start ?? 0;
}

class _StripRow extends KTvRowFocus {
  _StripRow(String label) : super(debugLabel: label) {
    slot = _slot;
  }

  final _StripScroll _scroll = _StripScroll();

  @override
  _StripScroll get scroll => _scroll;

  /// The card focus rested on since the strip was opened; null opens on the one playing.
  int? touched;

  late final KTvNav nav = KTvNav()..targets = [this];
}

class KTvPlayerStripState extends State<KTvPlayerStrip> {
  final FocusNode _root = FocusNode(debugLabel: 'strip', canRequestFocus: false, skipTraversal: true);
  final Map<KTvStripTab, _StripRow> _rows = {
    KTvStripTab.episodes: _StripRow('stripEpisodes'),
    KTvStripTab.scenes: _StripRow('stripScenes'),
  };
  final Map<KTvStripTab, FocusNode> _chips = {
    KTvStripTab.episodes: FocusNode(debugLabel: 'stripChip.episodes'),
    KTvStripTab.scenes: FocusNode(debugLabel: 'stripChip.scenes'),
  };

  late KTvStripTab _tab = widget.initialTab;
  late Stream<int?> _chapterIndex = _bindChapterIndex();

  List<MediaItem> _items = const [];
  (bool, bool, int, int)? _content;

  /// The queue entry of the focused card: a queue window that moves must not leave focus on another episode.
  int? _focusedEntry;

  /// Asked to focus before there was anything to focus.
  bool _wantsFocus = false;
  int _focusToken = 0;

  Stream<int?> _bindChapterIndex() {
    final chapters = widget.chapters;
    return widget.player.streams.position.map((p) => MediaChapter.indexAtPosition(p, chapters)).distinct();
  }

  @override
  void didUpdateWidget(KTvPlayerStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player) || !identical(oldWidget.chapters, widget.chapters)) {
      _chapterIndex = _bindChapterIndex();
    }
  }

  @override
  void dispose() {
    _root.dispose();
    for (final row in _rows.values) {
      row.dispose();
    }
    for (final node in _chips.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<MediaItem> get _queue => widget.showEpisodes ? context.read<PlaybackStateProvider>().loadedItems : const [];

  List<KTvStripTab> _available(List<MediaItem> items) => [
    if (items.isNotEmpty) KTvStripTab.episodes,
    if (widget.chapters.isNotEmpty) KTvStripTab.scenes,
  ];

  KTvStripTab? _shownTab(List<KTvStripTab> available) => available.contains(_tab) ? _tab : available.firstOrNull;

  /// The card of what is playing; null when the queue does not hold it.
  int? _playingIndex(KTvStripTab tab) {
    if (tab == KTvStripTab.scenes) {
      return MediaChapter.indexAtPosition(widget.player.state.position, widget.chapters);
    }
    final playback = context.read<PlaybackStateProvider>();
    final current = playback.currentPlayQueueItemID;
    if (current == null) return null;
    final index = _queue.indexWhere((item) => playback.playQueueItemIdFor(item) == current);
    return index < 0 ? null : index;
  }

  int _count(KTvStripTab tab) => tab == KTvStripTab.scenes ? widget.chapters.length : _queue.length;

  /// The scroll offset that leaves one card before [index]: what came just before stays in sight.
  double _offsetFor(int index, int count) => ((index - 1) * _slot).clamp(0.0, _maxOffset(count));

  double _maxOffset(int count) =>
      math.max(0, 2 * KTv.padH + count * _slot - _cardGap - MediaQuery.sizeOf(context).width);

  /// The episode or scene playing, scrolled into view.
  void requestInitialFocus() {
    final available = _available(_queue);
    final tab = _shownTab(available);
    if (tab == null) {
      _wantsFocus = true;
      return;
    }
    _wantsFocus = false;
    for (final row in _rows.values) {
      row
        ..touched = null
        ..scroll.start = null;
    }
    final count = _count(tab);
    final index = _playingIndex(tab) ?? 0;
    final row = _rows[tab]!;
    final offset = _offsetFor(index, count);
    row.scroll.start = offset;
    final moves = row.scroll.hasClients && (row.scroll.offset - offset).abs() > 0.5;
    if (moves) row.scroll.jumpTo(offset);
    // After a jump the cards are only where they will be once laid out again.
    _focusCard(tab, index, now: !moves);
  }

  /// Back into the row from its chip: where it was left, or on what is playing.
  void _enterRow(KTvStripTab tab) {
    final count = _count(tab);
    if (count == 0) return;
    final row = _rows[tab]!;
    final index = (row.touched ?? _playingIndex(tab) ?? 0).clamp(0, count - 1);
    _focusCard(tab, index);
  }

  void _focusCard(KTvStripTab tab, int index, {bool now = true, int tries = 0, int? token}) {
    final current = token ?? ++_focusToken;
    if (current != _focusToken) return;
    final row = _rows[tab]!;
    if (now && row.focusAt(index)) return;
    if (tries >= 6) return;
    if (tries > 0 && row.scroll.hasClients) {
      row.scroll.jumpTo(_offsetFor(index, _count(tab)));
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _focusCard(tab, index, tries: tries + 1, token: current);
      })
      ..scheduleFrame();
  }

  void _showTab(KTvStripTab tab) {
    if (tab == _tab) return;
    final left = _rows[_tab]!;
    left.scroll.start = left.touched != null && left.scroll.hasClients ? left.scroll.offset : null;
    _focusToken++;
    setState(() => _tab = tab);
  }

  KeyEventResult _onChipKey(KTvStripTab tab, KeyEvent event) {
    final key = event.logicalKey;
    if (key.isSelectKey) {
      if (event is KeyDownEvent) widget.onActivity?.call();
      return KeyEventResult.ignored;
    }
    if (!event.isActionable || !(key.isLeftKey || key.isRightKey || key.isUpKey || key.isDownKey)) {
      return KeyEventResult.ignored;
    }
    widget.onActivity?.call();
    if (key.isUpKey) {
      widget.onClose();
    } else if (key.isDownKey) {
      _enterRow(tab);
    } else {
      final other = key.isLeftKey ? KTvStripTab.episodes : KTvStripTab.scenes;
      if (other != tab) _chips[other]!.requestFocus();
    }
    return KeyEventResult.handled;
  }

  /// Left and Right are left to the row.
  KeyEventResult _onCardKey(KTvStripTab tab, bool chips, KeyEvent event) {
    final key = event.logicalKey;
    if (key.isSelectKey) {
      if (event is KeyDownEvent) widget.onActivity?.call();
      return KeyEventResult.ignored;
    }
    if (!event.isActionable) return KeyEventResult.ignored;
    if (key.isLeftKey || key.isRightKey) {
      widget.onActivity?.call();
      _focusToken++;
      return KeyEventResult.ignored;
    }
    if (!key.isUpKey && !key.isDownKey) return KeyEventResult.ignored;
    widget.onActivity?.call();
    if (key.isUpKey) {
      if (chips) {
        _chips[tab]!.requestFocus();
      } else {
        widget.onClose();
      }
    }
    return KeyEventResult.handled;
  }

  void _selectEpisode(MediaItem item, bool playing) {
    if (playing) {
      widget.onClose();
    } else {
      widget.onEpisodeSelected(item);
    }
  }

  Future<void> _seek(Duration position) async {
    if (!widget.canControl) return;
    final clamped = clampSeekPosition(widget.player, position);
    await (widget.onSeekRequested ?? widget.player.seek)(clamped);
    if (mounted) widget.onSeekCompleted?.call(clamped);
  }

  /// Keeps focus in the strip when what it was on goes away (chapters or the queue changing while it is open).
  void _followContent(List<MediaItem> items, List<KTvStripTab> available, PlaybackStateProvider playback) {
    final hadFocus = _root.hasFocus;
    final content = (items.isNotEmpty, widget.chapters.isNotEmpty, items.length, widget.chapters.length);
    final changed = _content != null && _content != content;
    _content = content;
    final moved = !identical(items, _items) && _moveWithEntry(items, playback);
    _items = items;

    if (_wantsFocus && available.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _wantsFocus) requestInitialFocus();
      });
    }
    if (!changed || !hadFocus || moved) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tab = _shownTab(_available(_queue));
      if (tab == null) {
        widget.onClose();
      } else if (!_root.hasFocus) {
        _enterRow(tab);
      }
    });
  }

  bool _moveWithEntry(List<MediaItem> items, PlaybackStateProvider playback) {
    final row = _rows[KTvStripTab.episodes]!;
    final at = row.touched;
    final entry = _focusedEntry;
    if (at == null || entry == null) return false;
    if (at < items.length && playback.playQueueItemIdFor(items[at]) == entry) return false;
    final index = items.indexWhere((item) => playback.playQueueItemIdFor(item) == entry);
    if (index < 0) return false;
    row.touched = index;
    final offset = _offsetFor(index, items.length);
    row.scroll.start = offset;
    if (!row.hasFocus) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (row.scroll.hasClients) row.scroll.jumpTo(offset);
      _focusCard(KTvStripTab.episodes, index, now: false);
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final playback = context.watch<PlaybackStateProvider>();
    // `loadedItems` is a new view on every read: compare by content.
    final loaded = widget.showEpisodes ? playback.loadedItems : const <MediaItem>[];
    final items = _sameItems(loaded, _items) ? _items : loaded;
    final available = _available(items);
    _followContent(items, available, playback);

    final tab = _shownTab(available);
    return Focus(
      focusNode: _root,
      child: tab == null ? const SizedBox.shrink() : _buildStrip(tab, available.length > 1, items, playback),
    );
  }

  static bool _sameItems(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  Widget _buildStrip(KTvStripTab tab, bool chips, List<MediaItem> items, PlaybackStateProvider playback) {
    _tab = tab;
    final current = playback.currentQueueItem;
    final queueLabel = (current?.isEpisode ?? false) ? t.kinoraPlayer.episodes : t.videoControls.queue;
    String label(KTvStripTab tab) => tab == KTvStripTab.episodes ? queueLabel : t.kinoraPlayer.scenes;

    final count = tab == KTvStripTab.scenes ? widget.chapters.length : items.length;
    final row = _rows[tab]!..count = count;
    final start = row.scroll.start;
    row.scroll.start = start == null ? _offsetFor(_playingIndex(tab) ?? 0, count) : math.min(start, _maxOffset(count));

    return SizedBox(
      width: double.infinity,
      height: KTvPlayerStrip.height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: _headerHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: KTv.padH),
              child: chips
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final chip in KTvStripTab.values) ...[
                          if (chip != KTvStripTab.values.first) const SizedBox(width: KTv.chipGap),
                          KTvButton(
                            label: label(chip),
                            size: KTvButtonSize.compact,
                            glass: true,
                            primary: chip == tab,
                            focusNode: _chips[chip],
                            onSelect: () => _showTab(chip),
                            onFocusChange: (focused) {
                              if (focused) _showTab(chip);
                            },
                            onKeyEvent: (_, event) => _onChipKey(chip, event),
                          ),
                        ],
                      ],
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Text(label(tab), style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700)),
                    ),
            ),
          ),
          const SizedBox(height: _headerGap),
          SizedBox(
            height: _listHeight,
            child: KTvRowHost(
              key: ValueKey(tab),
              focus: row,
              nav: row.nav,
              child: tab == KTvStripTab.episodes ? _episodes(row, chips, items, playback) : _scenes(row, chips),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(_StripRow row, int count, IndexedWidgetBuilder itemBuilder) => ListView.builder(
    controller: row.scroll,
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    addAutomaticKeepAlives: false,
    addSemanticIndexes: false,
    itemExtent: _slot,
    scrollCacheExtent: const ScrollCacheExtent.pixels(_slot),
    padding: const EdgeInsets.fromLTRB(KTv.padH, KTv.focusBleed, KTv.padH - _cardGap, 0),
    itemCount: count,
    itemBuilder: (context, index) => Padding(
      padding: const EdgeInsets.only(right: _cardGap),
      child: itemBuilder(context, index),
    ),
  );

  Widget _episodes(_StripRow row, bool chips, List<MediaItem> items, PlaybackStateProvider playback) {
    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      // Each card subscribes to its own watch state.
      builder: (context, hideSpoilers, _) => _list(
        row,
        items.length,
        (_, index) => Builder(
          builder: (context) {
            final item = context.withFreshWatchState(items[index]);
            final entry = playback.playQueueItemIdFor(items[index]);
            final playing = entry != null && entry == playback.currentPlayQueueItemID;
            final season = item.parentIndex;
            final number = item.index;
            final duration = item.durationMs;
            final meta = [
              if (item.isEpisode && season != null && number != null) seasonEpisodeCode(season, number),
              if (playing)
                t.kinoraPlayer.watchingNow
              else if (duration != null && duration > 0)
                formatDurationTextual(duration),
            ].join(' · ');
            final title = item.title ?? item.displayTitle;
            return _StripCard(
              index: index,
              meta: meta,
              title: title,
              onSelect: () => _selectEpisode(items[index], playing),
              onFocus: () {
                row.touched = index;
                _focusedEntry = entry;
              },
              onKeyEvent: (_, event) => _onCardKey(KTvStripTab.episodes, chips, event),
              art: _EpisodeArt(item: item, hide: hideSpoilers && item.shouldHideSpoiler),
              bar: playing ? _LiveBar(player: widget.player, fallbackMs: duration) : _savedBar(item),
            );
          },
        ),
      ),
    );
  }

  Widget? _savedBar(MediaItem item) {
    if (item.isWatched && !item.hasActiveProgress) return const _Bar(1);
    final duration = item.durationMs ?? 0;
    final offset = item.viewOffsetMs ?? 0;
    if (duration <= 0 || offset <= 0) return null;
    return _Bar(offset / duration);
  }

  Widget _scenes(_StripRow row, bool chips) {
    final chapters = widget.chapters;
    return StreamBuilder<int?>(
      stream: _chapterIndex,
      initialData: MediaChapter.indexAtPosition(widget.player.state.position, chapters),
      builder: (context, snapshot) => _list(row, chapters.length, (context, index) {
        final chapter = chapters[index];
        final time = formatDurationTimestamp(chapter.startTime);
        return _StripCard(
          index: index,
          meta: snapshot.data == index ? t.kinoraPlayer.watchingNow : time,
          title: chapter.label,
          onSelect: () => unawaited(_seek(chapter.startTime)),
          onFocus: () => row.touched = index,
          onKeyEvent: (_, event) => _onCardKey(KTvStripTab.scenes, chips, event),
          art: _SceneArt(chapter: chapter, serverId: widget.serverId, time: time),
        );
      }),
    );
  }
}

class _StripCard extends StatelessWidget {
  const _StripCard({
    required this.index,
    required this.art,
    required this.meta,
    required this.title,
    required this.onSelect,
    required this.onFocus,
    required this.onKeyEvent,
    this.bar,
  });

  final int index;
  final Widget art;
  final Widget? bar;
  final String meta;
  final String title;
  final VoidCallback onSelect;
  final VoidCallback onFocus;
  final FocusOnKeyEventCallback onKeyEvent;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(KTv.wideRadius));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KTvFocusable(
          index: index,
          // Scrolls only when the card would pass the page margin.
          scrollInset: KTv.padH,
          semanticLabel: title,
          onSelect: onSelect,
          onFocusChange: (focused) {
            if (focused) onFocus();
          },
          onKeyEvent: onKeyEvent,
          child: ClipRRect(
            borderRadius: radius,
            child: SizedBox(
              width: KTv.wideCardW,
              height: KTv.wideCardH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: KColors.surface),
                  art,
                  if (bar case final bar?) Positioned(left: 14, right: 14, bottom: 14, height: 5, child: bar),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: _captionGap),
        SizedBox(
          height: _metaHeight,
          child: Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _inter.copyWith(fontSize: KTv.textSmall, color: const Color(0x99FFFFFF)),
          ),
        ),
        const SizedBox(height: _lineGap),
        SizedBox(
          height: _titleHeight,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _inter.copyWith(fontSize: 26, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _EpisodeArt extends StatelessWidget {
  const _EpisodeArt({required this.item, required this.hide});

  final MediaItem item;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final MediaServerClient? client = context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));
    final art = kinoraTvArtwork(item, wide: true);
    if (hide) return kTvSpoilerArt(context, client, art.path, art.type);
    return OptimizedMediaImage(
      client: client,
      imagePath: art.path,
      width: KTv.wideCardW,
      height: KTv.wideCardH,
      imageType: art.type,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => const PlaceholderContainer(),
      errorWidget: (_, _, _) => const PlaceholderContainer(),
    );
  }
}

/// A chapter's image, or its time where the file has none.
class _SceneArt extends StatelessWidget {
  const _SceneArt({required this.chapter, required this.serverId, required this.time});

  final MediaChapter chapter;
  final String? serverId;
  final String time;

  @override
  Widget build(BuildContext context) {
    final blank = Center(
      child: Text(time, style: _inter.copyWith(fontSize: 44, fontWeight: FontWeight.w700)),
    );
    final thumb = chapter.thumb;
    if (thumb == null || thumb.isEmpty) return blank;
    final server = serverIdOrNull(serverId);
    return OptimizedMediaImage.thumb(
      client: context.tryGetMediaClientForServer(server),
      imagePath: thumb,
      localFilePath: server == null ? null : DownloadStorageService.instance.getArtworkPathSync(server, thumb),
      width: KTv.wideCardW,
      height: KTv.wideCardH,
      fit: BoxFit.cover,
      errorWidget: (_, _, _) => blank,
    );
  }
}

/// The progress of the episode playing. It alone repaints as the position moves.
class _LiveBar extends StatefulWidget {
  const _LiveBar({required this.player, required this.fallbackMs});

  final Player player;
  final int? fallbackMs;

  @override
  State<_LiveBar> createState() => _LiveBarState();
}

class _LiveBarState extends State<_LiveBar> {
  late Stream<int> _seconds = _bind();

  Stream<int> _bind() => widget.player.streams.position.map((p) => p.inSeconds).distinct();

  @override
  void didUpdateWidget(_LiveBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) _seconds = _bind();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: StreamBuilder<int>(
      stream: _seconds,
      initialData: widget.player.state.position.inSeconds,
      builder: (context, snapshot) {
        final duration = widget.player.state.duration;
        final ms = duration > Duration.zero ? duration.inMilliseconds : (widget.fallbackMs ?? 0);
        return _Bar(ms <= 0 ? 0 : (snapshot.data ?? 0) * 1000 / ms);
      },
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.fraction);

  final double fraction;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(3));
    // Grey under the white: a bright still must not swallow the bar.
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0x80808088), borderRadius: radius),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0.0, 1.0),
          heightFactor: 1,
          child: const DecoratedBox(
            decoration: BoxDecoration(color: Color(0xFFFFFFFF), borderRadius: radius),
          ),
        ),
      ),
    );
  }
}
