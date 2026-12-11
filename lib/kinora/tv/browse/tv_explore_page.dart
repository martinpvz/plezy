import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_focus.dart';
import '../tv_menu.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';

/// Kinora TV "Explorar" tab: matches the library browse visual hierarchy with
/// [KTvPageTitle], source/search/refresh [KTvChipRow], and lazy [KTvCardRow]s.
class KTvExplorePage extends StatefulWidget {
  const KTvExplorePage({
    super.key,
    required this.title,
    required this.hubs,
    required this.sources,
    required this.activeSourceId,
    required this.loading,
    this.errorMessage,
    this.emptyMessage,
    required this.clientFor,
    required this.onOpenItem,
    this.onOpenHub,
    this.onSelectSource,
    this.onSearch,
    this.onRefresh,
    required this.onFocusTopBar,
  });

  final String title;
  final List<MediaHub> hubs;
  final List<({String id, String label})> sources;
  final String? activeSourceId;
  final bool loading;
  final String? errorMessage;
  final String? emptyMessage;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final void Function(MediaItem item) onOpenItem;
  final void Function(MediaHub hub)? onOpenHub;
  final ValueChanged<String>? onSelectSource;
  final VoidCallback? onSearch;
  final VoidCallback? onRefresh;
  final VoidCallback onFocusTopBar;

  @override
  State<KTvExplorePage> createState() => KTvExplorePageState();
}

class KTvExplorePageState extends State<KTvExplorePage> {
  final List<FocusNode> _chipNodes = [];
  final ScrollController _scroll = ScrollController();
  final KTvNav _nav = KTvNav();
  final Map<String, KTvRowFocus> _rows = {};
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-explore-retry');

  FocusNode _chipNode(int index) {
    while (_chipNodes.length <= index) {
      _chipNodes.add(FocusNode(debugLabel: 'ktv-explore-chip-${_chipNodes.length}'));
    }
    return _chipNodes[index];
  }

  KTvRowFocus _rowFocus(String id) => _rows.putIfAbsent(id, () => KTvRowFocus(debugLabel: 'explore-$id'));

  @override
  void initState() {
    super.initState();
    _nav.onTopBoundary = _focusChips;
    _nav.nudge = _nudge;
  }

  /// Set when Retry is pressed: its pill is replaced by the skeleton, so focus
  /// is placed again when the load settles.
  bool _refocusAfterLoad = false;

  @override
  void didUpdateWidget(KTvExplorePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only once a load that was running has settled: a rebuild that lands
    // before Retry flips `loading` on must not spend the refocus.
    if (!_refocusAfterLoad || widget.loading || !oldWidget.loading) return;
    _refocusAfterLoad = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.hubs.isNotEmpty) {
        _focusContent();
      } else if (widget.errorMessage != null && _retryNode.context != null) {
        _retryNode.requestFocus();
      } else {
        _focusChips();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _retryNode.dispose();
    for (final node in _chipNodes) {
      node.dispose();
    }
    for (final row in _rows.values) {
      row.dispose();
    }
    super.dispose();
  }

  void _nudge(int dir) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo((_scroll.offset + dir * 500).clamp(0.0, _scroll.position.maxScrollExtent));
  }

  void _focusChips() {
    if (_chipNodes.isNotEmpty && _chipNode(0).context != null) {
      _chipNode(0).requestFocus();
    } else {
      widget.onFocusTopBar();
    }
  }

  /// Focuses the first chip of the Explore tab (or retry / content if no chips).
  bool focusInitial() {
    if (_chipNodes.isNotEmpty && _chipNode(0).context != null) {
      _chipNode(0).requestFocus();
      return true;
    }
    if (widget.errorMessage != null && widget.hubs.isEmpty && _retryNode.context != null) {
      _retryNode.requestFocus();
      return true;
    }
    return false;
  }

  void _focusContent() {
    if (widget.hubs.isEmpty && widget.errorMessage != null && _retryNode.context != null) {
      _retryNode.requestFocus();
      return;
    }
    final first = _nav.targets.isEmpty ? null : _nav.targets.first;
    if (first != null && !first.mounted && _scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted) _focusContent();
        })
        ..scheduleFrame();
      return;
    }
    for (final target in _nav.targets) {
      if (target.canFocus && target.requestFocus()) return;
    }
  }

  Future<void> _openSourceMenu() async {
    final onSelect = widget.onSelectSource;
    if (onSelect == null || widget.sources.length < 2) return;
    final selected = await showKTvMenu<String>(
      context,
      title: t.explore.selectSource,
      entries: [
        for (final source in widget.sources)
          KTvMenuEntry(
            value: source.id,
            label: source.label,
            icon: source.id == widget.activeSourceId ? Symbols.check_rounded : Symbols.public_rounded,
          ),
      ],
    );
    if (selected != null && selected != widget.activeSourceId) {
      onSelect(selected);
    }
  }

  Widget _header(BuildContext context) {
    final activeLabel = widget.sources.where((s) => s.id == widget.activeSourceId).firstOrNull?.label ?? widget.title;
    final specs = <KTvChipSpec>[
      if (widget.sources.length > 1)
        KTvChipSpec(
          icon: Symbols.swap_horiz_rounded,
          label: activeLabel,
          selected: true,
          onSelect: () => unawaited(_openSourceMenu()),
        ),
      if (widget.onSearch != null)
        KTvChipSpec(icon: Symbols.search_rounded, label: t.common.search, onSelect: widget.onSearch),
      if (widget.onRefresh != null)
        KTvChipSpec(icon: Symbols.refresh_rounded, label: t.common.refresh, onSelect: widget.onRefresh),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(KTv.padH, 150, KTv.padH, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          KTvPageTitle(widget.title),
          if (specs.isNotEmpty) ...[
            const SizedBox(height: 22),
            KTvChipRow(
              chips: specs,
              nodes: [for (var i = 0; i < specs.length; i++) _chipNode(i)],
              onUp: widget.onFocusTopBar,
              onDown: _focusContent,
            ),
          ],
        ],
      ),
    );
  }

  Widget _skeleton() => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KTvRowSkeleton(hasCaption: true, topGap: KTv.focusBleed),
        KTvRowSkeleton(hasCaption: true),
      ],
    ),
  );

  Widget _message(String text, {bool retry = false}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
            child: Text(text, style: KText.title.copyWith(fontSize: 30), textAlign: TextAlign.center),
          ),
          if (retry && widget.onRefresh != null) ...[
            const SizedBox(height: 24),
            KTvFocusable(
              focusNode: _retryNode,
              scrollIntoView: false,
              borderRadius: BorderRadius.circular(28),
              semanticLabel: t.common.retry,
              onSelect: () {
                _refocusAfterLoad = true;
                widget.onRefresh?.call();
              },
              onKeyEvent: (_, event) {
                if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _focusChips();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(28)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                  child: Text(
                    t.common.retry,
                    style: KText.button.copyWith(fontSize: 24, color: const Color(0xFF000000)),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final hubs = widget.hubs;
    if (hubs.isEmpty && widget.loading) return _skeleton();
    if (hubs.isEmpty && widget.errorMessage != null) return _message(widget.errorMessage!, retry: true);
    if (hubs.isEmpty) return _message(widget.emptyMessage ?? t.explore.emptyTitle);

    _nav.targets = [for (final hub in hubs) _rowFocus(hub.id)];
    _nav.onTopBoundary = _focusChips;

    return ListView.builder(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.only(bottom: KTv.padV * 2),
      addAutomaticKeepAlives: false,
      itemCount: hubs.length,
      itemBuilder: (context, index) {
        final hub = hubs[index];
        return KTvCardRow(
          key: ValueKey(hub.id),
          focus: _rowFocus(hub.id),
          nav: _nav,
          title: hub.title,
          itemCount: hub.items.length,
          cardHeight: KTv.rowPosterH,
          itemExtent: KTv.rowPosterW,
          captionHeight: KTv.captionHeight,
          topGap: index == 0 ? 0 : KTv.sectionGap,
          itemBuilder: (context, i) {
            final item = hub.items[i];
            return KTvMediaCard(
              item: item,
              client: widget.clientFor(item),
              index: i,
              width: KTv.rowPosterW,
              height: KTv.rowPosterH,
              label: true,
              onSelect: () => widget.onOpenItem(item),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: KColors.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          const SizedBox(height: 22),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }
}
