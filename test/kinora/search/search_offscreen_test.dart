import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/explore_genres.dart';
import 'package:plezy/kinora/search/search_dock_field.dart';
import 'package:plezy/kinora/search/search_result_sections.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/still_image.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

/// Layers that make the engine render their subtree into an offscreen target.
const _effectLayers = {
  'OpacityLayer',
  'ColorFilterLayer',
  'ImageFilterLayer',
  'BackdropFilterLayer',
  'ShaderMaskLayer',
};

List<String> _effects(Layer root) {
  final found = <String>[];
  void visit(Layer l) {
    final name = l.runtimeType.toString();
    final saves = switch (l) {
      ClipRRectLayer(:final clipBehavior) ||
      ClipRectLayer(:final clipBehavior) ||
      ClipPathLayer(:final clipBehavior) => clipBehavior == Clip.antiAliasWithSaveLayer,
      OpacityLayer(:final alpha) => alpha != null && alpha < 255,
      _ => _effectLayers.contains(name),
    };
    if (saves) found.add(name);
    if (l is ContainerLayer) {
      for (var c = l.firstChild; c != null; c = c.nextSibling) {
        visit(c);
      }
    }
  }

  visit(root);
  return found;
}

List<String> _effectsOf(WidgetTester tester, Finder within) {
  final box = tester.renderObject<RenderBox>(within);
  var r = box as RenderObject;
  while (!r.isRepaintBoundary) {
    r = r.parent!;
  }
  return _effects(r.debugLayer!);
}

Future<ui.Image> _image(WidgetTester tester) async {
  final bytes = Uint8List.fromList(List.generate(4 * 4 * 4, (i) => i % 4 == 3 ? 255 : 40 * (i % 4)));
  return (await tester.runAsync(() {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(bytes, 4, 4, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }))!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));
  setUp(() async {
    debugKinoraPhoneLayoutOverride = true;
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
  });
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  testWidgets('a genre tile with art carries no effect layer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: const Scaffold(
          body: SizedBox(
            width: 118,
            height: 177,
            child: KGenreTile(title: 'Drama', colors: (Color(0xFF7B5CFF), Color(0xFF1B3A8C))),
          ),
        ),
      ),
    );
    expect(_effectsOf(tester, find.byType(KGenreTile)), isEmpty);
  });

  testWidgets('a filtered StillImage paints the filter itself, in no layer', (tester) async {
    final image = await _image(tester);
    final filter = ColorFilter.mode(Colors.red.withValues(alpha: 0.5), BlendMode.srcATop);
    final provider = _Provider(image);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          child: StillImage(image: provider, width: 100, height: 150, fit: BoxFit.cover, colorFilter: filter),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(_effectsOf(tester, find.byType(StillImage)), isEmpty);
    final recorder = TestRecordingCanvas();
    final ctx = TestRecordingPaintingContext(recorder);
    tester.renderObject<RenderBox>(find.byType(StillImage)).paint(ctx, Offset.zero);
    final draws = recorder.invocations.where((i) => i.invocation.memberName == #drawImageRect).toList();
    expect(draws, hasLength(1));
    expect((draws.single.invocation.positionalArguments.last as Paint).colorFilter, filter);
    expect(recorder.invocations.where((i) => i.invocation.memberName == #saveLayer), isEmpty);
  });

  testWidgets('a results shelf at rest carries no effect layer', (tester) async {
    tester.view.devicePixelRatio = 3.5;
    tester.view.physicalSize = const Size(412, 915) * 3.5;
    addTearDown(tester.view.reset);
    final items = [
      for (var i = 0; i < 8; i++) testMediaItem(id: 'm$i', title: 'Movie $i', viewCount: i % 2, year: 2020),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: KSearchSectionShelf(section: KMediaSection(MediaKind.movie, items), title: 'Movies'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Movie 0'), findsOneWidget);
    expect(_effectsOf(tester, find.byType(KSearchSectionShelf)), isEmpty);
    final recorder = TestRecordingCanvas();
    tester
        .renderObject<RenderBox>(find.byType(KSearchSectionShelf))
        .paint(TestRecordingPaintingContext(recorder), Offset.zero);
    expect(recorder.invocations.where((i) => i.invocation.memberName == #saveLayer), isEmpty);
  });

  testWidgets('the dock field drops its reveal clip once settled', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: Scaffold(
          body: Stack(
            children: [KSearchDockField(controller: controller, focusNode: focus, hintText: 'Search')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final clips = tester.widgetList<ClipRRect>(
      find.descendant(of: find.byType(KSearchDockField), matching: find.byType(ClipRRect)),
    );
    expect(clips.any((c) => c.clipper != null && c.clipBehavior != Clip.none), isFalse);
  });
}

class _Provider extends ImageProvider<_Provider> {
  _Provider(this.image);
  final ui.Image image;
  @override
  Future<_Provider> obtainKey(ImageConfiguration configuration) => Future.value(this);
  @override
  ImageStreamCompleter loadImage(_Provider key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image.clone())));
}
