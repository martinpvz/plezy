import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/onboarding/plex_link_code.dart';
import 'package:plezy/kinora/splash/kinora_launch_reveal.dart';
import 'package:plezy/kinora/tv/onboarding/tv_connect_view.dart';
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

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    KinoraLaunchReveal.debugReset();
    debugKinoraTvLookOverride = true;
    TvDetectionService.debugSetAppleTVOverride(true);
  });

  tearDown(() {
    debugKinoraTvLookOverride = null;
    TvDetectionService.debugReset();
  });

  void tvScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('Conectar renders the pitch, the switch and the Plex link card', (tester) async {
    tvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: KTvConnectView(
          background: const SizedBox.expand(),
          plexBuilder: (context, node, onUp) => KPlexLinkCode(
            tv: true,
            tvFocusNode: node,
            onTvUp: onUp,
            onTokenReceived: (_) async {},
            initializeService: false,
          ),
          onJellyfin: () {},
          onEmby: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KPlexLinkCode), findsOneWidget);
    expect(find.text('plex.tv/link'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Perfiles renders a ring tile per profile', (tester) async {
    tvScreen(tester);
    final owner = Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026));
    final kid = Profile.local(id: 'local-kid', displayName: 'Kid', createdAt: DateTime(2026));
    await tester.pumpWidget(
      MaterialApp(
        home: KTvProfilePicker(
          provider: _Profiles([owner, kid]),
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
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Kid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the launch reveal plays on TV', (tester) async {
    late bool will;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            will = KinoraLaunchReveal.willPlay(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(will, isTrue);
  });
}
