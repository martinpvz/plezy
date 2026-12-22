import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../data/k_genre_browse_controller.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';
import '../../loader.dart';

/// The titles of one genre on TV: the genre as a big title, the library under
/// it and a lazy poster grid the D-pad walks. Select opens a title through
/// [onOpen]; the system Back returns to Search (the page is a route).
///
/// Data-less: it renders [controller], the same [KGenreBrowseController] the
/// phone's genre page renders, so tests need no server. The caller owns the
/// controller. Draw it inside a [KTvCanvas].
class KTvGenreBrowse extends StatefulWidget {
  const KTvGenreBrowse({
    super.key,
    required this.title,
    required this.subtitle,
    required this.controller,
    required this.clientFor,
    required this.onOpen,
  });

  /// The genre ("Drama").
  final String title;

  /// The library it comes from.
  final String subtitle;
  final KGenreBrowseController controller;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final void Function(MediaItem item) onOpen;

  @override
  State<KTvGenreBrowse> createState() => _KTvGenreBrowseState();
}

class _KTvGenreBrowseState extends State<KTvGenreBrowse> {
  static const int _columns = KTv.gridColumns;

  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey<KTvFocusGridState>();
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-genre-retry');
  final FocusNode _footerRetryNode = FocusNode(debugLabel: 'ktv-genre-footer-retry');
  bool _focused = false;

  KGenreBrowseController get _c => widget.controller;
  List<MediaItem> get _items => _c.items;
  bool get _failed => _c.failed;

  @override
  void initState() {
    super.initState();
    _c.ensureLoaded();
    _c.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(KTvGenreBrowse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _focused = false;
      widget.controller.ensureLoaded();
    }
  }

  @override
  void dispose() {
    _c.removeListener(_onChanged);
    _retryNode.dispose();
    _footerRetryNode.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    if (_c.hasLoaded || _c.failed) _focusFirst();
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
              onSelect: _c.retry,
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
    if (_items.isEmpty) return _c.hasLoaded ? _message(t.messages.noResultsFound) : const KTvGridSkeleton();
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
      onNearEnd: _c.hasMore && !_failed ? _c.loadMore : null,
      footerNode: _footerRetryNode,
      footer: _failed
          ? KTvRetryFooter(
              node: _footerRetryNode,
              message: t.errors.unableToLoad(context: widget.title),
              onRetry: _c.retry,
              onUp: () => _gridKey.currentState?.focusInitial(),
            )
          : _c.isLoading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: KLoader(size: 32)),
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
