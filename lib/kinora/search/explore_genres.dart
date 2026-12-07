import 'dart:async';

import 'package:flutter/material.dart';

import '../../media/library_genre.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import '../kinora.dart';

/// One genre tile of the Search empty state, with the library it browses.
class KExploreGenre {
  const KExploreGenre({required this.library, required this.genre, required this.client});
  final MediaLibrary library;
  final LibraryGenre genre;
  final MediaServerClient client;
}

/// Genres of the user's first movie and first show library (the Genres tab
/// data), interleaved and de-duplicated by name. Libraries without a client
/// or that fail to answer are skipped; an empty list means "no data".
Future<List<KExploreGenre>> loadExploreGenres({
  required List<MediaLibrary> libraries,
  required Set<String> hiddenLibraryKeys,
  required MediaServerClient? Function(MediaLibrary library) clientFor,
  int limit = 15,
}) async {
  final picked = <MediaLibrary>[];
  for (final kind in const [MediaKind.movie, MediaKind.show]) {
    for (final library in libraries) {
      if (library.kind != kind || library.hidden || library.isShared) continue;
      if (hiddenLibraryKeys.contains(library.globalKey)) continue;
      if (clientFor(library) == null) continue;
      picked.add(library);
      break;
    }
  }
  if (picked.isEmpty) return const [];

  final perLibrary = await Future.wait([
    for (final library in picked)
      () async {
        final client = clientFor(library)!;
        try {
          final genres = await client.fetchLibraryGenres(library.id, libraryKind: library.kind);
          return [for (final genre in genres) KExploreGenre(library: library, genre: genre, client: client)];
        } catch (e) {
          appLogger.d('Search explore: genres unavailable for ${library.globalKey}', error: e);
          return const <KExploreGenre>[];
        }
      }(),
  ]);

  final seen = <String>{};
  final merged = <KExploreGenre>[];
  final longest = perLibrary.fold<int>(0, (max, list) => list.length > max ? list.length : max);
  for (var i = 0; i < longest && merged.length < limit; i++) {
    for (final list in perLibrary) {
      if (i >= list.length || merged.length >= limit) continue;
      final entry = list[i];
      if (seen.add(entry.genre.title.trim().toLowerCase())) merged.add(entry);
    }
  }
  return merged;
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
                  ColorFiltered(
                    colorFilter: _duotone(light, dark),
                    child: LayoutBuilder(
                      builder: (context, constraints) => OptimizedMediaImage(
                        client: client,
                        imagePath: art,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        imageType: ImageType.poster,
                        fadeInDuration: KMotion.d(context, KMotion.normal),
                        placeholder: (_, _) => const SizedBox.shrink(),
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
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
