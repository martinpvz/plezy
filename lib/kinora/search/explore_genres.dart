import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../media/library_genre.dart';
import '../../media/library_query.dart';
import '../../media/media_filter.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import '../data/k_library_browse_controller.dart' show withoutHiddenLibraries;
import '../kinora.dart';

/// One library's own entry of a genre: the library it browses, the genre as
/// that library names it (Plex uses an opaque tag id) and its client.
class KExploreGenreSource {
  const KExploreGenreSource({required this.library, required this.genre, required this.client});
  final MediaLibrary library;
  final LibraryGenre genre;
  final MediaServerClient client;
}

/// One genre tile of the Search empty state. Libraries (of any server) that
/// list a genre with the same name share one tile; browsing it shows the
/// titles of all of them.
class KExploreGenre {
  KExploreGenre({required List<KExploreGenreSource> sources}) : sources = List.unmodifiable(sources) {
    assert(sources.isNotEmpty);
  }

  /// A tile of a single library.
  KExploreGenre.single({required MediaLibrary library, required LibraryGenre genre, required MediaServerClient client})
    : this(
        sources: [KExploreGenreSource(library: library, genre: genre, client: client)],
      );

  final List<KExploreGenreSource> sources;

  /// The genre as shown on the tile (the first library's, with artwork taken
  /// from the first library that has some).
  LibraryGenre get genre {
    final first = sources.first.genre;
    if (first.artPath != null) return first;
    final withArt = sources.where((s) => s.genre.artPath != null).firstOrNull;
    if (withArt == null) return first;
    return LibraryGenre(
      title: first.title,
      filterValue: first.filterValue,
      artPath: withArt.genre.artPath,
      accentRgb: first.accentRgb ?? withArt.genre.accentRgb,
    );
  }

  /// Library and client of the tile's artwork (the first source's).
  MediaLibrary get library => sources.first.library;
  MediaServerClient get client => artSource.client;

  /// The source whose artwork the tile draws.
  KExploreGenreSource get artSource => sources.where((s) => s.genre.artPath != null).firstOrNull ?? sources.first;

  /// Stable identity of the tile (which libraries and genre values it covers).
  String get key => sources.map((s) => '${s.library.globalKey}/${s.genre.filterValue}').join('+');

  /// The libraries the tile covers, for the page subtitle.
  String get librariesTitle {
    final titles = <String>[];
    for (final source in sources) {
      if (!titles.contains(source.library.title)) titles.add(source.library.title);
    }
    return titles.join(' · ');
  }

  /// The client that serves [serverId]'s titles.
  MediaServerClient clientForServer(String? serverId) {
    for (final source in sources) {
      if (source.client.serverId.value == serverId) return source.client;
    }
    return sources.first.client;
  }
}

/// Genres of every movie and show library the user can see (all servers, not
/// hidden or shared), interleaved and merged by name. Libraries without a
/// client or that fail to answer are skipped; an empty list means "no data".
/// At most [concurrency] libraries are asked at once.
Future<List<KExploreGenre>> loadExploreGenres({
  required List<MediaLibrary> libraries,
  required Set<String> hiddenLibraryKeys,
  required MediaServerClient? Function(MediaLibrary library) clientFor,
  int limit = 15,
  int concurrency = 4,
}) async {
  final picked = <MediaLibrary>[];
  for (final kind in const [MediaKind.movie, MediaKind.show]) {
    for (final library in withoutHiddenLibraries(libraries, hiddenLibraryKeys, kind: kind)) {
      if (library.hidden || library.isShared) continue;
      if (clientFor(library) == null) continue;
      picked.add(library);
    }
  }
  if (picked.isEmpty) return const [];

  final perLibrary = List<List<KExploreGenreSource>>.filled(picked.length, const []);
  var next = 0;
  Future<void> worker() async {
    while (next < picked.length) {
      final index = next++;
      final library = picked[index];
      final client = clientFor(library)!;
      try {
        final genres = await client.fetchLibraryGenres(library.id, libraryKind: library.kind);
        perLibrary[index] = [
          for (final genre in genres) KExploreGenreSource(library: library, genre: genre, client: client),
        ];
      } catch (e) {
        appLogger.d('Search explore: genres unavailable for ${library.globalKey}', error: e);
      }
    }
  }

  await Future.wait([for (var i = 0; i < math.min(concurrency, picked.length); i++) worker()]);

  // One tile per genre name, in the order the libraries list them (one
  // library after another at each position, so movies and shows mix), holding
  // every library that has it.
  final byName = <String, List<KExploreGenreSource>>{};
  final order = <String>[];
  final longest = perLibrary.fold<int>(0, (max, list) => list.length > max ? list.length : max);
  for (var i = 0; i < longest; i++) {
    for (final list in perLibrary) {
      if (i >= list.length) continue;
      final source = list[i];
      final name = source.genre.title.trim().toLowerCase();
      final sources = byName.putIfAbsent(name, () {
        order.add(name);
        return [];
      });
      sources.add(source);
    }
  }
  // Libraries that list a genre further down still join its tile.
  return [for (final name in order.take(limit)) KExploreGenre(sources: byName[name]!)];
}

/// Pages the titles of a genre tile: the genre's libraries one after the
/// other (all of the first, then the next), each asked only when the list
/// reaches it, so a tile of one library costs one request per page.
class KGenrePager {
  KGenrePager(this.entry);

  final KExploreGenre entry;
  late final List<int?> _totals = List.filled(entry.sources.length, null);

  LibraryQuery _query(KExploreGenreSource source, int offset, int limit) {
    final library = source.library;
    final kind = library.kind == MediaKind.unknown ? null : library.kind;
    return LibraryQuery(
      kind: kind,
      includeKinds: kind == null ? library.defaultBrowseKinds : const [],
      offset: offset,
      limit: limit,
      filters: [
        LibraryFilter(field: MediaFilterField.genre, values: [source.genre.filterValue]),
      ],
    );
  }

  /// The titles from position [start] of the merged list, at most [size].
  Future<LibraryPage<MediaItem>> loadPage(int start, int size) async {
    final items = <MediaItem>[];
    // Titles still to skip before the page begins.
    var remaining = start;
    for (var i = 0; i < entry.sources.length && items.length < size; i++) {
      final source = entry.sources[i];
      final known = _totals[i];
      if (known != null && remaining >= known) {
        remaining -= known;
        continue;
      }
      var offset = remaining;
      remaining = 0;
      final library = source.library;
      while (items.length < size) {
        final page = await source.client.fetchLibraryPagedContent(
          library.id,
          query: _query(source, offset, size - items.length),
          libraryKind: library.kind,
        );
        _totals[i] = page.totalCount;
        if (page.items.isEmpty) {
          // The library ran out before the count it reported: what it really
          // holds is where it ended, so the next library's offset is right.
          if (offset < page.totalCount) _totals[i] = offset;
          // The start lay beyond this library's end: the rest of it is skipped here.
          if (offset >= page.totalCount) remaining = offset - page.totalCount;
          break;
        }
        items.addAll(page.items);
        offset += page.items.length;
        if (offset >= page.totalCount) break;
      }
    }
    final known = _totals.fold<int>(0, (sum, t) => sum + (t ?? 0));
    // While a library is still unasked, claim one more title so the list asks
    // again; an empty page then ends it.
    final complete = _totals.every((t) => t != null);
    return LibraryPage(
      items: items,
      totalCount: complete ? known : math.max(known, start + items.length + 1),
      offset: start,
    );
  }
}

/// Tile palette from the Buscar canvas (light → dark), assigned by position
/// so neighbouring tiles never share a colour.
const List<(Color, Color)> kGenreTilePalette = [
  (Color(0xFF7B5CFF), Color(0xFF1B3A8C)),
  (Color(0xFFF59E0B), Color(0xFFC2410C)),
  (Color(0xFFFDBA74), Color(0xFFB45309)),
  (Color(0xFF5EEAD4), Color(0xFF0F766E)),
  (Color(0xFF38BDF8), Color(0xFF0C3B66)),
  (Color(0xFFFDBA74), Color(0xFFBE185D)),
  (Color(0xFFF59E0B), Color(0xFF7C2D12)),
  (Color(0xFF67E8F9), Color(0xFF134E4A)),
  (Color(0xFFE879F9), Color(0xFF6B21A8)),
  (Color(0xFF22D3EE), Color(0xFF1E3A8A)),
  (Color(0xFFFDA4AF), Color(0xFF9F1239)),
  (Color(0xFFF87171), Color(0xFF7F1D1D)),
  (Color(0xFFFCD34D), Color(0xFF78350F)),
  (Color(0xFFA78BFA), Color(0xFF4C1D95)),
  (Color(0xFFCBD5E1), Color(0xFF334155)),
];

/// Duotone colour matrix: the image in grayscale (slightly brightened and
/// contrasted, like the canvas `grayscale(1) contrast(1.05) brightness(1.3)`)
/// mapped from [dark] (shadows) to [light] (highlights). One filter instead
/// of grayscale + `mix-blend-mode: color`, which needs a layer per tile.
ColorFilter _duotone(Color light, Color dark) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  const gain = 1.3 * 1.05;
  List<double> row(double l, double d) {
    final span = (l - d) * gain;
    return [lr * span, lg * span, lb * span, 0, d * 255];
  }

  return ColorFilter.matrix(<double>[
    ...row(light.r, dark.r),
    ...row(light.g, dark.g),
    ...row(light.b, dark.b),
    0, 0, 0, 1, 0, //
  ]);
}

/// Genre tile of the Search empty state (canvas `.tile`): duotone artwork, a
/// soft glow of the light colour from the top, a bottom fade and the name.
class KGenreTile extends StatelessWidget {
  const KGenreTile({super.key, required this.title, required this.colors, this.client, this.artPath, this.onTap});

  final String title;
  final (Color, Color) colors;
  final MediaServerClient? client;
  final String? artPath;
  final VoidCallback? onTap;

  static const BorderRadius radius = BorderRadius.all(Radius.circular(KRadii.card));

  @override
  Widget build(BuildContext context) {
    final (light, dark) = colors;
    final art = artPath;
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: const Alignment(-0.4, -1), end: const Alignment(0.4, 1), colors: [light, dark]),
      ),
    );
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                gradient,
                if (art != null && client != null)
                  LayoutBuilder(
                    builder: (context, constraints) => OptimizedMediaImage(
                      client: client,
                      imagePath: art,
                      width: constraints.maxWidth,
                      height: constraints.maxHeight,
                      imageType: ImageType.poster,
                      fadeInDuration: KMotion.d(context, KMotion.normal),
                      // The duotone is the image's own paint filter: a
                      // ColorFiltered here is an offscreen pass per tile.
                      colorFilter: _duotone(light, dark),
                      placeholder: (_, _) => const SizedBox.shrink(),
                      errorWidget: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                // Glow (canvas `.glow`, soft-light of the light colour).
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [light.withValues(alpha: 0.35), light.withValues(alpha: 0)],
                      stops: const [0, 0.7],
                    ),
                  ),
                ),
                // Bottom fade behind the name.
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: 0.45,
                    widthFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x59000000)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 10,
                  bottom: 11,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                      color: KColors.text,
                      shadows: [Shadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 1))],
                    ),
                  ),
                ),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
