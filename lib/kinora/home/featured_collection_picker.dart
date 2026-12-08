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
import '../../providers/libraries_provider.dart';
import '../../services/settings_mutation_service.dart';
import '../../services/settings_service.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../sheet.dart';

/// A collection the user may pick for the Home "Fila destacada", with where it
/// lives, for the picker's second line.
typedef KFeaturedCollectionOption = ({FeaturedCollectionChoice choice, String subtitle});

/// Every collection of the visible movie and show libraries, from every
/// connected server. Plex lists a library's collections per library; Jellyfin
/// and Emby keep them in one server-wide root, so those servers are asked
/// once. A server that cannot answer is left out; never throws.
Future<List<KFeaturedCollectionOption>> loadFeaturedCollectionOptions(BuildContext context) async {
  final libraries = context.read<LibrariesProvider>().libraries.where(
    (library) =>
        !library.hidden &&
        library.serverId != null &&
        (library.kind == MediaKind.movie || library.kind == MediaKind.show),
  );
  final legs = <Future<List<KFeaturedCollectionOption>>>[];
  final askedServers = <String>{};
  for (final library in libraries) {
    final serverId = library.serverId!;
    if (library.backend != MediaBackend.plex && !askedServers.add(serverId)) continue;
    final client = context.tryGetMediaClientForServer(ServerId(serverId));
    if (client == null) continue;
    legs.add(_collectionsOf(client, library));
  }
  final byKey = <String, KFeaturedCollectionOption>{};
  for (final leg in await Future.wait(legs)) {
    for (final option in leg) {
      byKey.putIfAbsent(option.choice.key, () => option);
    }
  }
  return byKey.values.toList()..sort((a, b) => a.choice.title.toLowerCase().compareTo(b.choice.title.toLowerCase()));
}

Future<List<KFeaturedCollectionOption>> _collectionsOf(MediaServerClient client, MediaLibrary library) async {
  const pageSize = 100;
  const maxPages = 5;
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
  } catch (_) {
    // This leg's collections are left out.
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

/// The picker's list: "none" first, then [options]. A lazy builder with a fixed
/// extent, text only (no per-row images), so it scrolls at the display rate
/// however many collections a library has.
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

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListView.builder(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemExtent: kFeaturedPickerRowExtent,
      padding: EdgeInsets.only(bottom: bottom + 8),
      itemCount: options.length + 1,
      itemBuilder: (context, index) {
        final option = index == 0 ? null : options[index - 1];
        final choice = option?.choice;
        final selected = choice?.key == current?.key;
        final subtitle = option?.subtitle;
        return FocusableListTile(
          key: ValueKey(choice?.key ?? 'none'),
          leading: AppIcon(
            selected ? Symbols.radio_button_checked_rounded : Symbols.radio_button_unchecked_rounded,
            color: selected ? Theme.of(context).colorScheme.primary : null,
          ),
          title: Text(choice?.title ?? t.settings.featuredRowNone, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: subtitle == null || subtitle.isEmpty
              ? null
              : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: selected,
          autofocus: index == 0 && autofocusFirst && current == null,
          onTap: () => onPick(choice),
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
  final options = loadFeaturedCollectionOptions(context);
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
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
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
