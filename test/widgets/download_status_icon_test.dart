import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/download_status_icon.dart';

Future<Color?> _colorOf(WidgetTester tester, DownloadStatus status) async {
  await tester.pumpWidget(MaterialApp(home: DownloadStatusIcon(status: status)));
  return tester.widget<AppIcon>(find.byType(AppIcon)).color;
}

void main() {
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('Kinora draws every state in white or grey', (tester) async {
    debugKinoraPhoneLayoutOverride = true;
    final coloured = {Colors.orange, Colors.blue, Colors.green, Colors.red, Colors.teal, Colors.amber};
    for (final s in DownloadStatus.values) {
      if (s == DownloadStatus.downloading) continue; // no progress: a static icon
      await tester.pumpWidget(const SizedBox());
      final c = await _colorOf(tester, s);
      expect(coloured.contains(c), isFalse, reason: '$s');
    }
    final done = await _colorOf(tester, DownloadStatus.completed);
    final queued = await _colorOf(tester, DownloadStatus.queued);
    expect(done, isNot(queued));
  });

  testWidgets("Plezy's layout keeps its status colours", (tester) async {
    debugKinoraPhoneLayoutOverride = false;
    expect(await _colorOf(tester, DownloadStatus.completed), Colors.green);
    await tester.pumpWidget(const SizedBox());
    expect(await _colorOf(tester, DownloadStatus.failed), Colors.red);
  });
}
