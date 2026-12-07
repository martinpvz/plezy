import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/glass.dart';
import 'package:plezy/kinora/home/home_header.dart';
import 'package:plezy/services/device_performance.dart';

void main() {
  setUp(() => DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto));
  tearDown(DevicePerformance.debugReset);

  testWidgets('glass on screen together shares one filter: the tab bar, its circle and the avatar ring', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: BackdropGroup(
          child: const Column(
            children: [
              KGlassAvatarRing(child: SizedBox()),
              GlassSurface.nav(child: SizedBox(width: 200, height: 62)),
              GlassCircle(nav: true, child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    final filters = tester.widgetList<BackdropFilter>(find.byType(BackdropFilter)).toList();
    expect(filters, hasLength(3));
    final keys = tester
        .renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter))
        .map((r) => r.backdropKey)
        .toSet();
    expect(keys, hasLength(1), reason: 'grouped: one backdrop read');
    expect(keys.single, isNotNull);
    expect(filters.every((f) => identical(f.filter, filters.first.filter)), isTrue, reason: 'one blur for the group');
    expect(GlassSurface.filterFor(GlassSurface.navBlur, GlassSurface.navSaturation), same(filters.first.filter));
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
