import '../../services/base_shared_preferences_service.dart';

/// When the updater last looked, and which version was put off.
class KUpdateStore {
  const KUpdateStore._();

  static const checkEvery = Duration(hours: 6);
  static const snoozeFor = Duration(hours: 24);

  static const _lastCheck = 'kinora_update_last_check';
  static const _snoozedCode = 'kinora_update_snoozed_code';
  static const _snoozedAt = 'kinora_update_snoozed_at';

  /// Whether [at] is within [span] before [now]. A time in the future (the
  /// clock moved) does not count.
  static bool _recent(int? at, DateTime now, Duration span) {
    if (at == null) return false;
    final elapsed = now.millisecondsSinceEpoch - at;
    return elapsed >= 0 && elapsed < span.inMilliseconds;
  }

  static Future<bool> checkDue(DateTime now) async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    return !_recent(prefs.getInt(_lastCheck), now, checkEvery);
  }

  static Future<void> markChecked(DateTime now) async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    await prefs.setInt(_lastCheck, now.millisecondsSinceEpoch);
  }

  static Future<void> forgetLastCheck() async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    await prefs.remove(_lastCheck);
  }

  static Future<void> snooze(int versionCode, DateTime now) async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    await prefs.setInt(_snoozedCode, versionCode);
    await prefs.setInt(_snoozedAt, now.millisecondsSinceEpoch);
  }

  static Future<bool> isSnoozed(int versionCode, DateTime now) async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    return prefs.getInt(_snoozedCode) == versionCode && _recent(prefs.getInt(_snoozedAt), now, snoozeFor);
  }
}
