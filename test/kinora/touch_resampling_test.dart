import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail_route.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/kinora/scroll.dart';
import 'package:plezy/kinora/touch_resampling.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/prefs.dart';

/// A finger on a 120 Hz phone: the panel reports a position every [inputMs]
/// milliseconds, out of step with the display's 8 ms frames.
class _Finger {
  _Finger(this.tester) : _epoch = _now(tester);

  final WidgetTester tester;
  final Duration _epoch;
  int _elapsedMs = 0;
  int _lastInputMs = 0;
  Offset _position = Offset.zero;
  bool _down = false;

  /// Moves dispatched to the app in each frame since [down].
  final List<int> movesPerFrame = [];
  int _movesThisFrame = 0;

  static const int frameMs = 8;
  static const int inputMs = 11;
  static const int deliveryMs = 2;

  static Duration _now(WidgetTester tester) =>
      Duration(milliseconds: tester.binding.clock.now().millisecondsSinceEpoch);

  /// How long after the finger touched the app was told about it.
  int? downAfterMs;
  int _downAtMs = 0;

  void _count(PointerEvent event) {
    if (event is PointerMoveEvent) _movesThisFrame++;
    if (event is PointerDownEvent) downAfterMs = _elapsedMs - _downAtMs;
  }

  void _send(ui.PointerChange change, Duration timeStamp, {Offset delta = Offset.zero}) {
    tester.binding.platformDispatcher.onPointerDataPacket!(
      ui.PointerDataPacket(
        data: [
          ui.PointerData(
            viewId: tester.view.viewId,
            change: change,
            kind: ui.PointerDeviceKind.touch,
            physicalX: _position.dx * tester.view.devicePixelRatio,
            physicalY: _position.dy * tester.view.devicePixelRatio,
            // The engine fills these in; without resampling they are the
            // move's delta as the framework sees it.
            physicalDeltaX: delta.dx * tester.view.devicePixelRatio,
            physicalDeltaY: delta.dy * tester.view.devicePixelRatio,
            timeStamp: timeStamp,
          ),
        ],
      ),
    );
  }

  /// Whether something on screen is animating. Otherwise a frame is drawn
  /// only when the app asks for one, as on a screen at rest.
  bool animating = true;

  /// Lets [ms] pass without a vsync: timers run, no frame is drawn.
  Future<void> _wait(int ms) async {
    if (ms <= 0) return;
    await tester.binding.delayed(Duration(milliseconds: ms));
    _elapsedMs += ms;
  }

  /// One display frame: the panel's reports reach the app when they are made
  /// (plus [deliveryMs]), then the vsync draws a frame if one was asked for.
  Future<void> _frame({Offset perMs = Offset.zero}) async {
    final vsync = _elapsedMs + frameMs;
    while (_lastInputMs + inputMs + deliveryMs <= vsync) {
      _lastInputMs += inputMs;
      await _wait(_lastInputMs + deliveryMs - _elapsedMs);
      if (perMs != Offset.zero) {
        final delta = perMs * inputMs.toDouble();
        _position += delta;
        _send(ui.PointerChange.move, _epoch + Duration(milliseconds: _lastInputMs), delta: delta);
      }
    }
    await _wait(vsync - _elapsedMs);
    if (animating) SchedulerBinding.instance.scheduleFrameCallback((_) {});
    await tester.pump();
    if (_down) {
      movesPerFrame.add(_movesThisFrame);
      _movesThisFrame = 0;
    }
  }

  Future<void> down(Offset position) async {
    _position = position;
    _lastInputMs = _downAtMs = _elapsedMs;
    _down = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_count);
    _send(ui.PointerChange.add, _epoch + Duration(milliseconds: _elapsedMs));
    _send(ui.PointerChange.down, _epoch + Duration(milliseconds: _elapsedMs));
  }

  /// Holds or moves the finger for [frames] frames at [perMs] pixels a
  /// millisecond, reporting positions as the panel would.
  Future<void> travel(int frames, {Offset perMs = Offset.zero}) async {
    for (var i = 0; i < frames; i++) {
      await _frame(perMs: perMs);
    }
  }

  Future<void> up() async {
    _send(ui.PointerChange.up, _epoch + Duration(milliseconds: _elapsedMs));
    _send(ui.PointerChange.remove, _epoch + Duration(milliseconds: _elapsedMs));
    for (var i = 0; i < 6; i++) {
      await _frame();
    }
    _down = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_count);
  }
}

void main() {
  test('the offset is one and a half display frames, and only for fast displays', () {
    expect(KTouchResampling.offsetFor(120), const Duration(microseconds: -12500));
    expect(KTouchResampling.offsetFor(90), const Duration(microseconds: -16667));
    expect(KTouchResampling.offsetFor(144), const Duration(microseconds: -10417));
    // 60 Hz: left as it is.
    expect(KTouchResampling.offsetFor(60), isNull);
    // The display is not known yet.
    expect(KTouchResampling.offsetFor(0), isNull);
    expect(KTouchResampling.offsetFor(double.nan), isNull);
    // Far below the framework's default of -38 ms.
    expect(KTouchResampling.offsetFor(120)!.inMilliseconds.abs(), lessThan(13));
  });

  group('with a view', () {
    // Tests share one binding, and each starts its clock over: turn the
    // sampler off and have it forget the frame time of the test before (it
    // only does so when the next event comes in).
    void restore() {
      GestureBinding.instance
        ..resamplingEnabled = false
        ..samplingOffset = const Duration(milliseconds: -38)
        ..handlePointerEvent(const PointerAddedEvent(device: 99, kind: PointerDeviceKind.mouse))
        ..handlePointerEvent(const PointerRemovedEvent(device: 99, kind: PointerDeviceKind.mouse));
    }

    setUp(restore);

    testWidgets('follows the display: on at 120 Hz, off at 60 Hz and on a TV', (tester) async {
      addTearDown(restore);
      addTearDown(tester.view.display.reset);
      final binding = GestureBinding.instance;

      tester.view.display.refreshRate = 120;
      KTouchResampling.apply(binding, isTv: false);
      expect(binding.resamplingEnabled, isTrue);
      expect(binding.samplingOffset, const Duration(microseconds: -12500));

      tester.view.display.refreshRate = 60;
      KTouchResampling.apply(binding, isTv: false);
      expect(binding.resamplingEnabled, isFalse);

      tester.view.display.refreshRate = 120;
      KTouchResampling.apply(binding, isTv: true);
      expect(binding.resamplingEnabled, isFalse);
    });

    group('the switch on the device', () {
      setUp(KTouchResampling.debugReset);
      tearDown(KTouchResampling.debugReset);

      testWidgets('turns resampling off and back on at once, on a display that is resampled', (tester) async {
        addTearDown(restore);
        addTearDown(tester.view.display.reset);
        tester.view.display.refreshRate = 120;
        final binding = WidgetsBinding.instance;
        final setting = ValueNotifier<bool>(true);
        addTearDown(setting.dispose);

        KTouchResampling.install(binding, supported: true);
        KTouchResampling.follow(setting);
        expect(binding.resamplingEnabled, isTrue, reason: 'on by default');
        expect(binding.samplingOffset, const Duration(microseconds: -12500));

        setting.value = false;
        expect(KTouchResampling.enabled, isFalse);
        expect(binding.resamplingEnabled, isFalse);
        // A display change (the phone back from battery saver) does not
        // switch it on behind the user's back.
        binding.handleMetricsChanged();
        expect(binding.resamplingEnabled, isFalse);

        setting.value = true;
        expect(binding.resamplingEnabled, isTrue);
        expect(binding.samplingOffset, const Duration(microseconds: -12500));

        // On, but a 60 Hz display is still left alone.
        tester.view.display.refreshRate = 60;
        binding.handleMetricsChanged();
        expect(binding.resamplingEnabled, isFalse);
      });

      testWidgets('is the stored setting: written from Settings, applied without a restart, on after a reset', (
        tester,
      ) async {
        addTearDown(restore);
        addTearDown(tester.view.display.reset);
        tester.view.display.refreshRate = 120;
        resetSharedPreferencesForTest();
        final settings = await SettingsService.getInstance();
        final binding = WidgetsBinding.instance;
        expect(settings.read(SettingsService.touchResampling), isTrue, reason: 'the default is unchanged: on');

        KTouchResampling.install(binding, supported: true);
        KTouchResampling.follow(settings.listenable(SettingsService.touchResampling));
        expect(binding.resamplingEnabled, isTrue);

        await settings.write(SettingsService.touchResampling, false);
        expect(binding.resamplingEnabled, isFalse);

        await settings.write(SettingsService.touchResampling, true);
        expect(binding.resamplingEnabled, isTrue);
      });

      testWidgets('a stored "off" holds from startup', (tester) async {
        addTearDown(restore);
        addTearDown(tester.view.display.reset);
        tester.view.display.refreshRate = 120;
        final binding = WidgetsBinding.instance;
        final setting = ValueNotifier<bool>(false);
        addTearDown(setting.dispose);

        // As in main(): installed before the settings are read.
        KTouchResampling.install(binding, supported: true);
        expect(binding.resamplingEnabled, isTrue);
        KTouchResampling.follow(setting);
        expect(binding.resamplingEnabled, isFalse);
      });

      testWidgets('does nothing where resampling is not installed (not an Android phone)', (tester) async {
        addTearDown(restore);
        addTearDown(tester.view.display.reset);
        tester.view.display.refreshRate = 120;
        final setting = ValueNotifier<bool>(true);
        addTearDown(setting.dispose);

        KTouchResampling.install(WidgetsBinding.instance, supported: false);
        KTouchResampling.follow(setting);
        expect(GestureBinding.instance.resamplingEnabled, isFalse);
        setting.value = false;
        setting.value = true;
        expect(GestureBinding.instance.resamplingEnabled, isFalse);
      });
    });

    /// A page of rows as on Home: it scrolls vertically, its first row scrolls
    /// horizontally, and one row is a card that reports its presses.
    Future<({ScrollController page, ScrollController row, List<String> card})> pumpPage(WidgetTester tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final page = ScrollController();
      final row = ScrollController();
      addTearDown(page.dispose);
      addTearDown(row.dispose);
      final card = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const KinoraScrollBehavior(),
          home: ListView(
            controller: page,
            children: [
              SizedBox(
                height: 200,
                child: ListView.builder(
                  controller: row,
                  scrollDirection: Axis.horizontal,
                  itemExtent: 120,
                  itemBuilder: (context, index) => Text('card $index'),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => card.add('down'),
                onTap: () => card.add('tap'),
                onLongPress: () => card.add('long'),
                child: const SizedBox(height: 200),
              ),
              for (var i = 0; i < 40; i++) SizedBox(height: 100, child: Text('row $i')),
            ],
          ),
        ),
      );
      return (page: page, row: row, card: card);
    }

    void resampleAt120(WidgetTester tester) {
      addTearDown(restore);
      addTearDown(tester.view.display.reset);
      tester.view.display.refreshRate = 120;
      KTouchResampling.apply(GestureBinding.instance, isTv: false);
      expect(GestureBinding.instance.resamplingEnabled, isTrue);
    }

    testWidgets('a drag gets a move in every frame; without resampling some frames get none', (tester) async {
      Future<({List<int> moves, double scrolled})> drag({required bool resampled}) async {
        final ui = await pumpPage(tester);
        if (resampled) resampleAt120(tester);
        final finger = _Finger(tester);
        await finger.down(const Offset(200, 700));
        // 1.5 px/ms upward for 320 ms.
        await finger.travel(40, perMs: const Offset(0, -1.5));
        final moves = List.of(finger.movesPerFrame);
        final scrolled = ui.page.offset;
        await finger.up();
        restore();
        await tester.pumpWidget(const SizedBox());
        return (moves: moves, scrolled: scrolled);
      }

      final raw = await drag(resampled: false);
      // The reason for all this: 11 ms reports against 8 ms frames.
      expect(raw.moves.skip(4).where((n) => n == 0), isNotEmpty);

      final smooth = await drag(resampled: true);
      // Once the first reports are in, every frame has exactly one move.
      expect(smooth.moves.skip(4), everyElement(1));
      // And the list follows the finger, behind it by what the sampler holds
      // back: its offset plus the frame in flight, at 1.5 px/ms.
      expect(raw.scrolled, greaterThan(400));
      expect(smooth.scrolled, lessThanOrEqualTo(raw.scrolled));
      expect(raw.scrolled - smooth.scrolled, lessThan(1.5 * (12.5 + 8 + 11)));
    });

    testWidgets('a horizontal drag on a row scrolls the row, not the page', (tester) async {
      final ui = await pumpPage(tester);
      resampleAt120(tester);
      final finger = _Finger(tester);
      await finger.down(const Offset(300, 100));
      await finger.travel(30, perMs: const Offset(-1.2, 0.1));
      await finger.up();
      expect(ui.row.offset, greaterThan(200));
      expect(ui.page.offset, 0);
    });

    testWidgets('on a screen at rest a press reaches the app within two sampling ticks; taps and holds work', (
      tester,
    ) async {
      final ui = await pumpPage(tester);
      resampleAt120(tester);

      // Tap: 64 ms on the card, nothing animating.
      var finger = _Finger(tester)..animating = false;
      await finger.down(const Offset(200, 300));
      await finger.travel(8);
      // The sampler's own 16.7 ms timer brings the sample time up to the
      // touch: the known cost of resampling on an idle screen.
      expect(finger.downAfterMs, isNotNull);
      expect(finger.downAfterMs, lessThanOrEqualTo(34));
      await finger.up();
      expect(ui.card, ['down', 'tap']);
      ui.card.clear();

      // Hold: the long press fires, once.
      finger = _Finger(tester)..animating = false;
      await finger.down(const Offset(200, 300));
      await finger.travel(90);
      expect(ui.card, ['down', 'long']);
      await finger.up();
      expect(ui.card, ['down', 'long']);
    });

    testWidgets('a card opens its page from the touch, and the page is dragged away', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      KDetailRoute<bool>? route;
      Future<bool?>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                children: [
                  Positioned.fromRect(
                    rect: const Rect.fromLTWH(40, 300, 100, 150),
                    child: KHeroSource(
                      id: 'item-1',
                      child: GestureDetector(
                        onTap: () {
                          route = KDetailRoute<bool>.fromPendingCard(
                            builder: (context) =>
                                const Scaffold(key: ValueKey('detail'), backgroundColor: Colors.blueGrey),
                          )..dismissResult = true;
                          result = Navigator.of(context).push(route!);
                        },
                        child: const ColoredBox(color: Colors.red),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      resampleAt120(tester);

      // The card hears the touch (it is what the page grows out of) and the
      // tap, in that order, though both reach it later than they happened.
      var finger = _Finger(tester)..animating = false;
      await finger.down(const Offset(90, 375));
      await finger.travel(8);
      await finger.up();
      expect(route, isNotNull);
      expect(route!.hero, isNotNull, reason: 'the page has the touched card to grow out of');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail')), findsOneWidget);

      // Drag to dismiss: the page follows the finger, then leaves.
      finger = _Finger(tester);
      await finger.down(const Offset(200, 400));
      await finger.travel(24, perMs: const Offset(1.2, 0.1));
      expect(tester.getRect(find.byKey(const ValueKey('detail'))).left, greaterThan(40));
      expect(finger.movesPerFrame.skip(4), everyElement(1));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail')), findsNothing);
      expect(await result, isTrue);
    });
  });
}
