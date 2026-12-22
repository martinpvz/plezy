import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../home/tv_rows.dart' show KTvCardRow;
import '../tv_focus.dart';
import '../tv_side_panel.dart';
import '../../tokens.dart';
import 'tv_detail.dart';
import 'tv_detail_parts.dart';
import 'tv_detail_widgets.dart';

const TextStyle _inter = TextStyle(fontFamily: 'Inter', color: Color(0xFFFFFFFF));

enum _InfoTab { info, cast, file }

/// "Más información" (MasInfo.dc.html): the same artwork under a darker
/// scrim, the title on top, three tab pills (Más info / Reparto y créditos /
/// Archivo y pistas; focusing a pill shows its page) and the page below.
/// A tab whose data is missing is not offered. Back returns to the detail,
/// on the ⓘ button.
class KTvInfoScreen extends StatefulWidget {
  const KTvInfoScreen({super.key, required this.detail});

  /// The page's data, live.
  final ValueListenable<KinoraTvDetail> detail;

  @override
  State<KTvInfoScreen> createState() => _KTvInfoScreenState();
}

class _KTvInfoScreenState extends State<KTvInfoScreen> {
  final KTvRowFocus _tabsRow = KTvRowFocus(debugLabel: 'info-tabs');
  final KTvRowFocus _castRow = KTvRowFocus(debugLabel: 'info-cast');

  /// The synopsis, when it is cut: a row of one that opens the whole text.
  final KTvRowFocus _synopsisRow = KTvRowFocus(debugLabel: 'info-synopsis');
  final KTvNav _nav = KTvNav();
  final ValueNotifier<_InfoTab> _tab = ValueNotifier(_InfoTab.info);

  @override
  void dispose() {
    _tabsRow.dispose();
    _castRow.dispose();
    _synopsisRow.dispose();
    _tab.dispose();
    super.dispose();
  }

  static String _tabLabel(_InfoTab tab) => switch (tab) {
    _InfoTab.info => t.tvDetail.tabInfo,
    _InfoTab.cast => t.tvDetail.tabCast,
    _InfoTab.file => t.tvDetail.tabFile,
  };

  static bool _hasFile(KinoraTvDetail d) {
    final traits = d.traits;
    return traits.videoLabels.isNotEmpty ||
        traits.sizeLabel != null ||
        traits.audioTracks.isNotEmpty ||
        traits.subtitleTracks.isNotEmpty ||
        traits.atmos ||
        traits.channels != null ||
        traits.cc ||
        traits.sdh ||
        traits.ad;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return ValueListenableBuilder<KinoraTvDetail>(
      valueListenable: widget.detail,
      builder: (context, d, _) {
        final tabs = [_InfoTab.info, if (d.cast.isNotEmpty) _InfoTab.cast, if (_hasFile(d)) _InfoTab.file];
        _tabsRow.count = tabs.length;
        return ColoredBox(
          color: KColors.bg,
          child: Stack(
            fit: StackFit.expand,
            children: [
              kTvDetailBakedBackdrop(
                item: d.item,
                client: d.client,
                size: size,
                backdropPath: d.backdropPath,
                scrims: kTvInfoScrims,
              ),
              Positioned(
                left: 96,
                top: 90,
                right: 96,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.item.displayTitle,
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
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (i, tab) in tabs.indexed) ...[
                            if (i > 0) const SizedBox(width: 10),
                            KTvInfoTabPill<_InfoTab>(
                              key: ValueKey('ktv-info-tab-${tab.name}'),
                              index: i,
                              label: _tabLabel(tab),
                              selected: _tab,
                              tab: tab,
                              autofocus: i == 0,
                              onFocus: () => _tab.value = tab,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 90 + 76 * 1.05 + 22 + 56 + 24,
                child: ValueListenableBuilder<_InfoTab>(
                  valueListenable: _tab,
                  builder: (context, tab, _) {
                    final shown = tabs.contains(tab) ? tab : _InfoTab.info;
                    _castRow.count = shown == _InfoTab.cast ? d.cast.length : 0;
                    final cut = shown == _InfoTab.info && kTvSynopsisIsCut(context, d.synopsis);
                    _synopsisRow.count = cut ? 1 : 0;
                    // Only what is on this tab can be reached (a row that is not built would stop the D-pad).
                    _nav.targets = [_tabsRow, if (shown == _InfoTab.cast) _castRow else if (cut) _synopsisRow];
                    return switch (shown) {
                      _InfoTab.info => KTvInfoPage(d: d, cut: cut, row: _synopsisRow, nav: _nav),
                      _InfoTab.cast => KTvCastPage(d: d, row: _castRow, nav: _nav),
                      _InfoTab.file => _FilePage(d: d),
                    };
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One tab pill: white with dark text while focused, a faint fill while its
/// page is the one shown and the focus is below it.
class KTvInfoTabPill<T> extends StatefulWidget {
  const KTvInfoTabPill({
    super.key,
    required this.index,
    required this.label,
    required this.selected,
    required this.tab,
    required this.onFocus,
    this.autofocus = false,
  });

  final int index;
  final String label;
  final ValueListenable<T> selected;
  final T tab;
  final VoidCallback onFocus;
  final bool autofocus;

  @override
  State<KTvInfoTabPill<T>> createState() => _KTvInfoTabPillState<T>();
}

class _KTvInfoTabPillState<T> extends State<KTvInfoTabPill<T>> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      index: widget.index,
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: 1,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(28)),
      semanticLabel: widget.label,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocus();
      },
      child: ValueListenableBuilder<T>(
        valueListenable: widget.selected,
        builder: (context, tab, _) {
          final shown = tab == widget.tab;
          return Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 28),
            decoration: BoxDecoration(
              color: _focused ? const Color(0xFFFFFFFF) : (shown ? const Color(0x33FFFFFF) : null),
              borderRadius: const BorderRadius.all(Radius.circular(28)),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                widget.label,
                maxLines: 1,
                style: _inter.copyWith(
                  fontSize: 22,
                  fontWeight: _focused ? FontWeight.w700 : FontWeight.w600,
                  color: _focused ? const Color(0xFF000000) : const Color(0xD9FFFFFF),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ pages ---

Widget kTvInfoLabel(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    text,
    style: _inter.copyWith(fontSize: 19, fontWeight: FontWeight.w600, color: const Color(0x99FFFFFF)),
  ),
);

Widget kTvInfoValue(String text, {int maxLines = 2}) => Text(
  text,
  maxLines: maxLines,
  overflow: TextOverflow.ellipsis,
  style: _inter.copyWith(fontSize: 23, fontWeight: FontWeight.w600, height: 1.4),
);

Widget kTvInfoField(String label, Widget value, {double? width}) {
  final column = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [kTvInfoLabel(label), value],
  );
  return width == null ? column : SizedBox(width: width, child: column);
}

const int kTvInfoSynopsisLines = 7;
const double kTvInfoSynopsisWidth = 900;
final TextStyle kTvInfoSynopsisStyle = _inter.copyWith(
  fontSize: 26,
  height: 1.5,
  fontWeight: FontWeight.w500,
  color: const Color(0xEBFFFFFF),
);

/// Whether the synopsis does not fit in the lines Más info gives it (so the rest is behind OK).
bool kTvSynopsisIsCut(BuildContext context, String? synopsis) {
  if (synopsis == null || synopsis.isEmpty) return false;
  final painter = TextPainter(
    text: TextSpan(text: synopsis, style: kTvInfoSynopsisStyle),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: kTvInfoSynopsisLines,
  )..layout(maxWidth: kTvInfoSynopsisWidth);
  final cut = painter.didExceedMaxLines;
  painter.dispose();
  return cut;
}

/// The whole synopsis in the side panel; Up / Down on its button scroll the text.
void kTvOpenSynopsis(BuildContext context, KinoraTvDetail d) {
  final synopsis = d.synopsis;
  if (synopsis == null || synopsis.isEmpty) return;
  showKTvSidePanel<void>(
    context,
    builder: (panelContext) => KTvPanelScaffold(
      title: d.item.displayTitle,
      body: Text(synopsis, style: kTvInfoSynopsisStyle),
      footer: KTvPanelButton(
        label: t.common.close,
        primary: false,
        autofocus: true,
        onSelect: () => Navigator.of(panelContext).maybePop(),
      ),
    ),
  );
}

class KTvInfoPage extends StatelessWidget {
  const KTvInfoPage({super.key, required this.d, required this.cut, required this.row, required this.nav, this.lead});

  final KinoraTvDetail d;

  /// The synopsis is cut: it takes the D-pad and OK opens the whole text.
  final bool cut;
  final KTvRowFocus row;
  final KTvNav nav;

  /// Above the meta line (a catalogue title's tagline).
  final Widget? lead;

  @override
  Widget build(BuildContext context) {
    final synopsis = d.synopsis;
    final castNames = [for (final c in d.cast.take(4)) c.name];
    final rating = d.contentRating;
    return Padding(
      padding: const EdgeInsets.only(left: 96),
      child: SizedBox(
        width: 1000,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (lead != null) ...[lead!, const SizedBox(height: 14)],
            if (d.metaParts.isNotEmpty)
              Text(
                d.metaParts.join('   •   '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _inter.copyWith(fontSize: 24, fontWeight: FontWeight.w700),
              ),
            if (synopsis != null && synopsis.isNotEmpty) ...[
              const SizedBox(height: 22),
              cut
                  ? KTvRowHost(
                      focus: row,
                      nav: nav,
                      child: KTvFocusable(
                        index: 0,
                        scale: 1,
                        scrollIntoView: false,
                        borderRadius: const BorderRadius.all(Radius.circular(12)),
                        semanticLabel: synopsis,
                        onSelect: () => kTvOpenSynopsis(context, d),
                        child: kTvInfoSynopsisText(synopsis),
                      ),
                    )
                  : kTvInfoSynopsisText(synopsis),
            ],
            if (d.directors.isNotEmpty || castNames.isNotEmpty) ...[
              const SizedBox(height: 30),
              Wrap(
                spacing: 72,
                runSpacing: 22,
                children: [
                  if (d.directors.isNotEmpty)
                    kTvInfoField(t.tvDetail.director, kTvInfoValue(d.directors.join(', ')), width: 340),
                  if (castNames.isNotEmpty)
                    kTvInfoField(t.tvDetail.cast, kTvInfoValue(castNames.join(', ')), width: 560),
                ],
              ),
            ],
            if (rating != null && rating.isNotEmpty) ...[
              const SizedBox(height: 26),
              kTvInfoField(t.tvDetail.rating, KTvOutlineBadge(rating)),
            ],
          ],
        ),
      ),
    );
  }
}

Widget kTvInfoSynopsisText(String synopsis) => SizedBox(
  width: kTvInfoSynopsisWidth,
  child: Text(synopsis, maxLines: kTvInfoSynopsisLines, overflow: TextOverflow.ellipsis, style: kTvInfoSynopsisStyle),
);

class KTvCastPage extends StatelessWidget {
  const KTvCastPage({super.key, required this.d, required this.row, required this.nav});

  final KinoraTvDetail d;
  final KTvRowFocus row;
  final KTvNav nav;

  @override
  Widget build(BuildContext context) {
    // The row pads its first card by the page margin (80); the title column starts at 96.
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: KTvCardRow(
        key: const ValueKey('ktv-info-cast'),
        focus: row,
        nav: nav,
        topGap: 0,
        itemCount: d.cast.length,
        cardHeight: KTvCastCard.height,
        itemExtent: KTvCastCard.photo,
        itemBuilder: (context, i) => KTvCastCard(
          entry: d.cast[i],
          client: d.clientFor?.call(d.item) ?? d.client,
          index: i,
          onSelect: () => d.onCast?.call(i),
        ),
      ),
    );
  }
}

class _FilePage extends StatelessWidget {
  const _FilePage({required this.d});

  final KinoraTvDetail d;

  @override
  Widget build(BuildContext context) {
    final traits = d.traits;
    final video = <Widget>[
      for (final label in traits.videoLabels)
        if (!label.startsWith('DV')) KTvOutlineBadge(label),
      if (traits.dolbyVision) kTvDolbyBadge('VISION'),
      if (traits.sizeLabel != null) KTvOutlineBadge(traits.sizeLabel!),
    ];
    final audioBadges = <Widget>[
      if (traits.atmos) kTvDolbyBadge('ATMOS') else if (traits.channels != null) KTvOutlineBadge(traits.channels!),
    ];
    final subBadges = <Widget>[
      if (traits.cc) const KTvOutlineBadge('CC'),
      if (traits.sdh) const KTvOutlineBadge('SDH'),
      if (traits.ad) const KTvOutlineBadge('AD'),
    ];
    Widget section(String title, List<Widget> badges, List<String> tracks) {
      return kTvInfoField(
        title,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (badges.isNotEmpty) Wrap(spacing: 10, runSpacing: 8, children: badges),
            if (badges.isNotEmpty && tracks.isNotEmpty) const SizedBox(height: 14),
            if (tracks.isNotEmpty) kTvInfoValue(tracks.join('\n'), maxLines: 8),
          ],
        ),
        width: 520,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 96),
      child: Wrap(
        spacing: 56,
        runSpacing: 30,
        children: [
          if (video.isNotEmpty) section(t.tvDetail.video, video, const []),
          if (audioBadges.isNotEmpty || traits.audioTracks.isNotEmpty)
            section(t.tvDetail.audio, audioBadges, traits.audioTracks),
          if (subBadges.isNotEmpty || traits.subtitleTracks.isNotEmpty)
            section(t.tvDetail.subtitles, subBadges, traits.subtitleTracks),
        ],
      ),
    );
  }
}
