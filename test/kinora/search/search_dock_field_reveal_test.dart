import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/search/search_dock_field.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../../test_helpers/layer_audit.dart';
import '../../test_helpers/prefs.dart';

const _size = Size(384, 832);
const _frame = Duration(microseconds: 8333); // 120 Hz

/// The Search tab's dock field in a stand-in for the shell: [tabActive] is the
/// tab being selected (its tickers on or off, as the tab stack does), and the
/// button pushes a page above it.
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool tabActive = true;
  final controller = TextEditingController();
  final focusNode = FocusNode();

  @override
  void dispose() {
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // Something to blur: bright stripes behind the field.
      Column(
        children: [
          for (var i = 0; i < 20; i++)
            Expanded(
              child: ColoredBox(color: i.isEven ? Colors.amber : Colors.indigo, child: const SizedBox.expand()),
            ),
        ],
      ),
      TickerMode(
        enabled: tabActive,
        child: Stack(
          fit: StackFit.expand,
          children: [
            KSearchDockField(controller: controller, focusNode: focusNode, hintText: 'Search'),
            Align(
              alignment: Alignment.topCenter,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
                child: const Text('push'),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

Future<void> _mount(WidgetTester tester) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  debugKinoraPhoneLayoutOverride = true;
  debugKinoraPhoneLookOverride = true;
  addTearDown(() {
    debugKinoraPhoneLayoutOverride = null;
    debugKinoraPhoneLookOverride = null;
  });
  tester.view.devicePixelRatio = 3.75;
  tester.view.physicalSize = _size * 3.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: BackdropGroup(child: const Scaffold(body: _Host())),
    ),
  );
}

_HostState _host(WidgetTester tester) => tester.state<_HostState>(find.byType(_Host));

/// How much of the field is revealed, 0 (the circle) to 1 (all of it).
double _revealed(WidgetTester tester) {
  final clip =
      find.descendant(of: find.byType(KSearchDockField), matching: find.byType(ClipRRect)).evaluate().first.widget
          as ClipRRect;
  const size = Size(300, 56);
  final rect = clip.clipper!.getClip(size);
  final collapsed = size.width - size.height;
  return 1 - rect.left / collapsed;
}

/// The field's own backdrop blurs on this frame.
List<Rect?> _fieldBlurs(WidgetTester tester) {
  // Layer bounds are in physical pixels.
  final dpr = tester.view.devicePixelRatio;
  final logical = tester.getRect(find.byType(KSearchDockField));
  final field = Rect.fromLTRB(logical.left * dpr, logical.top * dpr, logical.right * dpr, logical.bottom * dpr);
  return [
    for (final pass in backdropPasses(tester))
      if (pass.bounds == null || pass.bounds!.overlaps(field)) pass.bounds,
  ];
}

void main() {
  testWidgets('the field uses the flat fill while it grows and the real glass once it rests', (tester) async {
    await _mount(tester);
    // ignore: invalid_use_of_protected_member
    _host(tester).setState(() => _host(tester).tabActive = false);
    await tester.pump();
    // ignore: invalid_use_of_protected_member
    _host(tester).setState(() => _host(tester).tabActive = true);

    var blursWhileMoving = 0;
    var frames = 0;
    do {
      await tester.pump(_frame);
      frames++;
      if (_revealed(tester) < 0.999) blursWhileMoving += _fieldBlurs(tester).length;
    } while (tester.binding.hasScheduledFrame && frames < 200 && _revealed(tester) != 1);
    expect(frames, greaterThan(10), reason: 'the reveal runs over several frames');
    expect(blursWhileMoving, 0, reason: 'no blur of a changing size while the field grows');

    await tester.pump(const Duration(seconds: 1));
    expect(_revealed(tester), 1);
    expect(_fieldBlurs(tester), hasLength(1), reason: 'the real glass is back at rest');
    final rect = tester.getRect(find.byType(KSearchDockField));
    expect(_fieldBlurs(tester).single!.width, closeTo(rect.width * tester.view.devicePixelRatio, 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('coming back from a page above does not replay the reveal', (tester) async {
    await _mount(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(_revealed(tester), 1);

    await tester.tap(find.text('push'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    for (var i = 0; i < 60; i++) {
      await tester.pump(_frame);
      expect(_revealed(tester), 1, reason: 'frame $i of the return');
    }
    await tester.pump(const Duration(seconds: 1));
    expect(_fieldBlurs(tester), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('selecting the tab again does replay it', (tester) async {
    await _mount(tester);
    await tester.pump(const Duration(seconds: 2));

    // ignore: invalid_use_of_protected_member
    _host(tester).setState(() => _host(tester).tabActive = false);
    await tester.pump(const Duration(seconds: 1));
    // ignore: invalid_use_of_protected_member
    _host(tester).setState(() => _host(tester).tabActive = true);
    await tester.pump();
    await tester.pump(_frame * 3);
    expect(_revealed(tester), lessThan(0.9), reason: 'growing out of the circle again');
    await tester.pump(const Duration(seconds: 2));
    expect(_revealed(tester), 1);
    await tester.pumpWidget(const SizedBox());
  });
}
