import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture, ValueNotifier;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/home/tv_home_follow.dart';
import 'package:plezy/kinora/tv/home/tv_ambient_palette.dart';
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

int _raws(WidgetTester tester) =>
    find.descendant(of: find.byType(KTvFollowBackdrop), matching: find.byType(RawImage)).evaluate().length;

void main() {
  late ui.Image photo;
  late ValueNotifier<MediaItem?> follow;
  late AnimationController visible;
  final gates = <String, Completer<void>>{};

  Future<void> mount(WidgetTester tester, {double visibleValue = 1}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    photo = (await tester.runAsync(() => createTestImage(width: 96, height: 54)))!;
    addTearDown(photo.dispose);
    kTvFollowDebugBakes = 0;
    KTvAmbientPalette.debugReset();
    kTvFollowDebugArtProvider = (path) => _Art(path, photo, gate: gates[path]);
    addTearDown(() => kTvFollowDebugArtProvider = null);
    gates.clear();
    follow = ValueNotifier<MediaItem?>(_item('a'));
    addTearDown(follow.dispose);
    visible = AnimationController(vsync: const TestVSync(), value: visibleValue);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [KTvFollowBackdrop(item: follow, visible: visible, clientFor: (_) => null)],
          ),
        ),
      ),
    );
  }

  /// Lets the bake (real clock, raster thread) finish and shows it.
  Future<void> settle(WidgetTester tester) async {
    // The image future, the palette and the bake each need a real turn.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    }
    await tester.pump();
  }

  bool offscreen(Layer l) =>
      l is OpacityLayer || l is ShaderMaskLayer || l is BackdropFilterLayer || l is ImageFilterLayer;

  testWidgets('shows nothing until baked, then one RawImage and no offscreen layers', (tester) async {
    await mount(tester);
    expect(_raws(tester), 0);
    await settle(tester);
    expect(kTvFollowDebugBakes, 1);
    expect(_raws(tester), 1);
    for (final w in [ShaderMask, BackdropFilter, ImageFiltered, FadeTransition, Opacity]) {
      expect(
        find.descendant(of: find.byType(KTvFollowBackdrop), matching: find.byType(w)),
        findsNothing,
        reason: '$w',
      );
    }
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: find.byType(KTvFollowBackdrop), matching: find.byType(RepaintBoundary)).first,
    );
    final root = boundary.debugLayer!;
    final bad = [
      for (final l in root.depthFirstIterateChildren())
        if (offscreen(l)) l,
    ];
    expect(bad, isEmpty);
    // Re-following the same item does not bake again.
    follow.value = _item('a');
    follow.notifyListeners();
    await settle(tester);
    expect(kTvFollowDebugBakes, 1);
  });

  testWidgets('crossfade disposes the previous bake: steady state is a single image', (tester) async {
    await mount(tester);
    await settle(tester);
    follow.value = _item('b');
    await settle(tester);
    expect(kTvFollowDebugBakes, 2);
    expect(_raws(tester), 2, reason: 'crossfading');
    await tester.pump(const Duration(milliseconds: 500));
    expect(_raws(tester), 1);
  });

  testWidgets('a superseded bake is dropped', (tester) async {
    await mount(tester);
    await settle(tester);
    gates['/art/b'] = Completer<void>();
    follow.value = _item('b'); // slow
    await tester.pump();
    follow.value = _item('c'); // overtakes it
    await settle(tester);
    expect(kTvFollowDebugBakes, 2);
    gates['/art/b']!.complete();
    await settle(tester);
    expect(kTvFollowDebugBakes, 2, reason: 'b never bakes');
    await tester.pump(const Duration(milliseconds: 500));
    expect(_raws(tester), 1);
  });

  testWidgets('hidden: a new item replaces the old bake at once', (tester) async {
    await mount(tester);
    await settle(tester);
    visible.value = 0;
    await tester.pump();
    follow.value = _item('b');
    await settle(tester);
    expect(_raws(tester), 1);
  });
}
