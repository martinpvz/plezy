// tv_home_follow.dart: Home covered while artwork loads, and the artwork handles it frees.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/home/tv_ambient_palette.dart';
import 'package:plezy/kinora/tv/home/tv_home_follow.dart';
import 'package:plezy/kinora/tv/tv_perf.dart';
import 'package:plezy/media/media_item.dart';

import '../../test_helpers/media_items.dart';

class _Art extends ImageProvider<_Art> {
  _Art(this.name, this.image, {this.gate});

  final String name;
  final ui.Image image;
  final Completer<void>? gate;

  @override
  Future<_Art> obtainKey(ImageConfiguration configuration) => SynchronousFuture<_Art>(this);

  @override
  ImageStreamCompleter loadImage(_Art key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter((gate?.future ?? Future<void>.value()).then((_) => ImageInfo(image: image.clone())));

  @override
  bool operator ==(Object other) => other is _Art && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

MediaItem _item(String id) => testMediaItem(id: id, artPath: '/art/$id', thumbPath: '/art/$id');

void main() {
  late ui.Image photo;
  late ValueNotifier<MediaItem?> follow;
  late ValueNotifier<bool> covered;
  late AnimationController visible;
  final gates = <String, Completer<void>>{};

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    }
    await tester.pump();
  }

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    KTvPerf.debugTightOverride = false;
    addTearDown(() => KTvPerf.debugTightOverride = null);
    photo = (await tester.runAsync(() => createTestImage(width: 96, height: 54, cache: false)))!;
    kTvFollowDebugBakes = 0;
    KTvAmbientPalette.debugReset();
    gates.clear();
    imageCache
      ..clear()
      ..clearLiveImages();
    kTvFollowDebugArtProvider = (path) => _Art(path, photo, gate: gates[path]);
    addTearDown(() => kTvFollowDebugArtProvider = null);
    follow = ValueNotifier<MediaItem?>(_item('a'));
    covered = ValueNotifier<bool>(false);
    visible = AnimationController(vsync: const TestVSync(), value: 1);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: covered,
            builder: (_, c, child) => TickerMode(enabled: !c, child: child!),
            child: Stack(
              children: [KTvFollowBackdrop(item: follow, visible: visible, clientFor: (_) => null)],
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(kTvFollowDebugBakes, 1);
  }

  testWidgets('a title opened before its backdrop loaded has it when Home comes back', (tester) async {
    await mount(tester);
    gates['/art/b'] = Completer<void>();
    follow.value = _item('b');
    await tester.pump();
    covered.value = true; // Select: the detail page covers Home
    await tester.pump();
    gates['/art/b']!.complete();
    await settle(tester);
    covered.value = false; // Back
    await settle(tester);
    follow.notifyListeners(); // the row takes focus again: same card
    await settle(tester);
    expect(kTvFollowDebugBakes, 2, reason: "Home still shows a's backdrop under b's title");
  });

  testWidgets('the followed artwork is released once it left the image cache', (tester) async {
    await mount(tester);
    await tester.pumpWidget(const SizedBox());
    imageCache
      ..clear()
      ..clearLiveImages();
    await settle(tester);
    expect(photo.debugGetOpenHandleStackTraces()!.length, 1, reason: 'only the handle this test owns');
  });
}
