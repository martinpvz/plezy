import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/services/pip_service.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';

void main() {
  // These cover Plezy's prompt; the Kinora look has its own tests.
  setUp(() => debugKinoraPhoneLayoutOverride = false);
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  Future<({ValueNotifier<int> countdown, List<int> inputs})> pump(WidgetTester tester, {int countdown = 5}) async {
    PipService().isPipActive.value = false;
    final notifier = ValueNotifier<int>(countdown);
    final chrome = PlayerChromeController();
    final cancel = FocusNode();
    final confirm = FocusNode();
    addTearDown(notifier.dispose);
    addTearDown(chrome.dispose);
    addTearDown(cancel.dispose);
    addTearDown(confirm.dispose);
    final inputs = <int>[];
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PlaybackStateProvider(),
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                VideoPlayerPlayNextOverlay(
                  visible: true,
                  nextEpisode: testMediaItem(
                    id: 'e2',
                    backend: MediaBackend.plex,
                    kind: MediaKind.episode,
                    title: 'E2',
                  ),
                  autoPlayCountdown: notifier,
                  cancelFocusNode: cancel,
                  confirmFocusNode: confirm,
                  chromeController: chrome,
                  onCancel: () {},
                  onPlayNext: () {},
                  // Mirrors the screen: stopping the countdown flips it to the plain button.
                  onInput: () {
                    inputs.add(notifier.value);
                    notifier.value = -1;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return (countdown: notifier, inputs: inputs);
  }

  testWidgets('a key press during the countdown stops it', (tester) async {
    final r = await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(r.inputs, [5]);
    expect(r.countdown.value, -1);
  });

  testWidgets('a tap anywhere during the countdown stops it', (tester) async {
    final r = await pump(tester);
    await tester.tapAt(const Offset(5, 5));
    expect(r.inputs, [5]);
  });

  testWidgets('a pointer move during the countdown stops it', (tester) async {
    final r = await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(20, 20));
    expect(r.inputs, [5]);
  });

  testWidgets('input is ignored when no countdown runs', (tester) async {
    final r = await pump(tester, countdown: -1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.tapAt(const Offset(5, 5));
    expect(r.inputs, isEmpty);
  });
}
