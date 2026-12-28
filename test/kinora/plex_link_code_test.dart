import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/kinora/loader.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/onboarding/plex_link_code.dart';
import 'package:plezy/kinora/tv/tv_button.dart';
import 'package:plezy/services/plex_auth_service.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Hands out short plex.tv/link PINs and resolves each claim from the test.
class _LinkPlexAuthService extends PlexAuthService {
  _LinkPlexAuthService()
    : super.forTesting(http: MediaServerHttpClient(client: MockClient((_) async => http.Response('{}', 200))));

  final strongFlags = <bool>[];
  final claims = <Completer<String?>>[];

  @override
  Future<Map<String, dynamic>> createPin({bool strong = true}) async {
    strongFlags.add(strong);
    return <String, dynamic>{'id': strongFlags.length, 'code': 'k7${strongFlags.length}q'};
  }

  @override
  Future<String?> pollPinUntilClaimed(
    int pinId, {
    Duration timeout = const Duration(minutes: 2),
    bool Function()? shouldCancel,
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 5),
  }) {
    final claim = Completer<String?>();
    claims.add(claim);
    return claim.future;
  }
}

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  testWidgets('shows a short link code, refreshes it on expiry and hands over the token', (tester) async {
    final service = _LinkPlexAuthService();
    final tokens = <String>[];
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KPlexLinkCode(
                serviceFactory: () async => service,
                onTokenReceived: (token) async => tokens.add(token),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(service.strongFlags, [false], reason: 'plex.tv/link takes the short 4-character code');
    for (final char in ['K', '7', '1', 'Q']) {
      expect(find.text(char), findsOneWidget);
    }
    expect(find.text(t.welcome.openPlexLink), findsOneWidget);
    expect(find.text(t.welcome.copyCode), findsOneWidget);

    // An unclaimed code that expires is replaced instead of left dead.
    service.claims.single.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.strongFlags, [false, false]);
    expect(find.text('2'), findsOneWidget);

    service.claims.last.complete('TOKEN');
    await tester.pump();
    expect(tokens, ['TOKEN']);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stops renewing an expired PIN after 3 times and offers "Código nuevo"', (tester) async {
    final service = _LinkPlexAuthService();
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KPlexLinkCode(serviceFactory: () async => service, onTokenReceived: (_) async {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.strongFlags.length, 1);
    for (var i = 0; i < 3; i++) {
      service.claims.last.complete(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(service.strongFlags.length, 4, reason: 'the first PIN and three automatic renewals');
    // The fourth expiry does not create a fifth PIN.
    service.claims.last.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.strongFlags.length, 4);
    expect(find.text(t.welcome.newCode), findsOneWidget);

    await tester.tap(find.text(t.welcome.newCode));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.strongFlags.length, 5);
    expect(find.text(t.welcome.newCode), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('TV: an expired code shows the expired message, no spinner, and focuses "new code"', (tester) async {
    final service = _LinkPlexAuthService();
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KPlexLinkCode(tv: true, serviceFactory: () async => service, onTokenReceived: (_) async {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 4; i++) {
      service.claims.last.complete(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(service.strongFlags.length, 4);
    expect(find.byKey(const ValueKey('ktv-plex-expired')), findsOneWidget);
    expect(find.text(t.welcome.plexCodeExpired), findsOneWidget);
    expect(find.byType(KLoader), findsNothing);
    expect(find.text(t.welcome.waitingConfirmation), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'KPlexLinkCode.new');

    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<void> pumpTv(WidgetTester tester, _LinkPlexAuthService service, {VoidCallback? onUp}) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: KPlexLinkCode(
                tv: true,
                tvFocusNode: node,
                onTvUp: onUp,
                serviceFactory: () async => service,
                onTokenReceived: (_) async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    node.requestFocus();
    await tester.pump();
  }

  testWidgets('TV: the card holds the QR, the code and one button; Up leaves it', (tester) async {
    final service = _LinkPlexAuthService();
    var ups = 0;
    await pumpTv(tester, service, onUp: () => ups++);

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byType(KTvButton), findsOneWidget);
    for (final char in ['K', '7', '1', 'Q']) {
      expect(find.text(char), findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(ups, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('TV: a new code keeps the QR and the card height, also once expired', (tester) async {
    final service = _LinkPlexAuthService();
    await pumpTv(tester, service);
    final height = tester.getSize(find.byType(KPlexLinkCode)).height;

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.strongFlags.length, 2);

    for (var i = 0; i < 4; i++) {
      service.claims.last.complete(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byKey(const ValueKey('ktv-plex-expired')), findsOneWidget);
    expect(find.byType(KTvButton), findsOneWidget);
    expect(tester.getSize(find.byType(KPlexLinkCode)).height, height);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
