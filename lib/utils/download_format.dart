import 'package:intl/intl.dart';

import '../i18n/strings.g.dart';

/// Sizes for the Downloads page, with the locale's decimal mark: "14,2 GB",
/// "1,87 GB", "187 MB". Below 10 GB two decimals, from 10 GB one.
String formatDownloadBytes(int bytes) {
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

/// "1 h 51 min" / "42 min": a runtime in the form the rest of the app uses.
String formatDownloadRuntime(Duration duration) {
  final minutes = duration.inMinutes < 1 ? 1 : duration.inMinutes;
  if (minutes < 60) return t.tvHome.minutes(minutes: minutes);
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} h' : t.tvHome.hoursMinutes(hours: minutes ~/ 60, minutes: rest);
}

/// "Quedan 4 min": [timeLeft] is already stabilised (whole minutes).
String formatDownloadTimeLeft(Duration timeLeft) => t.tvHome.timeLeft(time: formatDownloadRuntime(timeLeft));
