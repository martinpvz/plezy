import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../tokens.dart';
import '../detail/tv_detail_parts.dart';
import '../detail/tv_detail_widgets.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_list.dart';
import '../tv_side_panel.dart';
import '../tv_text_swap.dart';
import '../tv_tokens.dart';
import 'tv_catalog_data.dart';
import 'tv_catalog_info.dart';
import '../../../utils/route_lookup.dart';

/// The TV page of a title that is not in the library (it comes from Explore): the title page's look
/// (`KinoraTvDetail`), one full-screen page with no scrolling. The backdrop is one baked bitmap; bottom left, the
/// title (or logo), one meta line, a two-line synopsis, a small grey line about the library and the button row:
/// the copy in the library (when there is one), "Ver tráiler", "Pedir", the watchlist and "Más información". Only the
/// focused control is solid white.
///
/// Data-less: the catalogue screen owns the lookups and navigation and hands over [KTvCatalogData]. Drawn at canvas
/// size: put it in a [KTvCanvas].
class KTvCatalogDetail extends StatefulWidget {
  const KTvCatalogDetail({super.key, required this.data});

  final KTvCatalogData data;

  @override
  State<KTvCatalogDetail> createState() => _KTvCatalogDetailState();
}

class _KTvCatalogDetailState extends State<KTvCatalogDetail> {
  final KTvRowFocus _actionsRow = KTvRowFocus(debugLabel: 'catalog-actions');
  final KTvNav _nav = KTvNav();

  /// The data as the screens above the page see it.
  late final ValueNotifier<KTvCatalogData> _live = ValueNotifier<KTvCatalogData>(widget.data);
  int _screensOpen = 0;

  /// Which buttons the row has: the trailer or the library copy arrive after the page opens.
  static String _signature(KTvCatalogData d) =>
      '${d.copies.isNotEmpty}${d.onTrailer != null}${d.onRequest != null}${d.watchlist != null}';

  @override
  void didUpdateWidget(KTvCatalogDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Focus rests on the first button until the viewer moves it: a button that arrives in front of it takes it.
    if (_signature(oldWidget.data) != _signature(widget.data) && _actionsRow.hasFocus && _actionsRow.last == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && routeOf(context)?.isCurrent != false) _actionsRow.focusAt(0);
      });
    }
    if (_screensOpen == 0) {
      _live.value = widget.data;
    } else {
      // A screen above listens: it is not in this build's scope, tell it after the frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _live.value = widget.data;
      });
    }
  }

  @override
  void dispose() {
    _actionsRow.dispose();
    _live.dispose();
    super.dispose();
  }

  Future<void> _openInfo() async {
    _live.value = widget.data;
    _screensOpen++;
    try {
      await Navigator.of(context).push<void>(kTvDetailRoute<void>(builder: (_) => KTvCatalogInfoScreen(data: _live)));
    } finally {
      _screensOpen--;
    }
  }

  Future<void> _openCopies() async {
    final copies = widget.data.copies;
    if (copies.length == 1) {
      copies.first.onOpen();
      return;
    }
    final picked = await showKTvSidePanel<int>(
      context,
      builder: (panelContext) => KTvPanelScaffold(
        title: widget.data.copiesTitle,
        body: KTvListGroup(
          children: [
            for (final (i, copy) in copies.indexed)
              KTvListRow(
                key: ValueKey('ktv-catalog-copy-$i'),
                label: copy.title,
                value: copy.details,
                chevron: true,
                autofocus: i == 0,
                onSelect: () => Navigator.of(panelContext).pop(i),
              ),
          ],
        ),
        footer: KTvPanelButton(
          label: t.common.close,
          primary: false,
          onSelect: () => Navigator.of(panelContext).maybePop(),
        ),
      ),
    );
    if (picked != null && picked >= 0 && picked < copies.length) copies[picked].onOpen();
  }

  Widget _title(KTvCatalogData d) {
    Widget text(BuildContext _) => KTvDetailTitle(title: d.title);
    final logo = d.logoPath;
    if (logo == null || logo.isEmpty) return text(context);
    return KTvDetailTitle(
      title: d.title,
      logo: ClearLogoImage(
        client: null,
        logoPath: logo,
        width: 760,
        height: 190,
        fallbackWidth: KTvDetailTitle.width,
        fallbackBuilder: (context) => text(context),
      ),
    );
  }

  Widget _actionRow(KTvCatalogData d) {
    final buttons = <Widget Function(int index, bool first)>[
      if (d.copies.isNotEmpty)
        (i, first) => KTvButton(
          key: const ValueKey('ktv-catalog-library-button'),
          index: i,
          autofocus: first,
          icon: Symbols.video_library_rounded,
          label: d.openCopyLabel,
          onSelect: () => unawaited(_openCopies()),
        ),
      if (d.onTrailer case final onTrailer?)
        (i, first) => KTvButton(
          key: const ValueKey('ktv-catalog-trailer-button'),
          index: i,
          autofocus: first,
          icon: Symbols.movie_rounded,
          label: d.trailerLabel,
          onSelect: onTrailer,
        ),
      if (d.onRequest case final onRequest?)
        (i, first) => KTvButton(
          key: const ValueKey('ktv-catalog-request-button'),
          index: i,
          autofocus: first,
          icon: Symbols.add_circle_rounded,
          label: d.requestLabel,
          onSelect: onRequest,
        ),
      if (d.watchlist case final action?)
        (i, first) => KTvIconButton(
          key: const ValueKey('ktv-catalog-watchlist-button'),
          index: i,
          autofocus: first,
          tooltipFromStart: first,
          icon: action.icon,
          label: action.label,
          fill: action.fill,
          onSelect: action.onSelect,
        ),
      (i, first) => KTvIconButton(
        key: const ValueKey('ktv-catalog-info-button'),
        index: i,
        autofocus: first,
        tooltipFromStart: first,
        icon: Symbols.info_rounded,
        label: t.tvDetail.moreInfoButton,
        onSelect: () => unawaited(_openInfo()),
      ),
    ];
    _actionsRow.count = buttons.length;
    return KTvRowHost(
      focus: _actionsRow,
      nav: _nav,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, build) in buttons.indexed) ...[
            if (i > 0) const SizedBox(width: KTv.buttonGap),
            build(i, i == 0),
          ],
        ],
      ),
    );
  }

  Widget _note(String text, {Key? key}) {
    return Padding(
      key: key,
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(Symbols.info_rounded, size: 24, fill: 1, color: Color(0x99FFFFFF)),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              key: const ValueKey('ktv-catalog-note'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w500,
                color: Color(0x99FFFFFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final size = MediaQuery.sizeOf(context);
    _nav.targets = [_actionsRow];
    final synopsis = d.synopsis?.trim();
    return ColoredBox(
      color: KColors.bg,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Artwork and scrims: one baked bitmap once the artwork has loaded.
            RepaintBoundary(
              child: kTvDetailBakedBackdrop(
                item: d.item.toMediaItem(),
                client: null,
                size: size,
                backdropPath: d.backdropPath,
                scrims: kTvDetailScrims,
              ),
            ),
            Positioned(
              left: KTv.padH,
              bottom: 100,
              child: SizedBox(
                width: KTv.designWidth - 2 * KTv.padH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RepaintBoundary(
                      key: const ValueKey('ktv-catalog-static'),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _title(d),
                            const SizedBox(height: 26),
                            // The full record arrives after the page opens: the old words leave before the new ones.
                            KTvTextSwap(
                              child: KTvDetailMetaRow(
                                key: ValueKey('${d.metaParts.join('|')}|${d.contentRating}|${d.score}'),
                                parts: d.metaParts,
                                score: d.score,
                                badges: [
                                  if (d.contentRating case final rating? when rating.isNotEmpty)
                                    KTvOutlineBadge(rating),
                                ],
                              ),
                            ),
                            if (synopsis != null && synopsis.isNotEmpty) ...[
                              const SizedBox(height: 22),
                              KTvTextSwap(child: KTvDetailSynopsis(synopsis, key: ValueKey(synopsis), maxLines: 2)),
                            ],
                            if (d.note case final note?) KTvTextSwap(child: _note(note, key: ValueKey(note))),
                          ],
                        ),
                      ),
                    ),
                    // Room for the focused icon's tooltip, as on the title page.
                    const SizedBox(height: 112),
                    _actionRow(d),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
