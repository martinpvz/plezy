import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/utils/isolate_helper.dart';
import 'package:plezy/utils/media_server_http_client.dart';

/// `deferJsonDecode` hands a large JSON body back undecoded so the caller
/// parses it once, in the isolate that also maps it.
void main() {
  final large = {
    'MediaContainer': {
      'Hub': [
        for (var i = 0; i < 2000; i++) {'title': 'Hub $i', 'key': '/hubs/$i'},
      ],
    },
  };
  final largeBytes = utf8.encode(jsonEncode(large));
  final smallBytes = utf8.encode(
    jsonEncode({
      'MediaContainer': {'size': 0},
    }),
  );

  Future<MediaServerResponse> fetch(
    List<int> body, {
    int status = 200,
    String type = 'application/json',
    bool defer = true,
  }) async {
    final client = MediaServerHttpClient(
      baseUrl: 'https://example.test/',
      client: MockClient((request) async => http.Response.bytes(body, status, headers: {'content-type': type})),
    );
    try {
      return await client.get('/hubs', deferJsonDecode: defer);
    } finally {
      client.close();
    }
  }

  test('fixture is above the inline limit', () {
    expect(largeBytes.length, greaterThanOrEqualTo(kInlineJsonProcessLimit));
  });

  test('a large JSON body comes back undecoded, bytes intact', () async {
    final r = await fetch(largeBytes);
    expect(r.isJsonDeferred, isTrue);
    expect(r.data, isNull);
    expect(r.bodyBytes, largeBytes);
  });

  test('without the flag the body is decoded as before', () async {
    final r = await fetch(largeBytes, defer: false);
    expect(r.isJsonDeferred, isFalse);
    expect(r.data, large);
  });

  test('a small JSON body is still decoded inline', () async {
    final r = await fetch(smallBytes);
    expect(r.isJsonDeferred, isFalse);
    expect(r.data, {
      'MediaContainer': {'size': 0},
    });
  });

  test('error responses are decoded so their body reaches the exception', () async {
    final r = await fetch(largeBytes, status: 500);
    expect(r.isJsonDeferred, isFalse);
    expect(r.data, isA<Map>());
  });

  test('non-JSON bodies are never deferred', () async {
    final r = await fetch(largeBytes, type: 'text/plain');
    expect(r.isJsonDeferred, isFalse);
    expect(r.data, isA<String>());
  });

  test('a deferred body is processed from its bytes', () async {
    final r = await fetch(largeBytes);
    final count = await processJsonOffThread<int, int>(bytes: r.bodyBytes, data: r.data, args: 0, process: _countHubs);
    expect(count, 2000);
  });
}

int _countHubs(dynamic decoded, int _) => ((decoded as Map)['MediaContainer']['Hub'] as List).length;
