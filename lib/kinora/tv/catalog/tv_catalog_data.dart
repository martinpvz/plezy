import 'package:flutter/widgets.dart';

import '../../../models/catalog/catalog_item.dart';
import '../detail/tv_detail_parts.dart';

/// What the TV page of a catalogue title (Explore) shows: plain values and callbacks. The screen
/// (`catalog_item_detail_screen.dart`) owns the data, the lookups and the navigation; [KTvCatalogDetail]
/// draws and focuses it, and [KTvCatalogInfoScreen] shows the rest ("Más información").

/// A label with its value: a fact (Estudios, País…) or a crew line (Dirección…).
class KTvCatalogFact {
  const KTvCatalogFact(this.label, this.value);

  final String label;
  final String value;
}

/// A small pill of text: a stat, a score, a tag, a schedule line.
class KTvCatalogChip {
  const KTvCatalogChip(this.label, {this.icon, this.asset, this.semanticLabel});

  final String label;
  final IconData? icon;

  /// A brand mark (SVG asset) in front of [label].
  final String? asset;
  final String? semanticLabel;
}

class KTvCatalogRecommender {
  const KTvCatalogRecommender(this.title, [this.note]);

  final String title;
  final String? note;
}

class KTvCatalogLink {
  const KTvCatalogLink({required this.label, required this.url});

  /// What the button says ("Ver en Netflix", "Abrir en IMDb").
  final String label;
  final String url;
}

class KTvCatalogRelation {
  const KTvCatalogRelation({required this.label, required this.item});

  final String label;
  final CatalogItem item;
}

/// One library copy of the title: the way into the normal title page.
class KTvCatalogCopy {
  const KTvCatalogCopy({required this.title, this.details, required this.onOpen});

  final String title;
  final String? details;
  final VoidCallback onOpen;
}

class KTvCatalogData {
  const KTvCatalogData({
    required this.item,
    required this.title,
    this.logoPath,
    this.backdropPath,
    this.metaParts = const [],
    this.contentRating,
    this.score,
    this.synopsis,
    this.note,
    this.copies = const [],
    this.copiesTitle = '',
    this.openCopyLabel = '',
    this.onTrailer,
    this.trailerLabel = '',
    this.onRequest,
    this.requestLabel = '',
    this.watchlist,
    this.tagline,
    this.background,
    this.facts = const [],
    this.crew = const [],
    this.directors = const [],
    this.chips = const [],
    this.ratings = const [],
    this.recommenders = const [],
    this.tags = const [],
    this.onRevealSpoilers,
    this.links = const [],
    this.onOpenLink,
    this.cast = const [],
    this.castTitle = '',
    this.relations = const [],
    this.related = const [],
    this.onOpenItem,
  });

  final CatalogItem item;
  final String title;

  /// The clear logo's URL; null draws [title] in big type.
  final String? logoPath;
  final String? backdropPath;

  /// "Película", "Drama", "2025", "2 h 8 min": joined with bullets; [contentRating] and [score] follow.
  final List<String> metaParts;
  final String? contentRating;

  /// "7,8", with the language's decimal separator.
  final String? score;
  final String? synopsis;

  /// The small grey line ("No está en tu biblioteca", "Comprobando tu biblioteca...").
  final String? note;

  /// The copies found in the libraries: the first button opens them (a panel when there are several).
  final List<KTvCatalogCopy> copies;
  final String copiesTitle;
  final String openCopyLabel;

  /// Null: no trailer (or none this device can open).
  final VoidCallback? onTrailer;
  final String trailerLabel;

  /// Null: the signed-in user may not request this title.
  final VoidCallback? onRequest;
  final String requestLabel;

  /// Null: no watchlist source.
  final KTvDetailAction? watchlist;

  // ------------------------------------------------------- Más información ---

  final String? tagline;
  final String? background;
  final List<KTvCatalogFact> facts;
  final List<KTvCatalogFact> crew;
  final List<String> directors;
  final List<KTvCatalogChip> chips;
  final List<KTvCatalogChip> ratings;
  final List<KTvCatalogRecommender> recommenders;
  final List<KTvCatalogChip> tags;

  /// Spoiler tags are hidden: the button that shows them (null when none is hidden).
  final VoidCallback? onRevealSpoilers;
  final List<KTvCatalogLink> links;
  final void Function(String url)? onOpenLink;
  final List<KTvCastEntry> cast;

  /// "Reparto" or "Personajes".
  final String castTitle;
  final List<KTvCatalogRelation> relations;
  final List<CatalogItem> related;
  final void Function(CatalogItem item)? onOpenItem;
}
