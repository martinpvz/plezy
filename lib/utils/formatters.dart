import 'package:duration/duration.dart';
import 'package:duration/locale.dart';
import 'package:intl/intl.dart';
import '../i18n/app_locale_utils.dart';
import '../i18n/strings.g.dart';

/// Formats a number with a minimum number of digits using leading zeros.
///
/// Example: `padNumber(5, 3)` returns "005"
String padNumber(int number, int width) {
  return number.toString().padLeft(width, '0');
}

class ByteFormatter {
  ByteFormatter._();

  static const int _kb = 1024;
  static const int _mb = _kb * 1024;

  /// Format bytes to the one size format of the app, see [formatFileSize].
  static String formatBytes(int bytes) => formatFileSize(bytes);

  /// Format speed in bytes per second to human-readable string
  static String formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond < _kb) {
      return '${bytesPerSecond.toStringAsFixed(0)} B/s';
    }
    if (bytesPerSecond < _mb) {
      return '${(bytesPerSecond / _kb).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / _mb).toStringAsFixed(1)} MB/s';
  }

  /// Format bitrate in kbps to human-readable string
  static String formatBitrate(int kbps) {
    if (kbps < 1000) return '$kbps kbps';
    return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
  }
}

/// A size with the locale's decimal mark: "14,2 GB", "1,87 GB", "187 MB". Below 10 GB two decimals, from 10 GB
/// one. The one size format of the app (Downloads, file info, quality labels).
String formatFileSize(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  String number(double value, int decimals) {
    try {
      return NumberFormat.decimalPatternDigits(
        locale: LocaleSettings.currentLocale.languageTag,
        decimalDigits: decimals,
      ).format(value);
    } on ArgumentError {
      return value.toStringAsFixed(decimals);
    }
  }

  if (bytes >= gb) {
    final value = bytes / gb;
    return '${number(value, value < 10 ? 2 : 1)} GB';
  }
  if (bytes >= mb) return '${number(bytes / mb, 0)} MB';
  if (bytes >= kb) return '${number(bytes / kb, 0)} KB';
  return '$bytes B';
}

/// "1 h 51 min" / "2 h" / "42 min": a runtime in the one form the app writes it, with the strings the TV already
/// had. Under a minute counts as 1 min.
String formatRuntime(Duration duration) {
  final minutes = duration.inMinutes < 1 ? 1 : duration.inMinutes;
  if (minutes < 60) return t.tvHome.minutes(minutes: minutes);
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} h' : t.tvHome.hoursMinutes(hours: minutes ~/ 60, minutes: rest);
}

/// "Quedan 1 h 20 min" / "1 h 20 min left": [timeLeft] in whole minutes.
///
/// Only Spanish and English have the "left" pattern with a full runtime; the other locales keep their translated
/// "N min left" with the total in minutes.
String formatTimeLeft(Duration timeLeft) {
  if (_hasRuntimeStrings) {
    final minutes = timeLeft.inMinutes;
    final time = formatRuntime(timeLeft);
    // "Queda 1 min", "Queda 1 h": the Spanish verb follows the number.
    return minutes <= 1 || minutes == 60 ? t.tvHome.timeLeftOne(time: time) : t.tvHome.timeLeft(time: time);
  }
  return t.discover.minutesLeft(minutes: timeLeft.inMinutes < 1 ? 1 : timeLeft.inMinutes);
}

/// Only these locales have the `tvHome` unit strings; the others keep the duration package's units.
bool get _hasRuntimeStrings =>
    LocaleSettings.currentLocale == AppLocale.es || LocaleSettings.currentLocale == AppLocale.en;

/// Formats a duration in human-readable textual format ("2 h 6 min", "1 h", "42 min"; "1 hour, 23 minutes" when
/// not [abbreviated]). Spanish and English use [formatRuntime]; other locales use the duration package's units.
/// Shows hours and minutes only (no seconds, except under a minute).
///
/// Used for: media cards, media details, playlists, list headers.
String formatDurationTextual(int milliseconds, {bool abbreviated = true}) {
  final duration = Duration(milliseconds: milliseconds);
  if (abbreviated && _hasRuntimeStrings && duration.inMinutes >= 1) return formatRuntime(duration);

  final durationLocale = _getDurationLocale();
  return prettyDuration(
    duration,
    abbreviated: abbreviated,
    locale: durationLocale,
    delimiter: abbreviated ? ' ' : ', ',
    spacer: '',
    tersity: duration.inMinutes == 0 ? DurationTersity.second : DurationTersity.minute,
  );
}

/// Formats a duration in human-readable textual format with seconds (e.g., "1h 23m 45s").
/// Uses localized unit names based on the current app locale.
/// Shows hours, minutes, and seconds.
///
/// Used for: sleep timer countdown.
String formatDurationWithSeconds(Duration duration) {
  final durationLocale = _getDurationLocale();

  return prettyDuration(
    duration,
    abbreviated: true,
    locale: durationLocale,
    delimiter: ' ',
    spacer: '',
    tersity: DurationTersity.second,
  );
}

/// Formats a duration in timestamp format (e.g., "1:23:45" or "23:45").
/// This format is not localized as it follows universal digital clock conventions.
/// Shows H:MM:SS or M:SS depending on duration.
///
/// Used for: video controls, chapters, episode durations.
String formatDurationTimestamp(Duration duration) {
  final isNegative = duration.isNegative;
  final absoluteDuration = duration.abs();

  final hours = absoluteDuration.inHours;
  final minutes = absoluteDuration.inMinutes.remainder(60);
  final seconds = absoluteDuration.inSeconds.remainder(60);

  final result = hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}'
      : '$minutes:${seconds.toString().padLeft(2, '0')}';

  return isNegative ? '-$result' : result;
}

/// A sync offset as every screen shows it: "0 ms" at zero, "+50 ms", "−50 ms" (a real minus) and "+12,5 s" from
/// 10 s on, with the locale's decimal mark.
///
/// Used for: audio sync sheet, sync offset controls.
String formatSyncOffset(double offsetMs) {
  final absMs = offsetMs.abs().round();
  final durationLocale = _getDurationLocale();
  if (absMs == 0) return '0 ${durationLocale.millisecond(1, true)}';
  final sign = offsetMs > 0 ? '+' : '\u2212';
  if (absMs >= 10_000) {
    String seconds;
    try {
      seconds = NumberFormat.decimalPatternDigits(
        locale: LocaleSettings.currentLocale.languageTag,
        decimalDigits: 1,
      ).format(offsetMs.abs() / 1000);
    } on ArgumentError {
      seconds = (offsetMs.abs() / 1000).toStringAsFixed(1);
    }
    return '$sign$seconds ${durationLocale.second(1, true)}';
  }
  return '$sign$absMs ${durationLocale.millisecond(1, true)}';
}

/// Gets the duration package locale based on the current app locale.
/// Falls back to English if the locale is not supported by the duration package.
DurationLocale _getDurationLocale() {
  final appLocale = LocaleSettings.currentLocale;

  // Map supported locales to duration package locales
  // The duration package supports many languages, but we'll focus on the ones
  // that our app supports: en, de, it, nl, sv, zh
  try {
    return DurationLocale.fromLanguageCode(appLocale.durationLocaleName) ?? const EnglishDurationLocale();
  } catch (e) {
    return const EnglishDurationLocale();
  }
}

/// Formats a [DateTime] as a clock time string, respecting the system 24-hour preference.
/// Uses `DateFormat.Hm` for 24-hour format and `DateFormat.jm` for 12-hour format.
String formatClockTime(DateTime time, {required bool is24Hour}) {
  final locale = LocaleSettings.currentLocale.intlLocaleName;
  final formatter = is24Hour ? DateFormat.Hm(locale) : DateFormat.jm(locale);
  return formatter.format(time);
}

/// Formats a date as Today/Tomorrow or a localized abbreviated weekday.
String formatRelativeDayLabel(DateTime date, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  // Whole calendar days, counted in UTC: local midnights are 23 or 25 hours
  // apart across a DST change, which inDays would truncate.
  final today = DateTime.utc(reference.year, reference.month, reference.day);
  final targetDay = DateTime.utc(date.year, date.month, date.day);
  final diff = targetDay.difference(today).inDays;
  return switch (diff) {
    0 => t.liveTv.today,
    1 => t.liveTv.tomorrow,
    _ => DateFormat.E(LocaleSettings.currentLocale.intlLocaleName).format(date),
  };
}

String toBulletedString(List<String> parts) {
  return parts.join(' · ');
}

/// "S1 E2" in English, "T1 E2" in Spanish: the one written form of a season
/// and episode number wherever the user reads it.
String seasonEpisodeCode(int season, int episode) =>
    t.tvDetail.episodeShort(season: season.toString(), episode: episode.toString());

String? formatSeasonEpisodeLabel(int? season, int? episode) {
  if (season == null || episode == null) return null;
  return seasonEpisodeCode(season, episode);
}

/// [value] with exactly [digits] decimals and the locale's decimal mark ("7,8" in Spanish): the one way a score is
/// written, so the chips and the meta line agree.
String formatDecimal(double value, int digits) {
  try {
    return NumberFormat.decimalPatternDigits(
      locale: LocaleSettings.currentLocale.languageTag,
      decimalDigits: digits,
    ).format(value);
  } on ArgumentError {
    return value.toStringAsFixed(digits);
  }
}

String formatRating(double value) =>
    value == value.truncateToDouble() ? value.toInt().toString() : formatDecimal(value, 1);

final RegExp _trailingZeroPattern = RegExp(r'\.?0+$');

/// Format a playback rate for display (e.g. 1.25 → "1.25x", 2.0 → "2x").
/// When [normalAtOne] is true, 1.0 renders with the localized normal-speed
/// label for menus; the in-player pill passes false to keep a numeric indicator.
String formatPlaybackRate(double rate, {bool normalAtOne = false}) {
  if (normalAtOne && (rate - 1.0).abs() < 0.005) return t.videoSettings.normalSpeed;
  return '${rate.toStringAsFixed(2).replaceFirst(_trailingZeroPattern, '')}x';
}

/// Takes a date string in the format "YYYY-MM-DD" and returns a localized full date string
/// If there is any error, `dateString` is returned as is
String formatFullDate(String dateString) {
  try {
    final date = DateTime.parse(dateString);

    final formatter = DateFormat.yMMMMd(LocaleSettings.currentLocale.intlLocaleName);

    return formatter.format(date);
  } catch (e) {
    return dateString;
  }
}

/// Like [formatFullDate] but uses an abbreviated month name (`DateFormat.yMMMd`)
/// to keep the result compact for space-constrained, single-line layouts.
/// If there is any error, `dateString` is returned as is
String formatAbbreviatedDate(String dateString) {
  try {
    final date = DateTime.parse(dateString);

    final formatter = DateFormat.yMMMd(LocaleSettings.currentLocale.intlLocaleName);

    return formatter.format(date);
  } catch (e) {
    return dateString;
  }
}
