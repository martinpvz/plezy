import 'dart:async';
import 'dart:io';

import '../utils/app_logger.dart';

/// Free bytes on the volume that holds [path], or null when it cannot be told.
///
/// POSIX only (Linux, macOS, Android): it reads `df -k`. iOS and Windows give
/// null, and the page then shows only the space the downloads use. There is no
/// native call behind this on purpose: it must never fail a page that has to
/// open offline.
Future<int?> freeBytesAt(
  String path, {
  Future<ProcessResult> Function(String executable, List<String> arguments)? run,
}) async {
  final runner = run ?? ((exe, args) => Process.run(exe, args));
  if (run == null && !(Platform.isLinux || Platform.isMacOS || Platform.isAndroid)) return null;
  try {
    final result = await runner('df', ['-k', path]).timeout(const Duration(seconds: 3));
    if (result.exitCode != 0) return null;
    return parseDfAvailableBytes(result.stdout.toString());
  } on Object catch (e) {
    appLogger.d('Free space unavailable: $e');
    return null;
  }
}

/// Available bytes from the output of `df -k <path>` (header plus one row; a
/// long device name that wrapped onto its own line is joined back).
int? parseDfAvailableBytes(String output) {
  final lines = output.split('\n').where((l) => l.trim().isNotEmpty).toList();
  if (lines.length < 2) return null;
  final header = lines.first.trim().split(RegExp(r'\s+'));
  final column = header.indexWhere((h) => h.toLowerCase().startsWith('avail'));
  if (column < 0) return null;
  // The row is the last line; a wrapped device name leaves the numbers on it.
  var row = lines.last.trim().split(RegExp(r'\s+'));
  if (lines.length > 2 && row.length < header.length - 1) {
    row = [...lines[lines.length - 2].trim().split(RegExp(r'\s+')), ...row];
  }
  if (column >= row.length) return null;
  final kb = int.tryParse(row[column]);
  return kb == null ? null : kb * 1024;
}
