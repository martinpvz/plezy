/// What the player surface asks of whichever chrome is mounted (the Plezy
/// desktop/TV controls or the Kinora TV OSD): hand focus in, drop a pending
/// seek burst, and close the secondary layer (content strip, side panel).
abstract interface class PlayerChromeHost {
  /// Drop a coalesced timeline burst that will never be committed.
  void abandonPendingSeek();

  /// Move focus to the play/pause control.
  void requestPlayPauseFocus();

  /// Hide the content strip / side panel without restoring focus.
  void hideContentStrip();

  /// Back key: close the content strip / side panel and restore focus.
  void dismissContentStrip();
}
