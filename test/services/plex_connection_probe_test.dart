import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/plex_client.dart';

/// The connection probe's budgets: the short race budget bounds *reaching* the
/// server, a server that was reached gets the longer answer budget.
void main() {
  Future<HttpServer> start(Future<void> Function(HttpRequest request, int n) handler) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var n = 0;
    server.listen((request) async {
      await handler(request, n++);
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    return server;
  }

  String url(HttpServer s) => 'http://${s.address.host}:${s.port}';

  void ok(HttpRequest r) {
    r.response.statusCode = HttpStatus.ok;
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode({'MediaContainer': <String, dynamic>{}}));
  }

  test('a reachable server slower than the connect budget still answers', () async {
    final server = await start((r, _) async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      ok(r);
    });

    final result = await PlexClient.testConnectionWithLatency(
      url(server),
      'token',
      timeout: const Duration(milliseconds: 150),
      answerTimeout: const Duration(seconds: 3),
    );

    expect(result.success, isTrue);
    expect(result.latencyMs, greaterThanOrEqualTo(500));
  });

  test('a server that never answers fails at the answer budget', () async {
    final server = await start((r, _) async {
      await Future<void>.delayed(const Duration(seconds: 3));
    });

    final result = await PlexClient.testConnectionWithLatency(
      url(server),
      'token',
      timeout: const Duration(milliseconds: 100),
      answerTimeout: const Duration(milliseconds: 500),
    );

    expect(result.success, isFalse);
    expect(result.latencyMs, lessThan(2500));
  });

  test('an unreachable port fails at once, not at the answer budget', () async {
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final dead = url(probe);
    await probe.close(force: true);

    final result = await PlexClient.testConnectionWithLatency(
      dead,
      'token',
      timeout: const Duration(milliseconds: 200),
      answerTimeout: const Duration(seconds: 5),
    );

    expect(result.success, isFalse);
    expect(result.latencyMs, lessThan(2000));
  });

  test('503 with Retry-After is reported busy, not as a dead server', () async {
    final server = await start((r, _) async {
      r.response.statusCode = HttpStatus.serviceUnavailable;
      r.response.headers.set('Retry-After', '5');
    });

    final result = await PlexClient.testConnectionWithLatency(url(server), 'token');

    expect(result.success, isFalse);
    expect(result.busyRetryAfter, const Duration(seconds: 5));
  });

  test('a busy server is asked again after its wait and the second answer wins', () async {
    final server = await start((r, n) async {
      if (n == 0) {
        r.response.statusCode = HttpStatus.serviceUnavailable;
        r.response.headers.set('Retry-After', '1');
      } else {
        ok(r);
      }
    });

    final result = await PlexClient.testConnectionAskingAgainWhenBusy(url(server), 'token');

    expect(result.success, isTrue);
  });

  test('a plain 503 without Retry-After is not busy', () async {
    final server = await start((r, _) async {
      r.response.statusCode = HttpStatus.serviceUnavailable;
    });

    final result = await PlexClient.testConnectionWithLatency(url(server), 'token');

    expect(result.success, isFalse);
    expect(result.busyRetryAfter, isNull);
  });
}
