import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/input_mode_tracker.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_backend.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../models/featured_collection_choice.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../services/settings_mutation_service.dart';
import '../../services/settings_service.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../settings/settings_style.dart';
import '../sheet.dart';
import '../sheet_menu.dart';
import '../tokens.dart';

/// A collection the user may pick for the Home "Fila destacada", with where it
/// lives, for the picker's second line.
typedef KFeaturedCollectionOption = ({FeaturedCollectionChoice choice, String subtitle});

/// Collections already listed, per server and library, kept in memory for
/// [ttl]: reopening the picker is instant instead of asking every server again.
abstract final class KFeaturedOptionsCache {
  static const Duration ttl = Duration(minutes: 5);

  static final Map<String, ({DateTime at, List<KFeaturedCollectionOption> options})> _legs = {};

  /// The cache key of one leg: the active profile is part of it, so a kids or
  /// managed profile never reads what another profile's visibility listed.
  /// [libraryId] is `*` for a server-wide leg.
  static String keyFor({required String? profileId, required String serverId, required String libraryId}) =>
      '${profileId ?? ''}|$serverId|$libraryId';

  static List<KFeaturedCollectionOption>? read(String key, {DateTime? now}) {
    final hit = _legs[key];
    if (hit == null) return null;
    if ((now ?? DateTime.now()).difference(hit.at) >= ttl) {
      _legs.remove(key);
      return null;
    }
    return hit.options;
  }

  static void write(String key, List<KFeaturedCollectionOption> options, {DateTime? now}) =>
      _legs[key] = (at: now ?? DateTime.now(), options: options);

  @visibleForTesting
  static void clear() => _legs.clear();
}

typedef _Leg = ({String key, MediaLibrary library});

/// The (server, library) legs the picker asks: Plex per library, Jellyfin and
/// Emby once per server.
List<_Leg> _legsOf(BuildContext context) {
  final libraries = context.read<LibrariesProvider>().libraries.where(
    (library) =>
        !library.hidden &&
        library.serverId != null &&
        (library.kind == MediaKind.movie || library.kind == MediaKind.show),
  );
  final profileId = context.read<ActiveProfileProvider?>()?.activeId;
  final askedServers = <String>{};
  final legs = <_Leg>[];
  for (final library in libraries) {
    final serverId = library.serverId!;
    final isPlex = library.backend == MediaBackend.plex;
    if (!isPlex && !askedServers.add(serverId)) continue;
    legs.add((
      key: KFeaturedOptionsCache.keyFor(profileId: profileId, serverId: serverId, libraryId: isPlex ? library.id : '*'),
      library: library,
    ));
  }
  return legs;
}

List<KFeaturedCollectionOption> _merge(Iterable<List<KFeaturedCollectionOption>> legs) {
  final byKey = <String, KFeaturedCollectionOption>{};
  for (final leg in legs) {
    for (final option in leg) {
      byKey.putIfAbsent(option.choice.key, () => option);
    }
  }
  return byKey.values.toList()..sort((a, b) => a.choice.title.toLowerCase().compareTo(b.choice.title.toLowerCase()));
}

/// The options when every leg is still in the cache (no network), else null.
List<KFeaturedCollectionOption>? cachedFeaturedCollectionOptions(BuildContext context) {
  final legs = _legsOf(context);
  if (legs.isEmpty) return null;
  final cached = <List<KFeaturedCollectionOption>>[];
  for (final leg in legs) {
    final hit = KFeaturedOptionsCache.read(leg.key);
    if (hit == null) return null;
    cached.add(hit);
  }
  return _merge(cached);
}

/// Every collection of the visible movie and show libraries, from every
/// connected server. Plex lists a library's collections per library; Jellyfin
/// and Emby keep them in one server-wide root, so those servers are asked
/// once. A server that cannot answer is left out; never throws. Answers are
/// cached for [KFeaturedOptionsCache.ttl].
Future<List<KFeaturedCollectionOption>> loadFeaturedCollectionOptions(BuildContext context) async {
  final legs = <Future<List<KFeaturedCollectionOption>>>[];
  for (final leg in _legsOf(context)) {
    final hit = KFeaturedOptionsCache.read(leg.key);
    if (hit != null) {
      legs.add(Future.value(hit));
      continue;
    }
    final client = context.tryGetMediaClientForServer(ServerId(leg.library.serverId!));
    if (client == null) continue;
    legs.add(_collectionsOf(client, leg.library, cacheKey: leg.key));
  }
  return _merge(await Future.wait(legs));
}

/// Safety bound on one leg's listing (pages of 100): the rows are text only
/// and the list is lazy, so this is far past any real collection count and
/// only stops a server that never ends its pages.
const int kFeaturedPickerMaxPages = 200;

@visibleForTesting
Future<List<KFeaturedCollectionOption>> debugCollectionsOf(MediaServerClient client, MediaLibrary library) =>
    _collectionsOf(client, library, cacheKey: 'debug|${library.globalKey}');

Future<List<KFeaturedCollectionOption>> _collectionsOf(
  MediaServerClient client,
  MediaLibrary library, {
  required String cacheKey,
}) async {
  const pageSize = 100;
  const maxPages = kFeaturedPickerMaxPages;
  final isPlex = library.backend == MediaBackend.plex;
  final options = <KFeaturedCollectionOption>[];
  try {
    for (var page = 0; page < maxPages; page++) {
      final result = await client.fetchCollectionsPage(library.id, start: page * pageSize, size: pageSize);
      for (final collection in result.items) {
        final title = collection.title;
        if (title == null || title.isEmpty) continue;
        options.add((
          choice: FeaturedCollectionChoice(
            serverId: library.serverId!,
            collectionId: collection.id,
            title: title,
            // Plex lists a collection's children through its library.
            libraryId: isPlex ? (collection.libraryId ?? library.id) : null,
            libraryTitle: isPlex ? (collection.libraryTitle ?? library.title) : null,
          ),
          subtitle: [if (library.serverName != null) library.serverName!, if (isPlex) library.title].join(' · '),
        ));
      }
      if (result.items.isEmpty || (page + 1) * pageSize >= result.totalCount) break;
    }
    KFeaturedOptionsCache.write(cacheKey, options);
  } catch (_) {
    // This leg's collections are left out (and not cached: asked again).
  }
  return options;
}

/// A sheet result that can also mean "none" (a bare null is "dismissed").
class _Picked {
  const _Picked(this.choice);
  final FeaturedCollectionChoice? choice;
}

/// Fixed row height: lets the list skip all measuring and stay lazy.
const double kFeaturedPickerRowExtent = 64;

/// The picker's list: "none" first, then [options], as one rounded group in
/// the Kinora sheet style (title, subtitle, a check on the chosen row). A lazy
/// builder with a fixed extent, text only (no per-row images), so it scrolls at
/// the display rate however many collections a library has. Rows keep keyboard
/// and remote focus ([KSettingsRow] is focusable).
class KFeaturedCollectionList extends StatelessWidget {
  const KFeaturedCollectionList({
    super.key,
    required this.options,
    required this.current,
    required this.onPick,
    this.autofocusFirst = false,
  });

  final List<KFeaturedCollectionOption> options;
  final FeaturedCollectionChoice? current;
  final ValueChanged<FeaturedCollectionChoice?> onPick;
  final bool autofocusFirst;

  static const BorderRadius _top = BorderRadius.vertical(top: Radius.circular(KSettings.groupRadius));
  static const BorderRadius _bottom = BorderRadius.vertical(bottom: Radius.circular(KSettings.groupRadius));
  static const BorderRadius _all = BorderRadius.all(Radius.circular(KSettings.groupRadius));

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final extent = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3).scale(kFeaturedPickerRowExtent);
    final count = options.length + 1;
    return ListView.builder(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemExtent: extent,
      // The "none" row alone (nothing to list) sits in a box of exactly one
      // row: no room for a bottom inset there.
      padding: EdgeInsets.fromLTRB(16, 0, 16, options.isEmpty ? 0 : bottom + 8),
      itemCount: count,
      itemBuilder: (context, index) {
        final option = index == 0 ? null : options[index - 1];
        final choice = option?.choice;
        final selected = choice?.key == current?.key;
        final subtitle = option?.subtitle;
        final radius = count == 1
            ? _all
            : index == 0
            ? _top
            : index == count - 1
            ? _bottom
            : BorderRadius.zero;
        return Semantics(
          selected: selected,
          inMutuallyExclusiveGroup: true,
          child: DecoratedBox(
            key: ValueKey(choice?.key ?? 'none'),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: index == 0 ? null : const Border(top: BorderSide(color: KSettings.separator)),
            ),
            child: Material(
              color: KSheetMenu.groupFill,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: Center(
                child: KSettingsRow(
                  title: Text(
                    choice?.title ?? t.settings.featuredRowNone,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: subtitle == null || subtitle.isEmpty
                      ? null
                      : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: selected
                      ? const AppIcon(Symbols.check_rounded, size: 20, weight: 600, color: KColors.text)
                      : null,
                  autofocus: index == 0 && autofocusFirst && current == null,
                  onTap: () => onPick(choice),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Asks which collection the "Fila destacada" shows (or none) and stores it.
/// The sheet opens at once at a fixed height (no resizing as data arrives) with
/// a spinner until the collections are loaded.
Future<void> showFeaturedCollectionPicker(BuildContext context) async {
  final current = SettingsService.instance.read(SettingsService.featuredCollection);
  final cached = cachedFeaturedCollectionOptions(context);
  final options = cached != null ? Future.value(cached) : loadFeaturedCollectionOptions(context);
  final focusFirstItem = InputModeTracker.isKeyboardMode(context, listen: false);
  final picked = await showKSheet<_Picked>(
    context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final height = MediaQuery.sizeOf(sheetContext).height * 0.7;
      return SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(t.settings.featuredRowPickTitle, style: Theme.of(sheetContext).textTheme.titleLarge),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<KFeaturedCollectionOption>>(
                future: options,
                initialData: cached,
                builder: (context, snapshot) {
                  if (!snapshot.hasData && snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
                  }
                  final loaded = snapshot.data ?? const <KFeaturedCollectionOption>[];
                  final list = KFeaturedCollectionList(
                    options: loaded,
                    current: current,
                    autofocusFirst: focusFirstItem,
                    onPick: (choice) => Navigator.of(sheetContext).pop(_Picked(choice)),
                  );
                  if (loaded.isNotEmpty) return list;
                  return Column(
                    children: [
                      SizedBox(height: kFeaturedPickerRowExtent, child: list),
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(t.settings.featuredRowNoCollections, textAlign: TextAlign.center),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return;
  final failure = await const SettingsMutationService().write(
    context,
    SettingsService.featuredCollection,
    picked.choice,
  );
  if (failure != null && context.mounted) showErrorSnackBar(context, failure.display);
}
