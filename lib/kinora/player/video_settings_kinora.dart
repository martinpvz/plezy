part of '../../widgets/video_controls/sheets/video_settings_sheet.dart';

/// The Kinora phone, tablet and desktop presentation of `VideoSettingsSheet`: grouped iOS rows (a grey value and a
/// chevron at the right, white switches, a check on the chosen option), no leading icons, one header (title left,
/// round close right; a round back on a sub-page that slides in).
///
/// A part of the sheet's library on purpose, like the TV panel: every row reads the sheet's state and calls the
/// same setters, so which rows appear and what a pick does (the pref writes and their ordering guard included)
/// is decided in one place. Only the drawing is new.
extension _VideoSettingsKinora on _VideoSettingsSheetState {
  Widget _buildKinoraPage() {
    final menu = _currentView == _SettingsView.menu;
    return KSheetPageSwitcher(
      pageKey: _currentView,
      forward: _kForward,
      child: KSheetPage(title: _getTitle(), onBack: menu ? null : _navigateBack, child: _kBody()),
    );
  }

  Widget _kBody() {
    switch (_currentView) {
      case _SettingsView.menu:
        return _kMenu();
      case _SettingsView.speed:
        return _kSpeed();
      case _SettingsView.zoom:
        return _kZoom();
      case _SettingsView.versionQuality:
        return _buildVersionQualityView();
      case _SettingsView.sleep:
        return _buildSleepView();
      case _SettingsView.audioDevice:
        return _kAudioDevices();
      case _SettingsView.shader:
        return _kShaders();
      case _SettingsView.dvConversion:
        return _kChoices([
          for (final mode in _kDvModes())
            (
              title: mode.title,
              subtitle: mode.subtitle,
              selected: _dvConversionMode == mode.value,
              onTap: () => _setDebugDvConversionMode(mode.value),
            ),
        ]);
      case _SettingsView.hdrToneMapping:
        return _kChoices([
          for (final mode in HdrToneMapping.values)
            (
              title: _formatHdrToneMapping(mode),
              subtitle: switch (mode) {
                HdrToneMapping.compositor => t.videoSettings.hdrToneMappingCompositorDescription,
                HdrToneMapping.player => t.videoSettings.hdrToneMappingPlayerDescription,
              },
              selected: _hdrToneMapping == mode,
              onTap: () => _setHdrToneMapping(mode),
            ),
        ]);
      case _SettingsView.audioChannelLimit:
        final selected = _displayedAudioChannelLimit;
        return _kChoices([
          for (final limit in AudioChannelLimit.available(exoPlayer: _isExoPlayer))
            (
              title: audioChannelLimitLabel(limit),
              subtitle: audioChannelLimitDescription(limit),
              selected: selected == limit,
              onTap: () => _setAudioChannelLimit(limit),
            ),
        ]);
    }
  }

  List<({String value, String title, String subtitle})> _kDvModes() => [
    (value: 'auto', title: t.settings.dvConversionAuto, subtitle: t.settings.dvConversionAutoDescription),
    (value: 'disabled', title: t.settings.dvConversionNative, subtitle: t.settings.dvConversionNativeDescription),
    (value: 'dv81', title: t.settings.dvConversionDv81, subtitle: t.settings.dvConversionDv81Description),
    (
      value: 'hevc_strip',
      title: t.settings.dvConversionHevcStrip,
      subtitle: t.settings.dvConversionHevcStripDescription,
    ),
  ];

  /// One group of single-choice rows.
  Widget _kChoices(List<({String title, String? subtitle, bool selected, VoidCallback onTap})> options) {
    return KSheetGroup(
      children: [
        for (final option in options)
          KSheetRow(
            label: option.title,
            subtitle: option.subtitle,
            checked: option.selected,
            maxLines: 2,
            ring: true,
            onTap: option.onTap,
          ),
      ],
    );
  }

  // Menu ---------------------------------------------------------------------

  /// The menu, in the order of the mockup: speed, version and quality, timer / the video rows / audio sync,
  /// subtitle sync, audio output, normalise volume, channels / autoplay next, performance overlay / file info and
  /// the room / debug. A row that does not apply is absent and a group with no rows is not drawn.
  Widget _kMenu() {
    final sleepTimer = SleepTimerService();
    final isDesktop = PlatformDetector.isDesktop(context);

    final playback = <Widget>[
      if (_state.canControl && !_state.isLive)
        StreamBuilder<double>(
          stream: widget.player.streams.rate,
          initialData: widget.player.state.rate,
          builder: (context, snapshot) {
            final currentRate = _displayedRate(snapshot.data ?? 1.0);
            return _SettingsMenuItem(
              icon: Symbols.speed_rounded,
              title: t.videoSettings.playbackSpeed,
              valueText: formatPlaybackRate(currentRate, normalAtOne: true),
              onTap: () => _navigateTo(_SettingsView.speed),
            );
          },
        ),
      if (_hasVersionQuality)
        _SettingsMenuItem(
          icon: Symbols.art_track_rounded,
          title: _versionQualityTitle(),
          valueText: _versionQualityValueText(),
          allowValueOverflow: true,
          onTap: () => _navigateTo(_SettingsView.versionQuality),
        ),
      ListenableBuilder(
        listenable: sleepTimer,
        builder: (context, _) => _SettingsMenuItem(
          icon: Symbols.bedtime_rounded,
          title: t.videoSettings.sleepTimer,
          valueText: _formatSleepTimer(sleepTimer),
          onTap: () => _navigateTo(_SettingsView.sleep),
        ),
      ),
    ];

    final video = <Widget>[
      if (_state.onVideoZoomChanged != null || _state.onResetVideoZoom != null)
        _SettingsMenuItem(
          icon: Symbols.zoom_in_rounded,
          title: t.videoSettings.zoom,
          valueText: _formatZoomScale(_zoomScale),
          onTap: () => _navigateTo(_SettingsView.zoom),
        ),
      if (_supportsHdrControl)
        _SettingsToggleItem(
          pref: SettingsService.enableHDR,
          icon: Symbols.hdr_strong_rounded,
          title: t.videoSettings.hdr,
          onAfterWrite: _setHdrEnabled,
        ),
      if (_supportsHdrControl && PlayerNative.usesLinuxVideoPlane)
        _SettingsMenuItem(
          icon: Symbols.tonality_rounded,
          title: t.videoSettings.hdrToneMapping,
          valueText: _formatHdrToneMapping(_hdrToneMapping),
          onTap: () => _navigateTo(_SettingsView.hdrToneMapping),
        ),
      if (_state.shaderService != null && _state.shaderService!.isSupported)
        _SettingsMenuItem(
          icon: Symbols.auto_fix_high_rounded,
          title: t.shaders.title,
          valueText: _shaderPresetTitle(_state.shaderService!.currentPreset),
          onTap: () => _navigateTo(_SettingsView.shader),
        ),
      if (_state.onToggleAmbientLighting != null)
        KSheetSwitchRow(
          label: t.videoControls.ambientLighting,
          value: _state.isAmbientLightingEnabled,
          onChanged: (_) {
            _state.onToggleAmbientLighting?.call();
            OverlaySheetController.of(context).close();
          },
        ),
    ];

    final audio = <Widget>[
      _SettingsMenuItem(
        icon: Symbols.sync_rounded,
        title: t.videoSettings.audioSync,
        valueText: formatSyncOffsetSpaced(_audioSyncOffset.toDouble()),
        onTap: () => _openSyncBar(isSubtitle: false),
      ),
      _SettingsMenuItem(
        icon: Symbols.subtitles_rounded,
        title: t.videoSettings.subtitleSync,
        valueText: formatSyncOffsetSpaced(_subtitleSyncOffset.toDouble()),
        onTap: () => _openSyncBar(isSubtitle: true),
      ),
      if (isDesktop)
        StreamBuilder<AudioDevice>(
          stream: widget.player.streams.audioDevice,
          initialData: widget.player.state.audioDevice,
          builder: (context, snapshot) {
            final currentDevice = snapshot.data ?? widget.player.state.audioDevice;
            final deviceLabel = currentDevice.description.isEmpty ? currentDevice.name : currentDevice.description;
            return _SettingsMenuItem(
              icon: Symbols.speaker_rounded,
              title: t.videoSettings.audioOutput,
              valueText: deviceLabel,
              allowValueOverflow: true,
              onTap: () => _navigateTo(_SettingsView.audioDevice),
            );
          },
        ),
      if (Platform.isIOS) _AudioRenderingModeItem(player: widget.player),
      _SettingsToggleItem(
        pref: SettingsService.audioNormalization,
        icon: Symbols.graphic_eq_rounded,
        title: t.videoSettings.audioNormalization,
        subtitle: PlatformDetector.supportsAudioPassthrough()
            ? t.videoSettings.audioNormalizationDisablesPassthrough
            : null,
        onAfterWrite: widget.player.setAudioNormalization,
      ),
      _SettingsMenuItem(
        icon: Symbols.speaker_group_rounded,
        title: t.settings.audioChannelLimit,
        valueText: audioChannelLimitLabel(_displayedAudioChannelLimit),
        onTap: () => _navigateTo(_SettingsView.audioChannelLimit),
      ),
    ];

    final behaviour = <Widget>[
      _SettingsToggleItem(
        pref: SettingsService.autoPlayNextEpisode,
        icon: Symbols.skip_next_rounded,
        title: t.videoControls.autoPlayNext,
      ),
      _SettingsToggleItem(
        pref: SettingsService.showPerformanceOverlay,
        icon: Symbols.analytics_rounded,
        title: t.videoSettings.performanceOverlay,
      ),
    ];

    final about = <Widget>[
      if (_fileInfoClient() case final client?)
        _SettingsMenuItem(
          icon: Symbols.info_rounded,
          title: t.mediaMenu.fileInfo,
          valueText: '',
          onTap: () => unawaited(
            OverlaySheetController.of(context).push<void>(
              builder: (_) => _FileInfoPage(client: client, item: _state.metadata!),
            ),
          ),
        ),
      if (context.watch<WatchTogetherProvider?>() case final watchTogether? when watchTogether.isInSession)
        _SettingsMenuItem(
          icon: Symbols.group_rounded,
          title: t.watchTogether.title,
          valueText: t.watchTogether.participantCount(n: watchTogether.participantCount),
          onTap: () => unawaited(
            OverlaySheetController.of(context).push<void>(builder: (_) => const WatchSessionSheet(nested: true)),
          ),
        ),
    ];

    // Debug builds only, last.
    final debug = <Widget>[
      if (_showDebugDvConversionMode)
        _SettingsMenuItem(
          icon: Symbols.hdr_strong_rounded,
          title: t.settings.dvConversionMode,
          valueText: _formatDvConversionMode(_dvConversionMode),
          onTap: () => _navigateTo(_SettingsView.dvConversion),
        ),
      if (kDebugMode && Platform.isAndroid && widget.player.playerType == 'exoplayer')
        KSheetRow(
          label: 'Trigger MPV Fallback',
          ring: true,
          onTap: () {
            const MethodChannel('com.plezy/exo_player').invokeMethod('triggerFallback');
            OverlaySheetController.of(context).close();
          },
        ),
      if (kDebugMode)
        for (final status in const [403, 500, 404, 503])
          KSheetRow(
            label: 'Simulate HTTP $status from server',
            ring: true,
            onTap: () {
              final player = widget.player;
              OverlaySheetController.of(context).close();
              if (player is PlayerBase) {
                player.debugSimulateServerHttpError(status);
              }
            },
          ),
    ];

    return KSheetStack(
      children: [
        for (final rows in [playback, video, audio, behaviour, about, debug])
          if (rows.isNotEmpty) KSheetGroup(children: rows),
      ],
    );
  }

  // Pages --------------------------------------------------------------------

  Widget _kSpeed() {
    return StreamBuilder<double>(
      stream: widget.player.streams.rate,
      initialData: widget.player.state.rate,
      builder: (context, snapshot) {
        final currentRate = _displayedRate(snapshot.data ?? 1.0);
        return _kChoices([
          for (final speed in _VideoSettingsSheetState._speeds)
            (
              title: formatPlaybackRate(speed, normalAtOne: true),
              subtitle: null,
              selected: (currentRate - speed).abs() < 0.01,
              onTap: () => _selectSpeed(speed),
            ),
        ]);
      },
    );
  }

  Widget _kZoom() {
    return KSheetGroup(
      children: [
        KSheetRow(label: t.common.reset, ring: true, onTap: _resetZoomScale),
        for (final scale in _VideoSettingsSheetState._zoomPresets)
          KSheetRow(
            label: _formatZoomScale(scale),
            checked: (_zoomScale - scale).abs() < 0.005,
            ring: true,
            onTap: () => _setZoomScale(scale),
          ),
      ],
    );
  }

  Widget _kAudioDevices() {
    return StreamBuilder<List<AudioDevice>>(
      stream: widget.player.streams.audioDevices,
      initialData: widget.player.state.audioDevices,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? [];
        return StreamBuilder<AudioDevice>(
          stream: widget.player.streams.audioDevice,
          initialData: widget.player.state.audioDevice,
          builder: (context, selectedSnapshot) {
            final currentDevice = selectedSnapshot.data ?? widget.player.state.audioDevice;

            // The list arrives asynchronously, so an empty one is the first frame: a fixed note, not a bare page.
            if (devices.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    t.videoControls.noAudioDevicesAvailable,
                    textAlign: TextAlign.center,
                    style: KSettings.valueText,
                  ),
                ),
              );
            }

            KSheetRow tile(AudioDevice device) => KSheetRow(
              label: device.description.isEmpty ? device.name : device.description,
              checked: device.name == currentDevice.name,
              maxLines: 2,
              ring: true,
              onTap: () => _setAudioDevice(device),
            );

            // The same physical device under several backends: one labelled group per backend.
            final descCounts = <String, int>{};
            for (final d in devices) {
              final desc = d.description.isEmpty ? d.name : d.description;
              descCounts[desc] = (descCounts[desc] ?? 0) + 1;
            }
            if (!descCounts.values.any((c) => c > 1)) {
              return KSheetGroup(children: [for (final d in devices) tile(d)]);
            }
            final ungrouped = <AudioDevice>[];
            final groups = <String, List<AudioDevice>>{};
            for (final d in devices) {
              if (!d.name.contains('/')) {
                ungrouped.add(d);
              } else {
                (groups[_VideoSettingsSheetState._audioBackend(d.name)] ??= []).add(d);
              }
            }
            return KSheetStack(
              children: [
                if (ungrouped.isNotEmpty) KSheetGroup(children: [for (final d in ungrouped) tile(d)]),
                for (final entry in groups.entries)
                  KSheetGroup(
                    label: _VideoSettingsSheetState._formatBackend(entry.key),
                    children: [for (final d in entry.value) tile(d)],
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _kShaders() {
    if (_state.shaderService == null) return const SizedBox.shrink();
    return Consumer<ShaderProvider>(
      builder: (context, shaderProvider, _) {
        final currentPreset = _state.shaderService!.currentPreset;
        return KSheetStack(
          children: [
            KSheetGroup(
              children: [
                for (final preset in shaderProvider.allPresets)
                  KSheetRow(
                    label: _shaderPresetTitle(preset),
                    subtitle: _getShaderSubtitle(preset),
                    checked: preset.id == currentPreset.id,
                    maxLines: 2,
                    ring: true,
                    // A custom shader can be deleted: a 44 px target at the right, beside the check.
                    trailing: preset.type == ShaderPresetType.custom
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (preset.id == currentPreset.id) ...[
                                const AppIcon(Symbols.check_rounded, size: 20, weight: 600, color: KColors.text),
                                const SizedBox(width: 4),
                              ],
                              Semantics(
                                button: true,
                                label: t.shaders.deleteShader,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _deleteCustomShader(shaderProvider, preset),
                                  child: const SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Center(
                                      child: AppIcon(Symbols.delete_rounded, size: 20, color: KSettings.value),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : null,
                    onTap: () => _selectShader(shaderProvider, preset),
                  ),
              ],
            ),
            KSheetGroup(
              children: [
                KSheetRow(label: t.shaders.importShader, ring: true, onTap: () => _importCustomShader(shaderProvider)),
              ],
            ),
          ],
        );
      },
    );
  }
}
