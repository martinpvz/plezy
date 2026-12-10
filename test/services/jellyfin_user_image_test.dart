import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/media/media_browser_dialect.dart';
import 'package:plezy/services/jellyfin_user_image.dart';

JellyfinConnection _connection({List<String>? baseUrls}) => JellyfinConnection(
  id: 'jf',
  baseUrl: 'https://one.example.com',
  baseUrls: baseUrls,
  serverName: 'Casa',
  serverMachineId: 'machine',
  userId: 'user id/1',
  userName: 'ana',
  accessToken: 'secret-token',
  deviceId: 'device-1',
  dialect: MediaBrowserDialect.jellyfin,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final png = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3, 250, 251, 252]);

  test('POSTs the base64 body to /Users/{id}/Images/Primary with the image type and the auth headers', () async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return http.Response('', 204);
    });
    await uploadJellyfinUserImage(_connection(), png, client: client);

    expect(seen.method, 'POST');
    expect(seen.url.toString(), 'https://one.example.com/Users/user%20id%2F1/Images/Primary');
    expect(seen.headers['Content-Type'], startsWith('image/png'));
    expect(seen.headers['X-Emby-Token'], 'secret-token');
    expect(seen.headers['Authorization'], startsWith('MediaBrowser '));
    expect(seen.headers['Authorization'], contains('Token="secret-token"'));
    expect(seen.body, base64Encode(png));
  });

  test('a rejecting server throws (the caller keeps the local avatar)', () async {
    final client = MockClient((_) async => http.Response('nope', 403));
    await expectLater(
      uploadJellyfinUserImage(_connection(), png, client: client),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('a transport error falls through to the next endpoint of the same server', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (request.url.host == 'one.example.com') throw http.ClientException('down');
      return http.Response('', 204);
    });
    await uploadJellyfinUserImage(
      _connection(baseUrls: ['https://one.example.com', 'https://two.example.com']),
      png,
      client: client,
    );
    expect(hosts, ['one.example.com', 'two.example.com']);
  });

  test('every endpoint down: the transport error surfaces', () async {
    final client = MockClient((_) async => throw http.ClientException('down'));
    await expectLater(
      uploadJellyfinUserImage(_connection(), png, client: client),
      throwsA(isA<http.ClientException>()),
    );
  });
}
