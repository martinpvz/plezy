import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/kinora/phone_layout.dart';
import 'package:plezy/kinora/settings/avatar_ring.dart';
import 'package:plezy/i18n/strings.g.dart';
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
  String? avatarUrlFor(String profileId) => 'http://localhost/avatar-$profileId.jpg';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));
  tearDown(() => debugKinoraPhoneLayoutOverride = null);

  for (final (size, tablet) in const [(Size(412, 915), false), (Size(1180, 820), true)]) {
    testWidgets('avatar ring is 96 on phones and 96 x cardScale on tablets: $size', (tester) async {
      debugKinoraPhoneLayoutOverride = true;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final provider = _FakeProvider([
        for (var i = 0; i < 3; i++)
          Profile.local(id: 'p$i', displayName: 'Profile $i', createdAt: DateTime(2026, 1, 1 + i)),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: PhoneProfilePicker(
            provider: provider,
            loading: false,
            switchingId: null,
            canGoBack: false,
            onBack: () {},
            onSelect: (_) {},
            onAdd: () {},
            onEdit: (_) {},
            emptyState: const SizedBox(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getSize(find.byType(KAvatarRing).first).width, tablet ? 96 * KTablet.cardScale : 96);
    });
  }

  for (final size in const [Size(412, 915), Size(360, 640)]) {
    testWidgets('backdrop fills the screen and the end of the list clears the bottom inset at $size', (tester) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.viewPadding = const FakeViewPadding(top: 96, bottom: 96);
      tester.view.padding = const FakeViewPadding(top: 96, bottom: 96);
      addTearDown(tester.view.reset);

      final provider = _FakeProvider([
        for (var i = 0; i < 6; i++)
          Profile.local(id: 'p$i', displayName: 'Profile $i', createdAt: DateTime(2026, 1, 1 + i)),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: PhoneProfilePicker(
            provider: provider,
            loading: false,
            switchingId: null,
            canGoBack: true,
            onBack: () {},
            onSelect: (_) {},
            onAdd: () {},
            onEdit: (_) {},
            emptyState: const SizedBox(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final backdrop = find.ancestor(
        of: find.byKey(const ValueKey('profile-picker-backdrop')),
        matching: find.byType(RepaintBoundary),
      );
      expect(backdrop, findsWidgets);
      final box = tester.getRect(backdrop.first);
      expect(box.top, lessThanOrEqualTo(0));
      expect(box.bottom, greaterThanOrEqualTo(size.height));
      expect(box.left, lessThanOrEqualTo(0));
      expect(box.right, greaterThanOrEqualTo(size.width));

      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
      await tester.pump();
      final edit = tester.getRect(find.text(t.profiles.editProfiles));
      expect(edit.bottom, lessThanOrEqualTo(size.height - 48));
      expect(tester.getRect(find.byType(Scrollable).first).bottom, size.height);
      expect(tester.takeException(), isNull);
    });
  }
}
