import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/services/connectivity_probe.dart';
import 'package:plezy/services/playback_initialization_types.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/trailer_preview.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

class _Connectivity extends ConnectivityPlatform with MockPlatformInterfaceMixin {
  _Connectivity(this.results);
  final List<ConnectivityResult> results;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => results;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();
}

class _Client implements MediaServerClient {
  _Client(this.backend, this.answer);

  @override
  final MediaBackend backend;
  final PlaybackInitializationResult Function(PlaybackInitializationOptions options) answer;
  final List<PlaybackInitializationOptions> asked = [];

  @override
  Map<String, String> get streamHeaders => const {'X-Token': 'abc'};

  @override
  Future<PlaybackInitializationResult> getPlaybackInitialization(PlaybackInitializationOptions options) async {
    asked.add(options);
    return answer(options);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaVersion _version({String codec = 'h264', String container = 'mp4', int height = 1080}) =>
    MediaVersion(id: 'v', videoCodec: codec, container: container, height: height, width: height * 16 ~/ 9);

PlaybackInitializationResult _direct(MediaVersion version, {String url = 'https://server.test/file.mp4?token=t'}) =>
    PlaybackInitializationResult(availableVersions: [version], videoUrl: url);

PlaybackInitializationResult _transcode(MediaVersion version) => PlaybackInitializationResult(
  availableVersions: [version],
  videoUrl: 'https://server.test/video/:/transcode/universal/start.m3u8?session=s',
  isTranscoding: true,
);

void main() {
  final trailerItem = testMediaItem(id: 'trailer', kind: MediaKind.clip, raw: const {'ExtraType': 'Trailer'});

  group('pick', () {
    final movie = testMediaItem(id: 'movie');
    final featurette = testMediaItem(
      id: 'featurette',
      kind: MediaKind.clip,
      durationMs: 3 * 60 * 1000,
      raw: const {'ExtraType': 'Featurette'},
    );
    final makingOf = testMediaItem(
      id: 'making-of',
      kind: MediaKind.clip,
      durationMs: 40 * 60 * 1000,
      raw: const {'ExtraType': 'BehindTheScenes'},
    );

    test('the trailer wins wherever it sits among the extras', () {
      expect(TrailerPreview.pick(movie, [featurette, trailerItem])?.id, 'trailer');
    });

    test('without a trailer the first short clip stands in; a long one never does', () {
      expect(TrailerPreview.pick(movie, [makingOf, featurette])?.id, 'featurette');
      expect(TrailerPreview.pick(movie, [makingOf]), isNull);
    });

    test('a show uses its own trailer; episodes and seasons have none', () {
      expect(TrailerPreview.pick(testMediaItem(id: 'show', kind: MediaKind.show), [trailerItem])?.id, 'trailer');
      expect(TrailerPreview.pick(testMediaItem(id: 'ep', kind: MediaKind.episode), [trailerItem]), isNull);
      expect(TrailerPreview.pick(testMediaItem(id: 'season', kind: MediaKind.season), [trailerItem]), isNull);
    });

    test('no extras, no trailer', () {
      expect(TrailerPreview.pick(movie, null), isNull);
      expect(TrailerPreview.pick(movie, const []), isNull);
    });
  });

  group('the setting', () {
    setUp(resetSharedPreferencesForTest);
    tearDown(ConnectivityProbe.resetForTesting);

    test('has three values and defaults to always', () async {
      expect(TrailerAutoplay.values, [TrailerAutoplay.always, TrailerAutoplay.wifiOnly, TrailerAutoplay.never]);
      final settings = await SettingsService.getInstance();
      expect(settings.read(SettingsService.trailerAutoplay), TrailerAutoplay.always);
      expect(await TrailerPreview.allowedNow(), isTrue);

      await settings.write(SettingsService.trailerAutoplay, TrailerAutoplay.never);
      expect(settings.read(SettingsService.trailerAutoplay), TrailerAutoplay.never);
      expect(await TrailerPreview.allowedNow(), isFalse);
    });

    test('never and always do not look at the connection', () async {
      ConnectivityPlatform.instance = _Connectivity(const [ConnectivityResult.mobile]);
      expect(await TrailerPreview.allowedNow(setting: TrailerAutoplay.always), isTrue);
      expect(await TrailerPreview.allowedNow(setting: TrailerAutoplay.never), isFalse);
    });

    test('Wi-Fi only plays on Wi-Fi or Ethernet and on nothing else', () async {
      Future<bool> on(List<ConnectivityResult> link) {
        ConnectivityPlatform.instance = _Connectivity(link);
        return TrailerPreview.allowedNow(setting: TrailerAutoplay.wifiOnly);
      }

      expect(await on(const [ConnectivityResult.wifi]), isTrue);
      expect(await on(const [ConnectivityResult.vpn, ConnectivityResult.wifi]), isTrue);
      expect(await on(const [ConnectivityResult.ethernet]), isTrue);
      expect(await on(const [ConnectivityResult.mobile]), isFalse);
      expect(await on(const [ConnectivityResult.none]), isFalse);
      expect(await on(const [ConnectivityResult.other]), isFalse, reason: 'unknown is not vouched for');
    });
  });

  group('directPlayable', () {
    test('an ordinary H.264 MP4 up to 1080p plays as it is', () {
      expect(TrailerPreview.directPlayable(_version(), applePlayer: false), isTrue);
      expect(TrailerPreview.directPlayable(_version(), applePlayer: true), isTrue);
      expect(TrailerPreview.directPlayable(_version(container: 'mov,mp4,m4a,3gp,3g2,mj2'), applePlayer: true), isTrue);
    });

    test('anything above 1080p, or in a codec the inline player may not have, does not', () {
      expect(TrailerPreview.directPlayable(_version(height: 2160), applePlayer: false), isFalse);
      expect(TrailerPreview.directPlayable(_version(codec: 'mpeg2video'), applePlayer: false), isFalse);
      expect(TrailerPreview.directPlayable(_version(codec: 'vc1'), applePlayer: false), isFalse);
    });

    test('Matroska only where the player reads it', () {
      expect(TrailerPreview.directPlayable(_version(container: 'mkv'), applePlayer: false), isTrue);
      expect(TrailerPreview.directPlayable(_version(container: 'mkv'), applePlayer: true), isFalse);
      expect(TrailerPreview.directPlayable(_version(container: 'avi'), applePlayer: false), isFalse);
    });
  });

  group('resolve', () {
    test('asks through the playback negotiation, capped at 1080p, and plays a fitting file directly', () async {
      final client = _Client(MediaBackend.plex, (_) => _direct(_version()));
      final source = await TrailerPreview.resolve(client: client, trailer: trailerItem, applePlayer: false);

      expect(client.asked, hasLength(1));
      final options = client.asked.single;
      expect(options.metadata.id, 'trailer');
      expect(options.qualityPreset, TranscodeQualityPreset.p1080_8mbps);
      expect(options.qualityPreset.resolutionHeight, 1080);
      expect(options.sessionIdentifier, isNotNull);
      expect(options.transcodeSessionId, isNotNull);
      expect(options.forceTranscode, isFalse);

      expect(source!.uri.toString(), 'https://server.test/file.mp4?token=t');
      expect(source.isHls, isFalse);
      expect(source.headers, {'X-Token': 'abc'});
    });

    test('a capped transcode is taken as HLS', () async {
      final client = _Client(MediaBackend.plex, (_) => _transcode(_version(height: 2160)));
      final source = await TrailerPreview.resolve(client: client, trailer: trailerItem, applePlayer: false);
      expect(client.asked, hasLength(1));
      expect(source!.isHls, isTrue);
      expect(source.uri.path, endsWith('start.m3u8'));
    });

    test('Plex is asked to transcode a file the inline player cannot take', () async {
      final version = _version(codec: 'mpeg2video', container: 'mpegts', height: 480);
      final client = _Client(MediaBackend.plex, (o) => o.forceTranscode ? _transcode(version) : _direct(version));
      final source = await TrailerPreview.resolve(client: client, trailer: trailerItem, applePlayer: false);
      expect(client.asked.map((o) => o.forceTranscode), [false, true]);
      expect(source!.isHls, isTrue);
    });

    test('Jellyfin has no such switch: that file is skipped', () async {
      final client = _Client(MediaBackend.jellyfin, (_) => _direct(_version(codec: 'mpeg2video')));
      expect(await TrailerPreview.resolve(client: client, trailer: trailerItem, applePlayer: false), isNull);
      expect(client.asked, hasLength(1));
    });

    test('no URL, or a server error, is no trailer, never an exception', () async {
      final empty = _Client(MediaBackend.plex, (_) => PlaybackInitializationResult(availableVersions: const []));
      expect(await TrailerPreview.resolve(client: empty, trailer: trailerItem, applePlayer: false), isNull);

      final failing = _Client(MediaBackend.plex, (_) => throw StateError('offline'));
      expect(await TrailerPreview.resolve(client: failing, trailer: trailerItem, applePlayer: false), isNull);
    });
  });
}
