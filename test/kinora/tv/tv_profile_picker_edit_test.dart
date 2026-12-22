import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/onboarding/tv_profile_picker.dart';
import 'package:plezy/kinora/tv/tv_layout.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/utils/platform_detector.dart';

class _Profiles extends ChangeNotifier implements ActiveProfileProvider {
  _Profiles(this.profiles);
  @override
  final List<Profile> profiles;
  @override
  String? get activeId => profiles.first.id;
  @override
  Map<String, Connection> get connectionsById => const {};
  @override
  String? avatarUrlFor(String profileId) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String? _focus() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });
  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  testWidgets('Edit profiles entered from the Add tile still lets Up reach the profiles', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final profiles = [
      Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026)),
      Profile.local(id: 'local-kid', displayName: 'Kid', createdAt: DateTime(2026)),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: KTvProfilePicker(
          provider: _Profiles(profiles),
          loading: false,
          switchingId: null,
          canGoBack: false,
          onBack: () {},
          onSelect: (_) {},
          onAdd: () {},
          actionsFor: (_) => const [],
          emptyState: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    // Owner -> Kid -> Add profile, Down to "Edit profiles", Select.
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.arrowRight);
    expect(_focus(), 'KTvProfiles.add');
    await key(LogicalKeyboardKey.arrowDown);
    expect(_focus(), 'KTvProfiles.manage');
    await key(LogicalKeyboardKey.select);
    expect(find.text(t.profiles.doneEditing), findsOneWidget);
    await key(LogicalKeyboardKey.arrowUp);
    expect(_focus(), startsWith('KTvProfiles.local-'), reason: 'the Add tile is gone: Up must land on a profile');
  });
}
