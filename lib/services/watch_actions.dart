import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../providers/discover_provider.dart';
import '../providers/offline_mode_provider.dart';
import '../utils/app_logger.dart';
import '../providers/offline_watch_provider.dart';
import '../utils/provider_extensions.dart';
import '../utils/watch_state_notifier.dart';
import 'trackers/tracker_coordinator.dart';

enum WatchMarkOutcome {
  /// Queued for later sync (offline). The offline provider emitted the event.
  queuedOffline,

  /// Marked on the server; event emitted, trackers fired.
  marked,

  /// Nothing to do (no server id / no bound client).
  skipped,
}

/// Orchestrates watched/unwatched marks: routes offline marks to the offline
/// queue, online marks to the backend client, emits the single
/// [WatchStateNotifier] event, and fires trackers. UI surfaces call this
/// instead of hand-rolling the offline/online + tracker dance; snackbars and
/// refresh callbacks stay with the caller. Client `markWatched`/`markUnwatched`
/// are transport-only — they must never be called directly from UI code.
class WatchActions {
  WatchActions._();

  /// The other copies of [item] merged into its Continue Watching row (the
  /// same title on another server or library), without [item] itself.
  static List<MediaItem> otherCopiesOf(BuildContext context, MediaItem item) {
    final copies = Provider.of<DiscoverProvider?>(context, listen: false)?.continueWatchingCopiesOf(item);
    if (copies == null) return const [];
    return [
      for (final copy in copies)
        if (copy.globalKey != item.globalKey) copy,
    ];
  }

  /// How long the tap waits for the merged copies' servers. A slower one goes
  /// on in the background (its errors are logged by the request itself).
  static const copyWait = Duration(seconds: 3);

  static Future<void> _alongside(List<Future<void>> requests) async {
    if (requests.isEmpty) return;
    try {
      await Future.wait(requests).timeout(copyWait);
    } on TimeoutException {
      appLogger.d('A merged copy is slow to answer; carrying on without it');
    }
  }

  /// The copies whose server is connected, with its client.
  static List<(MediaItem, MediaServerClient)> _clientsOf(BuildContext context, List<MediaItem> copies) => [
    for (final copy in copies)
      if (context.tryGetMediaClientForServer(serverIdOrNull(copy.serverId)) case final client?) (copy, client),
  ];

  /// Marks [item] watched/unwatched. [offline] overrides the
  /// [OfflineModeProvider] read for callers that already know (e.g. screens
  /// rendering downloaded content).
  ///
  /// [copies] are the other copies of the title merged into its Continue
  /// Watching row ([otherCopiesOf] when omitted): they are marked too, or the
  /// next refresh would bring the title back from its other server. Trackers
  /// are told once, for [item].
  static Future<WatchMarkOutcome> setWatched(
    BuildContext context,
    MediaItem item, {
    required bool watched,
    bool? offline,
    List<MediaItem>? copies,
  }) async {
    final others = copies ?? otherCopiesOf(context, item);
    final isOffline = offline ?? context.read<OfflineModeProvider>().isOffline;
    final serverId = item.serverId;

    if (isOffline && serverId != null) {
      final offlineWatch = context.read<OfflineWatchProvider>();
      if (watched) {
        await offlineWatch.markAsWatched(serverId: ServerId(serverId), itemId: item.id);
      } else {
        await offlineWatch.markAsUnwatched(serverId: ServerId(serverId), itemId: item.id);
      }
      for (final copy in others) {
        final copyServer = copy.serverId;
        if (copyServer == null) continue;
        if (watched) {
          await offlineWatch.markAsWatched(serverId: ServerId(copyServer), itemId: copy.id);
        } else {
          await offlineWatch.markAsUnwatched(serverId: ServerId(copyServer), itemId: copy.id);
        }
      }
      return WatchMarkOutcome.queuedOffline;
    }

    if (serverId == null) return WatchMarkOutcome.skipped;
    final client = context.tryGetMediaClientForServer(ServerId(serverId));
    if (client == null) return WatchMarkOutcome.skipped;
    final copyClients = _clientsOf(context, others);

    if (watched) {
      await client.markWatched(item);
    } else {
      await client.markUnwatched(item);
    }
    WatchStateNotifier().notifyWatched(
      item: item,
      isNowWatched: watched,
      cacheServerId: client.cacheServerId,
      serverAcknowledged: true,
    );
    unawaited(
      watched
          ? TrackerCoordinator.instance.markWatched(item, client)
          : TrackerCoordinator.instance.markUnwatched(item, client),
    );
    await _alongside([
      for (final (copy, copyClient) in copyClients)
        () async {
          // The local state follows at once, so the copy does not reappear
          // while its (maybe slow) server answers.
          WatchStateNotifier().notifyWatched(
            item: copy,
            isNowWatched: watched,
            cacheServerId: copyClient.cacheServerId,
          );
          try {
            if (watched) {
              await copyClient.markWatched(copy);
            } else {
              await copyClient.markUnwatched(copy);
            }
          } catch (e) {
            // The title itself is marked; the next refresh settles a copy that failed.
            appLogger.w('Could not mark the copy ${copy.globalKey} on its server', error: e);
          }
        }(),
    ]);
    return WatchMarkOutcome.marked;
  }

  /// Removes [item] from Continue Watching without touching watch state.
  /// Throws when no client is bound for the item's server (mirrors the
  /// pre-existing menu behaviour so callers surface an error snackbar).
  /// The merged copies of the row go with it, or the other server's copy
  /// would take its place at the next refresh.
  static Future<void> removeFromContinueWatching(
    BuildContext context,
    MediaItem item, {
    List<MediaItem>? copies,
  }) async {
    final others = copies ?? otherCopiesOf(context, item);
    final client = context.getMediaClientForServer(ServerId(item.serverId!));
    final copyClients = _clientsOf(context, others);
    await client.removeFromContinueWatching(item);
    WatchStateNotifier().notifyRemovedFromContinueWatching(item: item);
    await _alongside([
      for (final (copy, copyClient) in copyClients)
        () async {
          WatchStateNotifier().notifyRemovedFromContinueWatching(item: copy);
          try {
            await copyClient.removeFromContinueWatching(copy);
          } catch (e) {
            appLogger.w('Could not remove the copy ${copy.globalKey} from Continue Watching', error: e);
          }
        }(),
    ]);
  }
}
