import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../models/catalog/catalog_item.dart';
import '../../../widgets/app_icon.dart';
import '../../tokens.dart';
import '../detail/tv_detail.dart';
import '../detail/tv_detail_info.dart';
import '../detail/tv_detail_widgets.dart';
import '../home/tv_rows.dart' show KTvCardRow, KTvMediaCard;
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_side_panel.dart';
import '../tv_tokens.dart';
import 'tv_catalog_data.dart';

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

enum _Tab { info, details, ratings, links, cast, relations, similar }

/// "Más información" of a catalogue title: the same screen as the title page's ([KTvInfoScreen]: the artwork under
/// a darker scrim, the title, tab pills, the page below), with the tabs this page has. A tab with nothing in it is
/// not offered. Back returns to the "Más información" button.
///
/// * Más info: tagline, synopsis (the whole text behind OK when it is cut), directors, cast, certificate.
/// * Detalles: the facts (original title, studios, country…), the crew, the schedule and the background text.
/// * Valoraciones: the scores, the audience figures and who recommends it.
/// * Etiquetas y enlaces: tags (spoiler tags behind a button) and the links out.
/// * Reparto, Títulos relacionados and Más como esto: poster rows.
class KTvCatalogInfoScreen extends StatefulWidget {
  const KTvCatalogInfoScreen({super.key, required this.data});

  final ValueListenable<KTvCatalogData> data;

  @override
  State<KTvCatalogInfoScreen> createState() => _KTvCatalogInfoScreenState();
}

class _KTvCatalogInfoScreenState extends State<KTvCatalogInfoScreen> {
  final KTvRowFocus _tabsRow = KTvRowFocus(debugLabel: 'catalog-info-tabs');
  final KTvRowFocus _synopsisRow = KTvRowFocus(debugLabel: 'catalog-info-synopsis');
  final KTvRowFocus _proseRow = KTvRowFocus(debugLabel: 'catalog-info-prose');
  final KTvRowFocus _linksRow = KTvRowFocus(debugLabel: 'catalog-info-links');
  final KTvRowFocus _castRow = KTvRowFocus(debugLabel: 'catalog-info-cast');
  final KTvRowFocus _relationsRow = KTvRowFocus(debugLabel: 'catalog-info-relations');
  final KTvRowFocus _similarRow = KTvRowFocus(debugLabel: 'catalog-info-similar');
  final KTvNav _nav = KTvNav();
  final ValueNotifier<_Tab> _tab = ValueNotifier(_Tab.info);
  List<_Tab> _tabs = const [_Tab.info];

  @override
  void dispose() {
    for (final row in [_tabsRow, _synopsisRow, _proseRow, _linksRow, _castRow, _relationsRow, _similarRow]) {
      row.dispose();
    }
    _tab.dispose();
    super.dispose();
  }

  static String _tabLabel(_Tab tab, KTvCatalogData d) => switch (tab) {
    _Tab.info => t.tvDetail.tabInfo,
    _Tab.details => t.tvCatalog.tabDetails,
    _Tab.ratings => t.explore.detail.ratings,
    _Tab.links => t.tvCatalog.tabLinks,
    _Tab.cast => d.castTitle,
    _Tab.relations => t.explore.detail.relatedTitles,
    _Tab.similar => t.discover.moreLikeThis,
  };

  static bool _hasDetails(KTvCatalogData d) =>
      d.facts.isNotEmpty || d.crew.isNotEmpty || (d.background?.trim().isNotEmpty ?? false);

  static bool _hasRatings(KTvCatalogData d) => d.chips.isNotEmpty || d.ratings.isNotEmpty || d.recommenders.isNotEmpty;

  static bool _hasLinks(KTvCatalogData d) => d.tags.isNotEmpty || d.onRevealSpoilers != null || d.links.isNotEmpty;

  /// The title page's data holder: [KTvInfoPage] and [KTvCastPage] read what the page has from it.
  static KinoraTvDetail _holder(KTvCatalogData d) => KinoraTvDetail(
    item: d.item.toMediaItem(),
    client: null,
    playLabel: '',
    onPlay: _noop,
    metaParts: d.metaParts,
    contentRating: d.contentRating,
    synopsis: d.synopsis,
    directors: d.directors,
    cast: d.cast,
    backdropPath: d.backdropPath,
  );

  static void _noop() {}

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return ValueListenableBuilder<KTvCatalogData>(
      valueListenable: widget.data,
      builder: (context, d, _) {
        final tabs = [
          _Tab.info,
          if (_hasDetails(d)) _Tab.details,
          if (_hasRatings(d)) _Tab.ratings,
          if (_hasLinks(d)) _Tab.links,
          if (d.cast.isNotEmpty) _Tab.cast,
          if (d.relations.isNotEmpty) _Tab.relations,
          if (d.related.isNotEmpty) _Tab.similar,
        ];
        _tabs = tabs;
        _tabsRow.count = tabs.length;
        final holder = _holder(d);
        return ColoredBox(
          color: KColors.bg,
          child: Stack(
            fit: StackFit.expand,
            children: [
              kTvDetailBakedBackdrop(
                item: holder.item,
                client: null,
                size: size,
                backdropPath: d.backdropPath,
                scrims: kTvInfoScrims,
              ),
              Positioned(
                left: KTv.padH,
                top: 90,
                right: KTv.padH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _inter.copyWith(
                        fontSize: 76,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        letterSpacing: -2,
                      ),
                    ),
                    const SizedBox(height: 22),
                    KTvRowHost(
                      focus: _tabsRow,
                      nav: _nav,
                      // Seven tabs in a long language: shrink to the page rather than run off it.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (i, tab) in tabs.indexed) ...[
                              if (i > 0) const SizedBox(width: KTv.chipGap),
                              KTvInfoTabPill<_Tab>(
                                key: ValueKey('ktv-info-tab-${tab.name}'),
                                index: i,
                                label: _tabLabel(tab, d),
                                selected: _tab,
                                tab: tab,
                                autofocus: i == 0,
                                onFocus: () => _tab.value = tab,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 90 + 76 * 1.05 + 22 + 56 + 24,
                bottom: 0,
                child: ValueListenableBuilder<_Tab>(
                  valueListenable: _tab,
                  builder: (context, tab, _) => _page(context, tabs.contains(tab) ? tab : _Tab.info, d, holder),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Only what is on the shown tab can be reached (a row that is not built would stop the D-pad).
  Widget _page(BuildContext context, _Tab tab, KTvCatalogData d, KinoraTvDetail holder) {
    for (final row in [_synopsisRow, _proseRow, _linksRow, _castRow, _relationsRow, _similarRow]) {
      row.count = 0;
    }
    KTvRowFocus? body;
    final Widget page;
    switch (tab) {
      case _Tab.info:
        final cut = kTvSynopsisIsCut(context, d.synopsis);
        _synopsisRow.count = cut ? 1 : 0;
        body = cut ? _synopsisRow : null;
        final tagline = d.tagline?.trim();
        page = KTvInfoPage(
          d: holder,
          cut: cut,
          row: _synopsisRow,
          nav: _nav,
          lead: tagline == null || tagline.isEmpty
              ? null
              : Text(
                  tagline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _inter.copyWith(
                    fontSize: 26,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xBFFFFFFF),
                  ),
                ),
        );
      case _Tab.details:
        final background = d.background?.trim() ?? '';
        final cut = _isCut(context, background, _backgroundStyle, _backgroundLines, kTvInfoSynopsisWidth);
        _proseRow.count = cut ? 1 : 0;
        body = cut ? _proseRow : null;
        page = _DetailsPage(d: d, background: background, cut: cut, row: _proseRow, nav: _nav);
      case _Tab.ratings:
        page = _RatingsPage(d: d);
      case _Tab.links:
        final reveal = d.onRevealSpoilers != null;
        _linksRow.count = (reveal ? 1 : 0) + d.links.length;
        body = _linksRow.count == 0 ? null : _linksRow;
        page = _LinksPage(d: d, row: _linksRow, nav: _nav, onRevealed: _afterReveal);
      case _Tab.cast:
        _castRow.count = d.cast.length;
        body = _castRow;
        page = KTvCastPage(d: holder, row: _castRow, nav: _nav);
      case _Tab.relations:
        _relationsRow.count = d.relations.length;
        body = _relationsRow;
        page = _PosterRow(
          key: const ValueKey('ktv-info-relations'),
          row: _relationsRow,
          nav: _nav,
          entries: [for (final r in d.relations) (item: r.item, caption: r.label)],
          onOpen: d.onOpenItem,
        );
      case _Tab.similar:
        _similarRow.count = d.related.length;
        body = _similarRow;
        page = _PosterRow(
          key: const ValueKey('ktv-info-similar'),
          row: _similarRow,
          nav: _nav,
          entries: [for (final item in d.related) (item: item, caption: null)],
          onOpen: d.onOpenItem,
        );
    }
    _nav.targets = [_tabsRow, ?body];
    return page;
  }

  /// The spoiler button went away: focus goes to the first link, or back to the tab.
  void _afterReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_linksRow.focusAt(0)) return;
      _tabsRow.focusAt(_tabs.indexOf(_Tab.links).clamp(0, _tabs.length - 1));
    });
  }
}

const int _backgroundLines = 4;
final TextStyle _backgroundStyle = kTvInfoSynopsisStyle.copyWith(fontSize: 24);

bool _isCut(BuildContext context, String text, TextStyle style, int lines, double width) {
  if (text.isEmpty) return false;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  )..layout(maxWidth: width);
  final cut = painter.didExceedMaxLines;
  painter.dispose();
  return cut;
}

// ------------------------------------------------------------------ pages ---

/// A pill of text (a stat, a score, a tag): 20 % white, never solid.
class _Chip extends StatelessWidget {
  const _Chip(this.chip);

  final KTvCatalogChip chip;

  @override
  Widget build(BuildContext context) {
    final icon = chip.icon;
    final asset = chip.asset;
    return Semantics(
      label: chip.semanticLabel ?? chip.label,
      excludeSemantics: true,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: const BoxDecoration(color: Color(0x33FFFFFF), borderRadius: BorderRadius.all(Radius.circular(24))),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppIcon(icon, size: 24, fill: 1, color: const Color(0xFFFFFFFF)),
              const SizedBox(width: 8),
            ] else if (asset != null) ...[
              SvgPicture.asset(asset, width: 22, height: 22, theme: const SvgTheme(currentColor: Color(0xD9FFFFFF))),
              const SizedBox(width: 8),
            ],
            Text(
              chip.label,
              maxLines: 1,
              style: _inter.copyWith(
                fontSize: KTv.textSmall,
                fontWeight: FontWeight.w600,
                color: const Color(0xD9FFFFFF),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: _inter.copyWith(fontSize: KTv.textSmall, fontWeight: FontWeight.w700, color: const Color(0x99FFFFFF)),
    ),
  );
}

class _DetailsPage extends StatelessWidget {
  const _DetailsPage({
    required this.d,
    required this.background,
    required this.cut,
    required this.row,
    required this.nav,
  });

  final KTvCatalogData d;
  final String background;
  final bool cut;
  final KTvRowFocus row;
  final KTvNav nav;

  @override
  Widget build(BuildContext context) {
    final entries = [...d.facts, ...d.crew];
    Widget prose() {
      final text = SizedBox(
        width: kTvInfoSynopsisWidth,
        child: Text(background, maxLines: _backgroundLines, overflow: TextOverflow.ellipsis, style: _backgroundStyle),
      );
      if (!cut) return text;
      return KTvRowHost(
        focus: row,
        nav: nav,
        child: KTvFocusable(
          index: 0,
          scale: 1,
          scrollIntoView: false,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          semanticLabel: background,
          onSelect: () => unawaited(
            showKTvSidePanel<void>(
              context,
              builder: (panelContext) => KTvPanelScaffold(
                title: t.explore.detail.background,
                body: Text(background, style: kTvInfoSynopsisStyle),
                footer: KTvPanelButton(
                  label: t.common.close,
                  primary: false,
                  autofocus: true,
                  onSelect: () => Navigator.of(panelContext).maybePop(),
                ),
              ),
            ),
          ),
          child: text,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entries.isNotEmpty)
            Wrap(
              spacing: 56,
              runSpacing: 14,
              children: [
                for (final fact in entries)
                  kTvInfoField(
                    fact.label,
                    kTvInfoValue(fact.value, maxLines: 2),
                    width: (KTv.designWidth - 2 * KTv.padH - 2 * 56) / 3,
                  ),
              ],
            ),
          if (background.isNotEmpty) ...[
            SizedBox(height: entries.isEmpty ? 0 : 20),
            _SectionLabel(t.explore.detail.background),
            prose(),
          ],
        ],
      ),
    );
  }
}

class _RatingsPage extends StatelessWidget {
  const _RatingsPage({required this.d});

  final KTvCatalogData d;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.ratings.isNotEmpty) ...[
            _SectionLabel(t.explore.detail.ratings),
            Wrap(spacing: KTv.chipGap, runSpacing: KTv.chipGap, children: [for (final r in d.ratings) _Chip(r)]),
            const SizedBox(height: 28),
          ],
          if (d.chips.isNotEmpty)
            Wrap(spacing: KTv.chipGap, runSpacing: KTv.chipGap, children: [for (final c in d.chips) _Chip(c)]),
          if (d.recommenders.isNotEmpty) ...[
            const SizedBox(height: 28),
            for (final (i, r) in d.recommenders.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              Text(
                r.title,
                style: _inter.copyWith(fontSize: KTv.textBody, fontWeight: FontWeight.w700),
              ),
              if (r.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SizedBox(
                    width: kTvInfoSynopsisWidth,
                    child: Text(
                      r.note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _inter.copyWith(fontSize: KTv.textSmall, color: const Color(0xD9FFFFFF)),
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _LinksPage extends StatelessWidget {
  const _LinksPage({required this.d, required this.row, required this.nav, required this.onRevealed});

  final KTvCatalogData d;
  final KTvRowFocus row;
  final KTvNav nav;
  final VoidCallback onRevealed;

  @override
  Widget build(BuildContext context) {
    var index = 0;
    Widget pill(String label, IconData icon, VoidCallback onSelect, {Key? key}) {
      return KTvButton(key: key, index: index++, icon: icon, label: label, onSelect: onSelect);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KTv.padH),
      child: KTvRowHost(
        focus: row,
        nav: nav,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (d.tags.isNotEmpty) ...[
              _SectionLabel(t.explore.detail.tags),
              Wrap(spacing: KTv.chipGap, runSpacing: KTv.chipGap, children: [for (final tag in d.tags) _Chip(tag)]),
              const SizedBox(height: 28),
            ],
            Wrap(
              spacing: KTv.buttonGap,
              runSpacing: KTv.buttonGap,
              children: [
                if (d.onRevealSpoilers case final reveal?)
                  pill(t.explore.detail.revealSpoilerTags, Symbols.visibility_rounded, () {
                    reveal();
                    onRevealed();
                  }, key: const ValueKey('ktv-info-reveal-spoilers')),
                for (final link in d.links)
                  pill(link.label, Symbols.open_in_new_rounded, () => d.onOpenLink?.call(link.url)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A row of posters (franchise relations, "more like this"): OK opens the title.
class _PosterRow extends StatelessWidget {
  const _PosterRow({super.key, required this.row, required this.nav, required this.entries, required this.onOpen});

  final KTvRowFocus row;
  final KTvNav nav;
  final List<({CatalogItem item, String? caption})> entries;
  final void Function(CatalogItem item)? onOpen;

  static const double _caption = 108;

  @override
  Widget build(BuildContext context) {
    return KTvCardRow(
      focus: row,
      nav: nav,
      topGap: 0,
      itemCount: entries.length,
      cardHeight: KTv.posterH,
      captionHeight: _caption,
      itemExtent: KTv.posterW,
      itemBuilder: (context, i) {
        final entry = entries[i];
        return SizedBox(
          width: KTv.posterW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KTvMediaCard(
                item: entry.item.toMediaItem(),
                client: null,
                index: i,
                onSelect: () => onOpen?.call(entry.item),
              ),
              const SizedBox(height: 12),
              if (entry.caption != null)
                Text(
                  entry.caption!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _inter.copyWith(
                    fontSize: KTv.textSmall,
                    fontWeight: FontWeight.w600,
                    color: const Color(0x99FFFFFF),
                  ),
                ),
              Text(
                entry.item.year == null ? entry.item.title : '${entry.item.title} • ${entry.item.year}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _inter.copyWith(fontSize: KTv.textSmall, fontWeight: FontWeight.w600, height: 1.2),
              ),
            ],
          ),
        );
      },
    );
  }
}
