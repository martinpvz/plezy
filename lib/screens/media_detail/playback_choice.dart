part of '../media_detail_screen.dart';

/// Kinora: the version / quality the detail page will hand the player on Play,
/// picked for this visit only (see `lib/kinora/detail/playback_choice.dart`).
extension _MediaDetailPlaybackChoice on _MediaDetailScreenState {
  /// The choice for [target] (the item Play starts), created on first ask with
  /// the defaults the player itself would use. Null offline, while the item's
  /// server is unreachable, or without a target; whether there is anything to
  /// choose is [KPlaybackChoice.available].
  KPlaybackChoice? _playbackChoiceFor(BuildContext context, MediaItem? target) {
    if (target == null || widget.isOffline || !_canUseDetail) return null;
    final key = target.globalKey;
    final existing = _playbackChoices[key];
    if (existing != null) return existing;
    final serverId = serverIdOrNull(target.serverId);
    if (serverId == null) return null;
    final manager = context.read<MultiServerProvider>().serverManager;
    if (!manager.isClientOnline(serverId)) return null;
    final client = manager.getClient(serverId);
    // The same flag Play Version and the in-player sheet read.
    final canTranscode = client?.capabilities.videoTranscoding ?? false;
    final settings = SettingsService.instance;
    final startup = TranscodeQualityPreset.resolveStartupDefault(
      serverSupportsTranscoding: canTranscode,
      onCellularOnly: context.read<OfflineModeProvider?>()?.isCellularOnly ?? false,
      cellularDefault: settings.read(SettingsService.cellularQualityPreset),
      generalDefault: settings.read(SettingsService.defaultQualityPreset),
    );
    final choice = KPlaybackChoice(
      itemKey: key,
      canTranscode: canTranscode,
      versions: _probedPlaybackItems[key]?.mediaVersions ?? target.mediaVersions ?? const [],
      defaultPreset: startup,
      preset: _playbackQualityPick,
      durationMs: target.durationMs,
    );
    choice.onPresetSelected = (preset) => _playbackQualityPick = preset == choice.defaultPreset ? null : preset;
    _playbackChoices[key] = choice;
    if (client != null) unawaited(_loadPlaybackChoiceVersions(choice, target, client));
    return choice;
  }

  Future<void> _loadPlaybackChoiceVersions(KPlaybackChoice choice, MediaItem target, MediaServerClient client) async {
    final key = choice.itemKey;
    final versions = await resolveMediaVersions(
      target,
      client,
      fallbackVersions: _probedPlaybackItems[key]?.mediaVersions,
    );
    if (!mounted || _playbackChoices[key] != choice) return;
    final saved = await savedMediaVersionPreferenceFor(target);
    if (!mounted || _playbackChoices[key] != choice) return;
    choice.setVersions(versions, saved?.resolveIndex(versions) ?? 0);
  }

  /// What Play passes the player for [item]: nothing when the user left the
  /// sheet alone (Play behaves as it always did). A changed version is saved
  /// like "Play version" does; the quality is never saved.
  Future<({int? index, String? sourceId, TranscodeQualityPreset? preset})> _consumePlaybackChoice(
    MediaItem item,
  ) async {
    final choice = _playbackChoices[item.globalKey];
    if (choice == null || !choice.touched) return (index: null, sourceId: null, preset: null);
    final version = choice.version;
    if (choice.versionChanged) {
      await saveMediaVersionPreferenceFor(item, index: choice.versionIndex, versions: choice.versions);
      choice.markVersionSaved();
    }
    final sourceId = version == null || version.id.isEmpty ? null : version.id;
    return (
      index: version == null ? null : choice.versionIndex,
      sourceId: sourceId,
      preset: choice.canTranscode ? choice.preset : null,
    );
  }
}
