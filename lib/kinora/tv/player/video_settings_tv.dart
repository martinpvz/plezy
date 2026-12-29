part of '../../../widgets/video_controls/sheets/video_settings_sheet.dart';

/// The Kinora TV presentation of `VideoSettingsSheet`: the right-hand panel of
/// the audio / subtitles menu ([KTvSettingsPage]) instead of Plezy's sheet.
///
/// A part of the sheet's library on purpose: every row here reads the sheet's
/// state and calls the same setters, so which rows appear and what a pick does
/// is decided in one place, the sheet. Only the drawing is new.
extension _VideoSettingsTv on _VideoSettingsSheetState {
  Widget _buildTvPanel() {
    final menu = _currentView == _SettingsView.menu;
    Widget page({String? subtitle, required List<KTvSettingsGroup> groups}) => KTvSettingsPage(
      key: ValueKey(_currentView),
      title: _getTitle(),
      subtitle: subtitle,
      onBack: menu ? null : _tvBack,
      onClose: () => OverlaySheetController.of(context).close(),
      groups: groups,
    );

    switch (_currentView) {
      case _SettingsView.menu:
        return page(groups: _tvMenuGroups());
      case _SettingsView.speed:
        return page(groups: [_tvSpeedGroup()]);
      case _SettingsView.zoom:
        return page(groups: [_tvZoomGroup()]);
      case _SettingsView.versionQuality:
        return page(groups: _tvVersionQualityGroups());
      case _SettingsView.sleep:
        return _tvSleep();
      case _SettingsView.audioDevice:
        return _tvAudioDevices();
      case _SettingsView.shader:
        return _tvShaders();
      case _SettingsView.dvConversion:
        return page(groups: [_tvDvConversionGroup()]);
      case _SettingsView.hdrToneMapping:
        return page(groups: [_tvHdrToneMappingGroup()]);
      case _SettingsView.audioChannelLimit:
        return page(groups: [_tvAudioChannelLimitGroup()]);
    }
  }

  // Navigation ---------------------------------------------------------------

  void _tvOpen(_SettingsView view) {
    _tvReturnTo = view;
    // No host refocus here: the page is keyed, so its rows remount and the one
    // holding `autofocus` (the chosen option) takes the D-pad.
    // ignore: invalid_use_of_protected_member
    setState(() => _currentView = view);
  }

  void _tvBack() {
    // Opened on the speeds: there is no list to go back to.
    if (widget.startOnSpeed && _tvReturnTo == null) {
      OverlaySheetController.of(context).close();
      return;
    }
    // ignore: invalid_use_of_protected_member
    setState(() => _currentView = _SettingsView.menu);
    // The HDR rows live on the menu only, so this is the moment a stale answer
    // becomes visible again.
    _refreshLinuxHdrSupport();
  }

  // Rows ---------------------------------------------------------------------

  KTvSettingRow _tvNav(_SettingsView view, String label, String value, {bool stacked = false}) => KTvSettingRow(
    label: label,
    value: value,
    stacked: stacked,
    chevron: true,
    autofocus: _tvReturnTo == view,
    onSelect: () => _tvOpen(view),
  );

  /// A list of options, the chosen one checked and holding focus (the first
  /// when none is).
  List<Widget> _tvChoices<T>(
    List<T> options, {
    required bool Function(T option) isSelected,
    required String Function(T option) label,
    required void Function(T option) onSelect,
    String? Function(T option)? value,
    bool Function(T option)? enabled,
  }) {
    var focus = options.indexWhere(isSelected);
    if (focus < 0) focus = 0;
    return [
      for (var i = 0; i < options.length; i++)
        KTvSettingRow(
          label: label(options[i]),
          value: value?.call(options[i]),
          selected: isSelected(options[i]),
          enabled: enabled?.call(options[i]) ?? true,
          autofocus: i == focus,
          onSelect: () => onSelect(options[i]),
        ),
    ];
  }

  // Menu ---------------------------------------------------------------------

  List<KTvSettingsGroup> _tvMenuGroups() {
    final sleepTimer = SleepTimerService();
    final isDesktop = PlatformDetector.isDesktop(context);
    final shader = _state.shaderService;

    return [
      KTvSettingsGroup(
        children: [
          // Hidden for live TV and when the user cannot control playback.
          if (_state.canControl && !_state.isLive)
            StreamBuilder<double>(
              stream: widget.player.streams.rate,
              initialData: widget.player.state.rate,
              builder: (context, snapshot) => _tvNav(
                _SettingsView.speed,
                t.videoSettings.playbackSpeed,
                formatPlaybackRate(_displayedRate(snapshot.data ?? 1.0), normalAtOne: true),
              ),
            ),
          if (_state.onVideoZoomChanged != null || _state.onResetVideoZoom != null)
            _tvNav(_SettingsView.zoom, t.videoSettings.zoom, _formatZoomScale(_zoomScale)),
          if (_hasVersionQuality)
            _tvNav(_SettingsView.versionQuality, _versionQualityTitle(), _versionQualityValueText(), stacked: true),
          ListenableBuilder(
            listenable: sleepTimer,
            builder: (context, _) =>
                _tvNav(_SettingsView.sleep, t.videoSettings.sleepTimer, _formatSleepTimer(sleepTimer)),
          ),
        ],
      ),
      KTvSettingsGroup(
        children: [
          KTvSettingRow(
            label: t.videoSettings.audioSync,
            value: formatSyncOffset(_audioSyncOffset.toDouble()),
            chevron: true,
            onSelect: () => _openSyncBar(isSubtitle: false),
          ),
          KTvSettingRow(
            label: t.videoSettings.subtitleSync,
            value: formatSyncOffset(_subtitleSyncOffset.toDouble()),
            chevron: true,
            onSelect: () => _openSyncBar(isSubtitle: true),
          ),
          _tvNav(
            _SettingsView.audioChannelLimit,
            t.settings.audioChannelLimit,
            audioChannelLimitLabel(_displayedAudioChannelLimit),
          ),
          if (isDesktop)
            StreamBuilder<AudioDevice>(
              stream: widget.player.streams.audioDevice,
              initialData: widget.player.state.audioDevice,
              builder: (context, snapshot) {
                final device = snapshot.data ?? widget.player.state.audioDevice;
                return _tvNav(
                  _SettingsView.audioDevice,
                  t.videoSettings.audioOutput,
                  device.description.isEmpty ? device.name : device.description,
                );
              },
            ),
          _SettingsToggleItem(
            pref: SettingsService.audioNormalization,
            icon: Symbols.graphic_eq_rounded,
            title: t.videoSettings.audioNormalization,
            onAfterWrite: widget.player.setAudioNormalization,
          ),
        ],
      ),
      KTvSettingsGroup(
        children: [
          if (_supportsHdrControl)
            _SettingsToggleItem(
              pref: SettingsService.enableHDR,
              icon: Symbols.hdr_strong_rounded,
              title: t.videoSettings.hdr,
              onAfterWrite: _setHdrEnabled,
            ),
          if (_supportsHdrControl && PlayerNative.usesLinuxVideoPlane)
            _tvNav(
              _SettingsView.hdrToneMapping,
              t.videoSettings.hdrToneMapping,
              _formatHdrToneMapping(_hdrToneMapping),
            ),
          if (shader != null && shader.isSupported)
            _tvNav(_SettingsView.shader, t.shaders.title, _shaderPresetTitle(shader.currentPreset)),
          if (_state.onToggleAmbientLighting != null)
            KTvSettingRow(
              label: t.videoControls.ambientLighting,
              toggle: _state.isAmbientLightingEnabled,
              onSelect: () {
                _state.onToggleAmbientLighting?.call();
                OverlaySheetController.of(context).close();
              },
            ),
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
        ],
      ),
      KTvSettingsGroup(
        children: [
          if (_fileInfoClient() case final client?)
            KTvSettingRow(
              label: t.mediaMenu.fileInfo,
              chevron: true,
              onSelect: () => unawaited(
                OverlaySheetController.of(context).push<void>(
                  builder: (_) => _FileInfoPage(client: client, item: _state.metadata!),
                ),
              ),
            ),
          if (context.watch<WatchTogetherProvider?>() case final watchTogether? when watchTogether.isInSession)
            KTvSettingRow(
              label: t.watchTogether.title,
              value: t.watchTogether.participantCount(n: watchTogether.participantCount),
              chevron: true,
              onSelect: () => unawaited(
                OverlaySheetController.of(context).push<void>(builder: (_) => const WatchSessionSheet(nested: true)),
              ),
            ),
        ],
      ),
      // Debug builds only, like the sheet's own developer rows.
      KTvSettingsGroup(
        children: [
          if (_showDebugDvConversionMode)
            _tvNav(_SettingsView.dvConversion, t.settings.dvConversionMode, _formatDvConversionMode(_dvConversionMode)),
          if (kDebugMode && Platform.isAndroid && widget.player.playerType == 'exoplayer')
            KTvSettingRow(
              label: 'Trigger MPV Fallback',
              onSelect: () {
                const MethodChannel('com.plezy/exo_player').invokeMethod('triggerFallback');
                OverlaySheetController.of(context).close();
              },
            ),
          if (kDebugMode)
            for (final status in const [403, 500, 404, 503])
              KTvSettingRow(
                label: 'Simulate HTTP $status from server',
                onSelect: () {
                  final player = widget.player;
                  OverlaySheetController.of(context).close();
                  if (player is PlayerBase) player.debugSimulateServerHttpError(status);
                },
              ),
        ],
      ),
    ];
  }

  // Pages --------------------------------------------------------------------

  KTvSettingsGroup _tvSpeedGroup() {
    // Rebuilt on the player's rate, like the sheet's speed list.
    return KTvSettingsGroup(
      children: [
        StreamBuilder<double>(
          stream: widget.player.streams.rate,
          initialData: widget.player.state.rate,
          builder: (context, snapshot) {
            final current = _displayedRate(snapshot.data ?? 1.0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _tvSeparated(
                _tvChoices<double>(
                  _VideoSettingsSheetState._speeds,
                  isSelected: (speed) => (current - speed).abs() < 0.01,
                  label: (speed) => formatPlaybackRate(speed, normalAtOne: true),
                  onSelect: _selectSpeed,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  /// A list built inside one child of a group (a stream builder) still wants
  /// the hairlines between its rows.
  List<Widget> _tvSeparated(List<Widget> rows) => [
    for (var i = 0; i < rows.length; i++) ...[
      if (i > 0) const SizedBox(height: 1, child: ColoredBox(color: KTvList.separator)),
      rows[i],
    ],
  ];

  KTvSettingsGroup _tvZoomGroup() {
    bool isCurrent(double scale) => (_zoomScale - scale).abs() < 0.005;
    return KTvSettingsGroup(
      children: [
        KTvSettingRow(label: t.common.reset, onSelect: _resetZoomScale),
        ..._tvChoices<double>(
          _VideoSettingsSheetState._zoomPresets,
          isSelected: isCurrent,
          label: _formatZoomScale,
          onSelect: _setZoomScale,
        ),
      ],
    );
  }

  List<KTvSettingsGroup> _tvVersionQualityGroups() {
    final versions = _state.availableVersions;
    final showVersions = versions.length > 1;
    final showQuality = _state.serverSupportsTranscoding;
    final bitrate = _selectedSourceBitrateKbps();
    int? sourceSize;
    final index = _state.selectedMediaIndex;
    if (index >= 0 && index < versions.length) {
      var total = 0;
      var known = versions[index].parts.isNotEmpty;
      for (final part in versions[index].parts) {
        final size = part.sizeBytes;
        if (size == null || size <= 0) {
          known = false;
          break;
        }
        total += size;
      }
      if (known && total > 0) sourceSize = total;
    }

    final versionGroup = KTvSettingsGroup(
      title: showQuality ? t.videoControls.versionColumnHeader : null,
      children: _tvChoices<int>(
        [for (var i = 0; i < versions.length; i++) i],
        isSelected: (i) => i == _state.selectedMediaIndex,
        label: (i) => versions[i].displayLabel,
        onSelect: (i) {
          OverlaySheetController.of(context).close();
          _state.onSwitchVersion?.call(i);
        },
      ),
    );
    final qualityGroup = KTvSettingsGroup(
      title: showVersions ? t.videoControls.qualityColumnHeader : null,
      children: _tvChoices<TranscodeQualityPreset>(
        TranscodeQualityPreset.displayOrder,
        isSelected: (preset) => preset == _state.selectedQualityPreset,
        label: (preset) => qualityPresetLabel(preset, sourceBitrateKbps: bitrate),
        value: (preset) => qualityPresetSizeEstimate(
          preset: preset,
          sourceBitrateKbps: bitrate,
          sourceDurationMs: _state.sourceDurationMs,
          sourceSizeBytes: sourceSize,
        ),
        enabled: (preset) => preset.isOriginal || showQuality,
        onSelect: (preset) {
          OverlaySheetController.of(context).close();
          _state.onSwitchQualityPreset?.call(preset);
        },
      ),
    );
    if (showVersions && showQuality) return [versionGroup, qualityGroup];
    return [showVersions ? versionGroup : qualityGroup];
  }

  Widget _tvSleep() {
    final sleepTimer = SleepTimerService();
    final defaultDuration = SettingsService.instanceOrNull?.read(SettingsService.sleepTimerDuration);
    final durations = [5, 10, 15, 30, 45, 60, 90, 120];
    if (defaultDuration != null && !durations.contains(defaultDuration)) {
      durations
        ..add(defaultDuration)
        ..sort();
    }

    return ListenableBuilder(
      listenable: sleepTimer,
      builder: (context, _) {
        final remaining = sleepTimer.remainingTime;
        final active = sleepTimer.isActive && (remaining != null || sleepTimer.isEndOfVideoMode);
        final endOfVideo = sleepTimer.isEndOfVideoMode;
        // The running duration timer (end-of-video mode lights its own row).
        final activeMinutes = sleepTimer.isActive && !endOfVideo ? sleepTimer.originalDuration?.inMinutes : null;
        final anyChosen =
            endOfVideo && sleepTimer.isActive || activeMinutes != null && durations.contains(activeMinutes);

        void armed(String label) {
          OverlaySheetController.closeAdaptive(context);
          showSuccessSnackBar(context, t.messages.sleepTimerSet(label: label));
        }

        final endLabel = t.videoControls.sleepTimerEndOfVideo;
        return KTvSettingsPage(
          key: ValueKey(_currentView),
          title: _getTitle(),
          subtitle: !active
              ? null
              : remaining == null
              ? t.videoControls.playbackWillPauseAtEnd
              : t.videoControls.playbackWillPauseIn(duration: formatDurationWithSeconds(remaining)),
          onBack: _tvBack,
          groups: [
            if (active)
              KTvSettingsGroup(
                children: [
                  if (remaining != null)
                    KTvSettingRow(
                      label: t.videoControls.addTime(amount: '15', unit: ' min'),
                      autofocus: !anyChosen,
                      onSelect: () => sleepTimer.extendTimer(const Duration(minutes: 15)),
                    ),
                  KTvSettingRow(
                    label: t.common.cancel,
                    destructive: true,
                    autofocus: !anyChosen && remaining == null,
                    onSelect: () {
                      sleepTimer.cancelTimer();
                      OverlaySheetController.of(context).close();
                    },
                  ),
                ],
              ),
            KTvSettingsGroup(
              title: t.videoControls.sleepTimerStopAtHeader,
              children: [
                KTvSettingRow(
                  label: endLabel,
                  selected: endOfVideo && sleepTimer.isActive,
                  autofocus: !active && !anyChosen || endOfVideo && sleepTimer.isActive,
                  onSelect: () {
                    sleepTimer.armEndOfVideo();
                    armed(endLabel);
                  },
                ),
              ],
            ),
            KTvSettingsGroup(
              title: t.videoControls.sleepTimerDurationHeader,
              children: [
                for (final minutes in durations)
                  KTvSettingRow(
                    label: _tvMinutesLabel(minutes),
                    selected: minutes == activeMinutes,
                    autofocus: minutes == activeMinutes,
                    onSelect: () {
                      sleepTimer.startTimer(Duration(minutes: minutes));
                      armed(formatDurationTextual(minutes * 60 * 1000, abbreviated: false));
                    },
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// "45 min", "1 h", "1 h 30 min": the sheet's own label has no space between
  /// the number and its unit, which reads badly at TV size.
  String _tvMinutesLabel(int minutes) => formatRuntime(Duration(minutes: minutes));

  Widget _tvAudioDevices() {
    return StreamBuilder<List<AudioDevice>>(
      stream: widget.player.streams.audioDevices,
      initialData: widget.player.state.audioDevices,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? const <AudioDevice>[];
        return StreamBuilder<AudioDevice>(
          stream: widget.player.streams.audioDevice,
          initialData: widget.player.state.audioDevice,
          builder: (context, selectedSnapshot) {
            final current = selectedSnapshot.data ?? widget.player.state.audioDevice;
            String labelOf(AudioDevice d) => d.description.isEmpty ? d.name : d.description;
            List<Widget> rows(List<AudioDevice> list) => _tvChoices<AudioDevice>(
              list,
              isSelected: (d) => d.name == current.name,
              label: labelOf,
              onSelect: _setAudioDevice,
            );

            final groups = <KTvSettingsGroup>[];
            if (devices.isEmpty) {
              // The list arrives asynchronously: an empty one is the first frame.
              groups.add(
                KTvSettingsGroup(
                  children: [
                    KTvSettingRow(label: t.videoControls.noAudioDevicesAvailable, enabled: false, autofocus: true),
                  ],
                ),
              );
            } else {
              // The same device across several backends is grouped by backend.
              final counts = <String, int>{};
              for (final d in devices) {
                counts[labelOf(d)] = (counts[labelOf(d)] ?? 0) + 1;
              }
              if (!counts.values.any((c) => c > 1)) {
                groups.add(KTvSettingsGroup(children: rows(devices)));
              } else {
                final ungrouped = <AudioDevice>[];
                final byBackend = <String, List<AudioDevice>>{};
                for (final d in devices) {
                  if (!d.name.contains('/')) {
                    ungrouped.add(d);
                  } else {
                    (byBackend[_VideoSettingsSheetState._audioBackend(d.name)] ??= []).add(d);
                  }
                }
                if (ungrouped.isNotEmpty) groups.add(KTvSettingsGroup(children: rows(ungrouped)));
                for (final entry in byBackend.entries) {
                  groups.add(
                    KTvSettingsGroup(
                      title: _VideoSettingsSheetState._formatBackend(entry.key),
                      children: rows(entry.value),
                    ),
                  );
                }
              }
            }
            return KTvSettingsPage(key: ValueKey(_currentView), title: _getTitle(), onBack: _tvBack, groups: groups);
          },
        );
      },
    );
  }

  Widget _tvShaders() {
    final service = _state.shaderService;
    if (service == null) return const SizedBox.shrink();
    return Consumer<ShaderProvider>(
      builder: (context, shaderProvider, _) {
        final current = service.currentPreset;
        final presets = shaderProvider.allPresets;
        return KTvSettingsPage(
          key: ValueKey(_currentView),
          title: _getTitle(),
          onBack: _tvBack,
          groups: [
            KTvSettingsGroup(
              children: _tvChoices<ShaderPreset>(
                presets,
                isSelected: (preset) => preset.id == current.id,
                label: _shaderPresetTitle,
                onSelect: (preset) => unawaited(_selectShader(shaderProvider, preset)),
              ),
            ),
            KTvSettingsGroup(
              children: [
                KTvSettingRow(label: t.shaders.importShader, onSelect: () => _importCustomShader(shaderProvider)),
              ],
            ),
          ],
        );
      },
    );
  }

  KTvSettingsGroup _tvDvConversionGroup() => KTvSettingsGroup(
    children: _tvChoices<String>(
      const ['auto', 'disabled', 'dv81', 'hevc_strip'],
      isSelected: (mode) => _dvConversionMode == mode,
      label: _formatDvConversionMode,
      onSelect: _setDebugDvConversionMode,
    ),
  );

  KTvSettingsGroup _tvHdrToneMappingGroup() => KTvSettingsGroup(
    children: _tvChoices<HdrToneMapping>(
      HdrToneMapping.values,
      isSelected: (mode) => _hdrToneMapping == mode,
      label: _formatHdrToneMapping,
      onSelect: _setHdrToneMapping,
    ),
  );

  KTvSettingsGroup _tvAudioChannelLimitGroup() => KTvSettingsGroup(
    children: _tvChoices<AudioChannelLimit>(
      AudioChannelLimit.available(exoPlayer: _isExoPlayer),
      isSelected: (limit) => _displayedAudioChannelLimit == limit,
      label: audioChannelLimitLabel,
      onSelect: _setAudioChannelLimit,
    ),
  );
}
