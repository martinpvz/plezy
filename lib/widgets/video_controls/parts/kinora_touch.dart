part of '../video_controls.dart';

extension _PlexVideoControlsKinoraTouchMethods on _PlexVideoControlsState {
  /// The Kinora touch chrome. On a phone or tablet it is the touch player; on
  /// the Kinora desktop app ([desktop]) the same chrome sized for a big
  /// window, with the mouse affordances and the player volume.
  Widget _buildKinoraTouchChrome({required bool desktop}) {
    return Builder(
      builder: (context) {
        final playbackState = context.watch<PlaybackStateProvider>();
        final canShowQueue = playbackState.isQueueActive && widget.canNavigateMediaItems;
        return MobileVideoControls(
          key: desktop ? _kinoraDesktopKey : null,
          desktop: desktop,
          volumeController: widget.volumeController,
          player: widget.player,
          metadata: widget.metadata,
          chapters: _chapters,
          chaptersLoaded: _chaptersLoaded,
          showChapterMarkersOnTimeline: _showChapterMarkersOnTimeline,
          seekTimeSmall: _seekTimeSmall,
          trackControlsState: _buildTrackControlsState(playbackState: playbackState, onToggleAlwaysOnTop: null),
          onSeekBackward: () => unawaited(_seekByTime(forward: false)),
          onSeekForward: () => unawaited(_seekByTime(forward: true)),
          onSeek: _throttledSeek,
          onSeekEnd: _finalizeSeek,
          onScrubStart: _holdTimelineScrub,
          onScrubEnd: _releaseTimelineScrub,
          onSeekRequested: widget.onSeekRequested,
          onSeekCompleted: widget.onSeekCompleted,
          onPlayPause: () => unawaited(_playOrPause()),
          onCancelAutoHide: widget.chromeController.cancelAutoHide,
          onStartAutoHide: _startHideTimer,
          onBack: widget.onBack,
          onNext: _abandoningBurst(widget.onNext),
          onPrevious: _abandoningBurst(widget.onPrevious),
          canControl: widget.canControl,
          hasFirstFrame: widget.hasFirstFrame,
          thumbnailDataBuilder: widget.thumbnailDataBuilder,
          isLive: widget.isLive,
          liveChannelName: widget.liveChannelName,
          captureBuffer: widget.captureBuffer,
          isAtLiveEdge: widget.isAtLiveEdge,
          liveEpochForPosition: widget.liveEpochForPosition,
          onLiveSeek: _liveSeekAbandoningBurst(widget.onLiveSeek),
          serverId: widget.metadata.serverId,
          showQueueTab: canShowQueue,
          onQueueItemSelected: canShowQueue ? _onQueueItemSelected : null,
          chromeController: widget.chromeController,
          onStripVisibilityChanged: (visible) {
            if (visible) {
              widget.chromeController.setContentStripVisible(true);
            } else {
              widget.chromeController.setContentStripVisible(false);
            }
          },
          isInEdgeAdjustmentZone: _isGlobalPositionInEdgeAdjustmentZone,
        );
      },
    );
  }
}
