import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../services/device_adjustment_service.dart';
import '../../services/video_volume_controller.dart';
import 'player_glass.dart';
import 'player_metrics.dart';

/// Glass volume capsule of the touch player (speaker + white 5 px bar).
///
/// Drives the device media volume — the same channel the right-edge swipe
/// uses — so it works for every backend. Reads the level each time the chrome
/// mounts; renders nothing when the platform cannot report it.
///
/// With a [volumeController] (desktop) it drives the player's own volume
/// instead: a drag previews, a release or a click commits, the speaker mutes.
class PlayerVolumeCapsule extends StatefulWidget {
  const PlayerVolumeCapsule({
    super.key,
    this.service,
    this.volumeController,
    this.metrics = KPlayerMetrics.phone,
    this.onInteractionStart,
    this.onInteractionEnd,
  });

  final DeviceAdjustmentService? service;

  /// Drives the player volume (0 to 100 on the bar) instead of the device's.
  final VideoVolumeController? volumeController;
  final KPlayerMetrics metrics;
  final VoidCallback? onInteractionStart;
  final VoidCallback? onInteractionEnd;

  @override
  State<PlayerVolumeCapsule> createState() => _PlayerVolumeCapsuleState();
}

class _PlayerVolumeCapsuleState extends State<PlayerVolumeCapsule> {
  double get _barWidth => widget.metrics.volumeBar;
  double? _value;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _trailingWrite;

  DeviceAdjustmentService get _service => widget.service ?? DeviceAdjustmentService.instance;

  @override
  void initState() {
    super.initState();
    if (widget.volumeController == null) unawaited(_load());
  }

  Future<void> _load() async {
    final v = await _service.getMediaVolume();
    if (!mounted || v == null) return;
    setState(() => _value = v);
  }

  @override
  void dispose() {
    _trailingWrite?.cancel();
    super.dispose();
  }

  /// Throttled to ~25 writes/s with a trailing write of the final value.
  void _write(double v) {
    final now = DateTime.now();
    _trailingWrite?.cancel();
    if (now.difference(_lastWrite) > const Duration(milliseconds: 40)) {
      _lastWrite = now;
      unawaited(_service.setMediaVolume(v));
    } else {
      _trailingWrite = Timer(const Duration(milliseconds: 60), () => unawaited(_service.setMediaVolume(v)));
    }
  }

  /// [commit]: the pointer is done (release, click), so the value is stored.
  void _setFromDx(double dx, {bool commit = false}) {
    final v = (dx / _barWidth).clamp(0.0, 1.0);
    final controller = widget.volumeController;
    if (controller != null) {
      if (commit) {
        controller.commit(v * 100);
      } else {
        controller.preview(v * 100);
      }
      return;
    }
    setState(() => _value = v);
    _write(v);
  }

  /// Stores the level a drag ended on (the player controller previews while
  /// dragging); the device volume has nothing to commit.
  void _commitCurrent(double v) {
    final controller = widget.volumeController;
    if (controller != null) controller.commit(controller.value);
  }

  double _beforeMute = 0.5;

  void _toggleMute() {
    final controller = widget.volumeController;
    if (controller != null) {
      controller.toggleMute();
      return;
    }
    final v = _value ?? 0;
    if (v > 0) _beforeMute = v;
    final next = v > 0 ? 0.0 : _beforeMute;
    setState(() => _value = next);
    unawaited(_service.setMediaVolume(next));
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.volumeController;
    if (controller == null) return _buildCapsule(_value);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildCapsule((controller.value / 100).clamp(0.0, 1.0)),
    );
  }

  Widget _buildCapsule(double? v) {
    if (v == null) return const SizedBox.shrink();
    final m = widget.metrics;
    final icon = v <= 0.001
        ? Symbols.volume_off_rounded
        : v < 0.5
        ? Symbols.volume_down_rounded
        : Symbols.volume_up_rounded;
    return PlayerGlassCapsule(
      height: m.capsuleHeight,
      padding: EdgeInsets.only(left: m.desktop ? 8 : 4, right: m.desktop ? 18 : 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerIconButton(
            icon: icon,
            size: m.volumeButton,
            iconSize: 20,
            tooltip: v > 0 ? t.videoControls.muteButton : t.videoControls.unmuteButton,
            onPressed: _toggleMute,
          ),
          SizedBox(width: m.desktop ? 8 : 4),
          Semantics(
            slider: true,
            label: t.videoControls.volumeSlider,
            value: '${(v * 100).round()}%',
            increasedValue: '${((v + 0.1).clamp(0.0, 1.0) * 100).round()}%',
            decreasedValue: '${((v - 0.1).clamp(0.0, 1.0) * 100).round()}%',
            onIncrease: () => _setFromDx((v + 0.1) * _barWidth, commit: true),
            onDecrease: () => _setFromDx((v - 0.1) * _barWidth, commit: true),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragStart: (d) {
                widget.onInteractionStart?.call();
                _setFromDx(d.localPosition.dx);
              },
              onHorizontalDragUpdate: (d) => _setFromDx(d.localPosition.dx),
              onHorizontalDragEnd: (_) {
                _commitCurrent(v);
                widget.onInteractionEnd?.call();
              },
              onHorizontalDragCancel: () => widget.onInteractionEnd?.call(),
              onTapUp: (d) => _setFromDx(d.localPosition.dx, commit: true),
              child: SizedBox(
                width: _barWidth,
                height: m.desktop ? 36 : 32,
                child: Center(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(3)),
                    child: SizedBox(
                      width: _barWidth,
                      height: 5,
                      child: ColoredBox(
                        color: const Color(0x4DFFFFFF),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: v,
                            heightFactor: 1,
                            child: const ColoredBox(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
