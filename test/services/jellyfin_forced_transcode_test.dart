import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/playback_initialization_types.dart';
import 'package:plezy/utils/device_identity.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';
import '../test_helpers/media_items.dart';

JellyfinClient _client(Map<String, dynamic> playbackInfo, List<Map<String, dynamic>> bodies) {
  return JellyfinClient.forTesting(
    connection: testJellyfinConnection(
      baseUrl: 'https://jf.example.com',
      userName: 'edde',
      accessToken: 'tok',
      deviceId: 'dev',
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    ),
    httpClient: MockClient((request) async {
      if (request.url.path == '/Users/user-1/Items/item-1') {
        return jsonResponse({
          'Id': 'item-1',
          'Type': 'Movie',
          'Name': 'Movie',
          'MediaSources': [
            {
              'Id': 'src-1',
              'Container': 'mkv',
              'MediaStreams': [
                {'Index': 0, 'Type': 'Video'},
              ],
            },
          ],
        });
      }
      if (request.url.path == '/Items/item-1/PlaybackInfo') {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return jsonResponse(playbackInfo);
      }
      return http.Response('{}', 404);
    }),
  );
}

Future<PlaybackInitializationResult> _open(JellyfinClient client, {required bool forceTranscode}) =>
    client.getPlaybackInitialization(
      PlaybackInitializationOptions(
        metadata: testMediaItem(id: 'item-1', backend: MediaBackend.jellyfin, kind: MediaKind.movie, serverId: 'srv-1'),
        selectedMediaIndex: 0,
        qualityPreset: TranscodeQualityPreset.original,
        forceTranscode: forceTranscode,
      ),
    );

void main() {
  setUpAll(() => DeviceIdentityService.debugOverride(const DeviceIdentity(platform: 'Test')));
  tearDownAll(() => DeviceIdentityService.debugOverride(null));

  const transcodeReply = {
    'PlaySessionId': 'ps-1',
    'MediaSources': [
      {'Id': 'src-1', 'SupportsDirectPlay': false, 'TranscodingUrl': '/videos/item-1/master.m3u8?PlaySessionId=ps-1'},
    ],
  };

  test('a forced transcode at Original refuses direct play and follows the server\'s HLS URL', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = _client(transcodeReply, bodies);
    addTearDown(client.close);

    final result = await _open(client, forceTranscode: true);

    expect(result.isTranscoding, isTrue);
    expect(result.videoUrl, contains('master.m3u8'));
    expect(bodies.single['EnableDirectPlay'], isFalse);
    expect(bodies.single['EnableDirectStream'], isFalse);
  });

  test('a forced transcode the server answers with a direct stream fails instead of serving the file', () async {
    final client = _client({
      'MediaSources': [
        {'Id': 'src-1', 'SupportsDirectPlay': true},
      ],
    }, []);
    addTearDown(client.close);

    await expectLater(_open(client, forceTranscode: true), throwsA(isA<PlaybackException>()));
  });

  test('without the force, Original still direct plays and sends no direct-play veto', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = _client({
      'MediaSources': [
        {'Id': 'src-1', 'SupportsDirectPlay': true},
      ],
    }, bodies);
    addTearDown(client.close);

    final result = await _open(client, forceTranscode: false);

    expect(result.isTranscoding, isFalse);
    expect(bodies.single.containsKey('EnableDirectPlay'), isFalse);
  });
}
