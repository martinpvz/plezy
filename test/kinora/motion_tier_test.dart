import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/motion.dart';
import 'package:plezy/services/device_performance.dart';

void main() {
  tearDown(DevicePerformance.debugReset);

  Future<({Duration d, bool reduced, bool lite})> probe(WidgetTester tester, {bool disableAnimations = false}) async {
    late Duration d;
    late bool reduced;
    late bool lite;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Builder(
          builder: (context) {
            d = KMotion.d(context, KMotion.normal);
            reduced = KMotion.reduced(context);
            lite = KMotion.lite(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return (d: d, reduced: reduced, lite: lite);
  }

  testWidgets('low-RAM auto tier keeps movement but turns heavy effects off', (tester) async {
    DevicePerformance.debugReset(autoReduced: true, override: VisualEffectsSetting.auto);
    expect(DevicePerformance.isReduced, isTrue);
    final r = await probe(tester);
    expect(r.d, KMotion.normal);
    expect(r.reduced, isFalse);
    expect(r.lite, isTrue);
  });

  testWidgets('forced reduced setting zeroes movement', (tester) async {
    DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.reduced);
    final r = await probe(tester);
    expect(r.d, Duration.zero);
    expect(r.reduced, isTrue);
  });

  testWidgets('OS disableAnimations zeroes movement on any tier', (tester) async {
    DevicePerformance.debugReset(autoReduced: true, override: VisualEffectsSetting.auto);
    final r = await probe(tester, disableAnimations: true);
    expect(r.d, Duration.zero);
    expect(r.reduced, isTrue);
  });
}
