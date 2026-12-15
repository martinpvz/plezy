/// The one clock the Live TV page reads, so a test (or a render) can pin it.
///
/// Production never sets [debugLiveClockOverride]: [kLiveNow] is then the wall
/// clock.
DateTime Function()? debugLiveClockOverride;

/// The current time for the Live TV page.
DateTime kLiveNow() => (debugLiveClockOverride ?? DateTime.now)();
