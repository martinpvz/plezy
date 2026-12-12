import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/hero_source.dart';
import 'package:plezy/kinora/profile_entry.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/screens/profile/profile_picker_phone.dart';

class _FakeProvider extends ChangeNotifier implements ActiveProfileProvider {
  _FakeProvider(this._profiles);
  final List<Profile> _profiles;

  @override
  List<Profile> get profiles => _profiles;

  @override
  Map<String, Connection> get connectionsById => const {};

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _flyer = ValueKey('profile-entry-flyer');
const _arc = ValueKey('profile-entry-arc');
const _phoneSize = Size(412, 915);
var _viewSize = _phoneSize;
const _top = 48.0;

/// Steps frame by frame, as a device does: a timer that fires inside a long
/// pump starts its animation on the next frame.
Future<void> advance(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  late GlobalKey<NavigatorState> nav;
  final headerKey = GlobalKey();
  var selected = <String>[];
  Route<void>? pickerRoute;

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    _viewSize = _phoneSize;
    ProfileEntryFlight.debugReset();
    nav = GlobalKey<NavigatorState>();
    selected = [];
    pickerRoute = null;
  });
  tearDown(ProfileEntryFlight.debugReset);

  Future<void> pumpApp(WidgetTester tester, {bool reduced = false}) async {
    tester.view.physicalSize = _viewSize * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.viewPadding = const FakeViewPadding(top: _top * 2);
    tester.view.padding = const FakeViewPadding(top: _top * 2);
    addTearDown(tester.view.reset);
    final provider = _FakeProvider([
      Profile.local(id: 'p1', displayName: 'Ana', createdAt: DateTime(2026, 1, 1)),
      Profile.local(id: 'p2', displayName: 'Bea', createdAt: DateTime(2026, 1, 2)),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFF223344))),
            Positioned(
              right: 16,
              top: _top + 6,
              child: KProfileEntryHeaderAvatar(child: SizedBox.square(key: headerKey, dimension: 52)),
            ),
          ],
        ),
      ),
    );
    final route = MaterialPageRoute<void>(
      builder: (_) => PhoneProfilePicker(
        provider: provider,
        loading: false,
        switchingId: null,
        canGoBack: false,
        onBack: () {},
        onSelect: (p) => selected.add(p.id),
        onAdd: null,
        onEdit: (_) {},
        emptyState: const SizedBox(),
        entryFlightFor: (_) => true,
      ),
    );
    pickerRoute = route;
    unawaited(nav.currentState!.push(route));
    await tester.pumpAndSettle();
  }

  Future<void> tapProfile(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pump();
  }

  Rect flyerRect(WidgetTester tester) => tester.getRect(find.byKey(_flyer));
  Rect slot() => Rect.fromLTWH(_viewSize.width - 16 - 52, _top + 6, 52, 52);

  /// What the switch screen does once the profile is bound.
  Future<void> leavePicker(WidgetTester tester) async {
    final flight = ProfileEntryFlight.current!;
    unawaited(flight.coverUp().then((_) => nav.currentState!.removeRoute<void>(pickerRoute!)));
    await advance(tester, 200);
    await tester.pump();
  }

  testWidgets('tapping a profile shows the flyer at the centre of the screen', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    expect(selected, ['p1']);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isTrue);
    expect(find.byKey(_flyer), findsOneWidget);
    await advance(tester, 600);
    final r = flyerRect(tester);
    expect(r.center.dx, closeTo(_viewSize.width / 2, 0.5));
    expect(r.center.dy, closeTo(_viewSize.height * 0.47, 0.5));
    expect(r.width, closeTo(96 * 1.45, 0.5));
    // Its name sits under it; the other profile faded out.
    expect(find.text('Ana'), findsWidgets);
    final bea = tester.widgetList<FadeTransition>(
      find.ancestor(of: find.text('Bea'), matching: find.byType(FadeTransition)),
    );
    expect(bea.any((f) => f.opacity.value == 0), isTrue);
  });

  testWidgets('with Home not ready the arc spins on the ring', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 300);
    expect(find.byKey(_arc), findsNothing);
    await advance(tester, 400);
    expect(find.byKey(_arc), findsOneWidget);
    await leavePicker(tester);
    await advance(tester, 500);
    // Held at the centre while Home is not ready.
    expect(flyerRect(tester).center.dy, closeTo(_viewSize.height * 0.47, 0.5));
    expect(find.byKey(_arc), findsOneWidget);
  });

  testWidgets('once Home is ready the flyer ends at the header slot and the avatar is shown', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isTrue);
    ProfileEntryFlight.homeSettled('p1');
    await tester.pump();

    Rect? last;
    var frames = 0;
    while (find.byKey(_flyer).evaluate().isNotEmpty && frames < 200) {
      last = flyerRect(tester);
      await advance(tester, 16);
      frames++;
    }
    expect(find.byKey(_flyer), findsNothing);
    expect(last, isNotNull);
    expect(last!.center.dx, closeTo(slot().center.dx, 1.5));
    expect(last.center.dy, closeTo(slot().center.dy, 1.5));
    expect(last.width, closeTo(52, 1.5));
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    expect(ProfileEntryFlight.current, isNull);
    final hidden = tester.widget<KPaintHidden>(
      find.ancestor(of: find.byKey(headerKey), matching: find.byType(KPaintHidden)),
    );
    expect(hidden.hidden, isFalse);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a header photo still loading keeps the flyer in the slot until it is shown', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    ProfileEntryFlight.headerPictureReady('p1', false);
    ProfileEntryFlight.homeSettled('p1');
    await advance(tester, 900);
    // Landed, but the header is still behind its initials: the flyer stands in.
    expect(find.byKey(_flyer), findsOneWidget);
    expect(flyerRect(tester).center.dx, closeTo(slot().center.dx, 1.5));
    expect(flyerRect(tester).center.dy, closeTo(slot().center.dy, 1.5));
    expect(ProfileEntryFlight.headerAvatarHidden.value, isTrue);
    // A report for another profile changes nothing.
    ProfileEntryFlight.headerPictureReady('p2', true);
    await advance(tester, 100);
    expect(find.byKey(_flyer), findsOneWidget);
    ProfileEntryFlight.headerPictureReady('p1', true);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    expect(ProfileEntryFlight.current, isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a header photo that never loads releases the flyer after the header wait', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    ProfileEntryFlight.headerPictureReady('p1', false);
    ProfileEntryFlight.homeSettled('p1');
    await advance(tester, 900);
    expect(find.byKey(_flyer), findsOneWidget);
    await advance(tester, ProfileEntryFlight.headerWait.inMilliseconds + 100);
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    expect(ProfileEntryFlight.current, isNull);
  });

  testWidgets('the cover paints the picker background, not plain black', (tester) async {
    await pumpApp(tester);
    expect(find.byType(ProfilePickerBackground), findsOneWidget);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    // The picker is gone; its background is still on screen, in the cover.
    expect(find.byType(PhoneProfilePicker), findsNothing);
    expect(find.byType(ProfilePickerBackground), findsOneWidget);
    final cover = tester.widget<Opacity>(
      find.ancestor(of: find.byType(ProfilePickerBackground), matching: find.byType(Opacity)).first,
    );
    expect(cover.opacity, 1);
    ProfileEntryFlight.homeSettled('p1');
    await advance(tester, 1200);
    expect(find.byType(ProfilePickerBackground), findsNothing);
    expect(find.byKey(_flyer), findsNothing);
  });

  testWidgets('fast path: Home already ready on arrival shows no arc and goes straight to the header', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 100);
    ProfileEntryFlight.homeSettled('p1');
    await leavePicker(tester);
    await advance(tester, 300);
    expect(find.byKey(_arc), findsNothing);
    // Arrived at ~520 ms; leaves after the ~250 ms hold (~770 ms).
    await advance(tester, 120);
    expect(flyerRect(tester).center.dy, closeTo(_viewSize.height * 0.47, 0.5));
    await advance(tester, 400);
    expect(find.byKey(_arc), findsNothing);
    expect(flyerRect(tester).center.dy, lessThan(_viewSize.height * 0.47 - 20));
    await advance(tester, 700);
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
  });

  testWidgets('a Home that was already settled (probe) counts as ready', (tester) async {
    await pumpApp(tester);
    final owner = Object();
    ProfileEntryFlight.registerHome(owner, 'p1', () => true);
    await tapProfile(tester, 'Ana');
    expect(ProfileEntryFlight.current!.homeReady, isTrue);
    ProfileEntryFlight.unregisterHome(owner);
    await advance(tester, 700);
    expect(find.byKey(_arc), findsNothing);
  });

  testWidgets('reduced motion skips the flight', (tester) async {
    await pumpApp(tester, reduced: true);
    await tapProfile(tester, 'Ana');
    expect(selected, ['p1']);
    expect(ProfileEntryFlight.current, isNull);
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
  });

  testWidgets('timeout: Home never ready, the flyer proceeds to the header after 8 s', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    await advance(tester, 7000);
    expect(find.byKey(_flyer), findsOneWidget);
    expect(flyerRect(tester).center.dy, closeTo(_viewSize.height * 0.47, 0.5));
    await advance(tester, 1100);
    await advance(tester, 700);
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    expect(ProfileEntryFlight.current, isNull);
  });

  testWidgets('a failed switch returns the flyer to its tile and nothing is left over', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    final tile = find.byType(KPaintHidden).evaluate().isNotEmpty;
    expect(tile, isTrue);
    ProfileEntryFlight.current!.cancel();
    await tester.pump();
    await advance(tester, 600);
    expect(find.byKey(_flyer), findsNothing);
    expect(ProfileEntryFlight.current, isNull);
    expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    for (final h in tester.widgetList<KPaintHidden>(find.byType(KPaintHidden))) {
      expect(h.hidden, isFalse);
    }
    final bea = tester.widgetList<FadeTransition>(
      find.ancestor(of: find.text('Bea'), matching: find.byType(FadeTransition)),
    );
    expect(bea.every((f) => f.opacity.value == 1), isTrue);
  });

  testWidgets('a route pushed after the flight started does not cover the flyer', (tester) async {
    await pumpApp(tester);
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const ColoredBox(color: Colors.red))));
    await advance(tester, 400);
    final overlay = tester.state<OverlayState>(find.byType(Overlay).first);
    expect(overlay.mounted, isTrue);
    final flyerElement = find.byKey(_flyer).evaluate().single;
    final routeElement = find
        .byType(ColoredBox)
        .evaluate()
        .where((e) => (e.widget as ColoredBox).color == Colors.red)
        .single;
    int depthOrder(Element e) {
      var order = -1;
      final entries = <Element>[];
      void visit(Element el) {
        entries.add(el);
        el.visitChildren(visit);
      }

      tester.element(find.byType(Overlay).first).visitChildren(visit);
      order = entries.indexOf(e);
      return order;
    }

    expect(depthOrder(flyerElement), greaterThan(depthOrder(routeElement)));
  });

  Future<Rect> flyToHeader(WidgetTester tester, {Future<void> Function()? midFlight}) async {
    await tapProfile(tester, 'Ana');
    await advance(tester, 600);
    await leavePicker(tester);
    ProfileEntryFlight.homeSettled('p1');
    await tester.pump();
    Rect? last;
    var frames = 0;
    while (find.byKey(_flyer).evaluate().isNotEmpty && frames < 200) {
      last = flyerRect(tester);
      await advance(tester, 16);
      frames++;
      if (frames == 6 && midFlight != null) await midFlight();
    }
    expect(find.byKey(_flyer), findsNothing);
    return last!;
  }

  for (final size in const [Size(820, 1180), Size(1180, 820), Size(1280, 800)]) {
    testWidgets('on a tablet ($size) the flyer centres on the screen and lands in the header slot', (tester) async {
      _viewSize = size;
      await pumpApp(tester);
      await tapProfile(tester, 'Ana');
      await advance(tester, 600);
      final r = flyerRect(tester);
      expect(r.center.dx, closeTo(size.width / 2, 0.5));
      expect(r.center.dy, closeTo(size.height * 0.47, 0.5));
      await leavePicker(tester);
      ProfileEntryFlight.homeSettled('p1');
      await tester.pump();
      Rect? last;
      for (var i = 0; i < 200 && find.byKey(_flyer).evaluate().isNotEmpty; i++) {
        last = flyerRect(tester);
        await advance(tester, 16);
      }
      expect(last!.center.dx, closeTo(slot().center.dx, 1.5));
      expect(last.center.dy, closeTo(slot().center.dy, 1.5));
      expect(ProfileEntryFlight.headerAvatarHidden.value, isFalse);
    });
  }

  testWidgets('rotating a tablet mid-flight does not throw and lands in the rotated slot', (tester) async {
    _viewSize = const Size(820, 1180);
    await pumpApp(tester);
    final last = await flyToHeader(
      tester,
      midFlight: () async {
        _viewSize = const Size(1180, 820);
        tester.view.physicalSize = _viewSize * 2;
        await tester.pump();
      },
    );
    expect(tester.takeException(), isNull);
    expect(last.center.dx, closeTo(slot().center.dx, 1.5));
    expect(last.center.dy, closeTo(slot().center.dy, 1.5));
  });
}
