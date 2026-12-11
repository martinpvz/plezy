import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/library_query.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/app_logger.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';

/// The titles of one genre on TV: the genre as a big title, the library under
/// it and a lazy poster grid the D-pad walks. Select opens a title through
/// [onOpen]; the system Back returns to Search (the page is a route).
///
/// Data-less: pages come from [loadPage] (start, size), so tests need no
/// server. Draw it inside a [KTvCanvas].
class KTvGenreBrowse extends StatefulWidget {
  const KTvGenreBrowse({
    super.key,
    required this.title,
    required this.subtitle,
    required this.loadPage,
    required this.clientFor,
    required this.onOpen,
  });

  /// The genre ("Drama").
  final String title;

  /// The library it comes from.
  final String subtitle;
  final Future<LibraryPage<MediaItem>> Function(int start, int size) loadPage;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final void Function(MediaItem item) onOpen;

  @override
  State<KTvGenreBrowse> createState() => _KTvGenreBrowseState();
}

class _KTvGenreBrowseState extends State<KTvGenreBrowse> {
  static const int _pageSize = 60;
  static const int _columns = KTv.gridColumns;

  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey<KTvFocusGridState>();
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-genre-retry');
  final List<MediaItem> _items = [];
  int _total = 0;
  bool _loading = false;
  bool _failed = false;
  bool _loaded = false;
  bool _focused = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMore());
  }

  @override
  void dispose() {
    _generation++;
    _retryNode.dispose();
    super.dispose();
  }

  bool get _hasMore => !_loaded || _items.length < _total;

  Future<void> _loadMore() async {
    if (_loading) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await widget.loadPage(_items.length, _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.items.isEmpty ? _items.length : page.totalCount;
        _loading = false;
        _loaded = true;
      });
      _focusFirst();
    } catch (e) {
      appLogger.w('TV genre browse failed for ${widget.title}', error: e);
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
      _focusFirst();
    }
  }

  /// There is no chip row: focus lands on the first poster (or Retry) once
  /// something can take it.
  void _focusFirst() {
    if (_focused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focused) return;
      if (_failed && _items.isEmpty) {
        if (_retryNode.context == null) return;
        _retryNode.requestFocus();
        _focused = true;
      } else if (_gridKey.currentState?.focusInitial() ?? false) {
        _focused = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: KTv.barTop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KTvPageTitle(widget.title, fontSize: 64, letterSpacing: -1.5),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KText.callout.copyWith(fontSize: 24, color: KColors.textSecondary),
                ),
              ],
            ),
          ),
          Expanded(child: _content()),
        ],
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: KText.callout.copyWith(fontSize: 24), textAlign: TextAlign.center),
          if (retry) ...[
            const SizedBox(height: 20),
            KTvFocusable(
              focusNode: _retryNode,
              scrollIntoView: false,
              borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
              semanticLabel: t.common.retry,
              onSelect: () => unawaited(_loadMore()),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xBF3C3C42),
                  borderRadius: BorderRadius.circular(KTv.pillHeight / 2),
                ),
                child: SizedBox(
                  height: KTv.pillHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    child: Center(child: Text(t.common.retry, style: KText.button.copyWith(fontSize: 24, height: 1))),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _content() {
    if (_failed && _items.isEmpty) {
      return _message(t.errors.unableToLoad(context: widget.title), retry: true);
    }
    if (_items.isEmpty) return _loaded ? _message(t.messages.noResultsFound) : const KTvGridSkeleton();
    const gap = KTv.cardGap;
    const cellW = (KTv.designWidth - 2 * KTv.padH - (_columns - 1) * gap) / _columns;
    const posterH = cellW * 1.5;
    return KTvFocusGrid(
      key: _gridKey,
      itemCount: _items.length,
      columns: _columns,
      cellHeight: posterH + KTv.captionHeight,
      mainSpacing: 36,
      onTopBoundary: () {},
      onNearEnd: _hasMore && !_failed ? () => unawaited(_loadMore()) : null,
      footer: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CupertinoActivityIndicator(color: KColors.text, radius: 12)),
            )
          : null,
      itemBuilder: (context, index, node) {
        final item = _items[index];
        return Align(
          alignment: Alignment.topLeft,
          child: KTvMediaCard(
            key: ValueKey(item.globalKey),
            item: item,
            client: widget.clientFor(item),
            focusNode: node,
            width: cellW,
            height: posterH,
            label: true,
            onSelect: () => widget.onOpen(item),
          ),
        );
      },
    );
  }
}
