import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/device_performance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DevicePerformance.debugReset();
    addTearDown(DevicePerformance.debugReset);
  });

  test('concurrent callers wait for hardware detection', () async {
    final detection = Completer<void>();
    DevicePerformance.debugDetectionGate = detection.future;

    final first = DevicePerformance.getInstance(override: VisualEffectsSetting.reduced);
    var secondCompleted = false;
    final second = DevicePerformance.getInstance();
    unawaited(second.then((_) => secondCompleted = true));
    await Future<void>.delayed(Duration.zero);

    expect(secondCompleted, isFalse);
    detection.complete();

    final instances = await Future.wait([first, second]);
    expect(identical(instances.first, instances.last), isTrue);
    expect(DevicePerformance.isReduced, isTrue);
  });

  test('failed hardware detection can be retried', () async {
    DevicePerformance.debugDetectionGate = Future<void>.error(StateError('detection failed'));

    await expectLater(DevicePerformance.getInstance(), throwsStateError);

    DevicePerformance.debugDetectionGate = null;
    final recovered = await DevicePerformance.getInstance();
    expect(recovered, isNotNull);
  });

  group('mid tier', () {
    test('is its own signal: not reduced, and never under a forced tier', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto, midTier: true);
      expect(DevicePerformance.isMidTier, isTrue);
      expect(DevicePerformance.isReduced, isFalse, reason: 'the look is the full one');
      expect(DevicePerformance.describeSync(), startsWith('mid'));

      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.full, midTier: true);
      expect(DevicePerformance.isMidTier, isFalse);

      DevicePerformance.debugReset(autoReduced: true, override: VisualEffectsSetting.auto, midTier: true);
      expect(DevicePerformance.isMidTier, isFalse);

      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);
      expect(DevicePerformance.isMidTier, isFalse, reason: 'flagships and every other platform');
    });
  });

  group('displayBudgetFactor', () {
    void detectAt(double shortestSide) {
      DevicePerformance.debugDisplayShortestSideOverride = shortestSide;
      DevicePerformance.debugDetectDisplayBudget();
    }

    test('stays 1.0 until a latch runs', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);
      expect(DevicePerformance.displayBudgetFactor(), 1.0);
    });

    test('scales with the display shortest side up to 2x', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);

      detectAt(1080);
      expect(DevicePerformance.displayBudgetFactor(), 1.0);

      detectAt(1440);
      expect(DevicePerformance.displayBudgetFactor(), closeTo(1440 / 1080, 0.001));

      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 2.0);

      // 8K stays at the 2x ceiling.
      detectAt(4320);
      expect(DevicePerformance.displayBudgetFactor(), 2.0);
    });

    test('sub-1080p displays never shrink the budget below 1.0', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);
      detectAt(720);
      expect(DevicePerformance.displayBudgetFactor(), 1.0);
    });

    test('mid-RAM hardware holds a 4K budget at 1.5x', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto, totalMemBytes: 2400 << 20);
      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 1.5);
    });

    test('high-RAM hardware keeps the full 4K budget', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto, totalMemBytes: 2870 << 20);
      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 2.0);
    });

    test('handheld tablets cap at 1.4x; phones and TVs are unchanged', () {
      DevicePerformance.debugReset(autoReduced: false, override: VisualEffectsSetting.auto);
      // 12.9" iPad Pro: 2048 physical, 1024 logical.
      DevicePerformance.debugHandheldOverride = true;
      DevicePerformance.debugDisplayLogicalShortestSideOverride = 1024;
      detectAt(2048);
      expect(DevicePerformance.displayBudgetFactor(), 1.4);

      // Galaxy S25 Ultra: 1440 physical, ~480 logical: below the cap anyway.
      DevicePerformance.debugDisplayLogicalShortestSideOverride = 480;
      detectAt(1440);
      expect(DevicePerformance.displayBudgetFactor(), closeTo(1440 / 1080, 0.001));
      // A hypothetical 4K phone-sized panel is not capped (not a tablet).
      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 2.0);

      // A 4K TV (not handheld) keeps 2x even at a tablet-like logical size.
      DevicePerformance.debugHandheldOverride = false;
      DevicePerformance.debugDisplayLogicalShortestSideOverride = 1080;
      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 2.0);
    });

    test('reduced tier pins the budget to 1.0 even after a 4K latch', () {
      DevicePerformance.debugReset(autoReduced: true, override: VisualEffectsSetting.auto);
      detectAt(2160);
      expect(DevicePerformance.displayBudgetFactor(), 1.0);
    });
  });

  group('phone image cache budget', () {
    const mb = 1 << 20;
    const gib = 1 << 30;

    test('a 1080p panel keeps 100MB', () {
      expect(DevicePerformance.phoneImageCacheBytes(displayBudget: 1.0, totalMemBytes: 12 * gib), 100 * mb);
    });

    test('a 1440p panel with RAM to spare scales with its pixel count', () {
      final bytes = DevicePerformance.phoneImageCacheBytes(displayBudget: 1440 / 1080, totalMemBytes: 11 * gib);
      expect(bytes, closeTo(178 * mb, mb));
    });

    test('never more than twice the base, 1.5x where the RAM is unknown', () {
      expect(DevicePerformance.phoneImageCacheBytes(displayBudget: 2.0, totalMemBytes: 16 * gib), 200 * mb);
      expect(DevicePerformance.phoneImageCacheBytes(displayBudget: 2.0, totalMemBytes: null), 150 * mb);
    });

    test('a dense panel on a low-RAM phone keeps the flat budget', () {
      expect(DevicePerformance.phoneImageCacheBytes(displayBudget: 1440 / 1080, totalMemBytes: 4 * gib), 100 * mb);
    });
  });
}
