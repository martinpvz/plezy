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
import '../../utils/dialogs.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/scroll_ink_boundary.dart';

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

/// A dialog result that can also mean "none" (a bare null is "dismissed").
class _Picked {
  const _Picked(this.choice);
  final FeaturedCollectionChoice? choice;
}

/// Asks which collection the "Fila destacada" shows (or none) and stores it.
Future<void> showFeaturedCollectionPicker(BuildContext context) async {
  final current = SettingsService.instance.read(SettingsService.featuredCollection);
  final options = loadFeaturedCollectionOptions(context);
  final focusFirstItem = InputModeTracker.isKeyboardMode(context, listen: false);
  final picked = await showScopedDialog<_Picked>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(t.settings.featuredRowPickTitle),
      contentPadding: const EdgeInsets.only(top: 12, bottom: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<List<KFeaturedCollectionOption>>(
          future: options,
          builder: (context, snapshot) {
            Widget row(FeaturedCollectionChoice? choice, String title, String? subtitle, {bool autofocus = false}) {
              final selected = choice?.key == current?.key;
              return FocusableListTile(
                key: ValueKey(choice?.key ?? 'none'),
                leading: AppIcon(
                  selected ? Symbols.radio_button_checked_rounded : Symbols.radio_button_unchecked_rounded,
                  color: selected ? Theme.of(context).colorScheme.primary : null,
                ),
                title: Text(title),
                subtitle: subtitle == null || subtitle.isEmpty ? null : Text(subtitle),
                selected: selected,
                autofocus: autofocus && focusFirstItem,
                onTap: () => Navigator.of(dialogContext).pop(_Picked(choice)),
              );
            }

            final loaded = snapshot.data;
            return ScrollInkBoundary(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    row(null, t.settings.featuredRowNone, null, autofocus: current == null),
                    if (snapshot.connectionState != ConnectionState.done)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
                      )
                    else if (loaded == null || loaded.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(t.settings.featuredRowNoCollections, textAlign: TextAlign.center),
                      )
                    else
                      for (final option in loaded) row(option.choice, option.choice.title, option.subtitle),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final failure = await const SettingsMutationService().write(
    context,
    SettingsService.featuredCollection,
    picked.choice,
  );
  if (failure != null && context.mounted) showErrorSnackBar(context, failure.display);
}
