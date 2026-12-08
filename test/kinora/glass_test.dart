import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/home/home_header.dart';
import 'package:plezy/services/device_performance.dart';

void main() {
  setUp(() => DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto));
  tearDown(DevicePerformance.debugReset);

  testWidgets('glass on screen together shares one backdrop read, and no two surfaces the same filter', (tester) async {
    Widget app({double width = 200}) => Directionality(
      textDirection: TextDirection.ltr,
      child: BackdropGroup(
        child: Column(
          children: [
            const KGlassAvatarRing(child: SizedBox()),
            GlassSurface.nav(child: SizedBox(width: width, height: 62)),
            const GlassCircle(nav: true, child: SizedBox()),
          ],
        ),
      ),
    );
    await tester.pumpWidget(app());
    final filters = tester.widgetList<BackdropFilter>(find.byType(BackdropFilter)).map((f) => f.filter).toList();
    expect(filters, hasLength(3));
    final keys = tester
        .renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter))
        .map((r) => r.backdropKey)
        .toSet();
    expect(keys, hasLength(1), reason: 'grouped: one backdrop read');
    expect(keys.single, isNotNull);
    // Equal filters in a group make Impeller run the filter once over the
    // whole backdrop; for blur + saturation that is a full-resolution MSAA
    // pass larger than the screen (see GlassSurface.shareFilter).
    expect(filters.toSet(), hasLength(3), reason: 'no two surfaces of the group hand it the same filter');
    // The same glass all the same: one blur, and a colour matrix that differs
    // by a fraction of an 8-bit level.
    for (final filter in filters) {
      expect(filter.toString(), contains('blur(18.0, 18.0, clamp)'));
    }

    // A surface keeps its filter for life: the engine is not handed a new one
    // on every rebuild.
    await tester.pumpWidget(app(width: 180));
    final again = tester.widgetList<BackdropFilter>(find.byType(BackdropFilter)).map((f) => f.filter).toList();
    for (var i = 0; i < filters.length; i++) {
      expect(again[i], same(filters[i]));
    }
  });

  test('a look has one filter per slot, and the slots differ', () {
    final a = GlassSurface.filterFor(GlassSurface.navBlur, GlassSurface.navSaturation, slot: 3);
    expect(GlassSurface.filterFor(GlassSurface.navBlur, GlassSurface.navSaturation, slot: 3), same(a));
    expect(GlassSurface.filterFor(GlassSurface.navBlur, GlassSurface.navSaturation, slot: 4), isNot(a));
    expect(GlassSurface.filterFor(GlassSurface.navBlur, GlassSurface.navSaturation), isNot(a));
  });

  testWidgets('flat glass and the reduced tier still read no backdrop', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FlatGlassScope(child: GlassSurface.nav(child: SizedBox(width: 200, height: 62))),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
