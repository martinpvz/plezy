import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/system_caption_style.dart';

import '../test_helpers/prefs.dart';

SystemCaptionStyleService _service(Future<Object?> Function() fetch, {Duration? timeout}) =>
    SystemCaptionStyleService(fetch: fetch, supported: true, timeout: timeout ?? const Duration(milliseconds: 50));

void main() {
  late SettingsService settings;
  const yellowOnBlue = SystemCaptionStyle(
    textScale: 1.5,
    textColor: 0xFFFFFF00,
    backgroundColor: 0x800000FF,
    edge: SystemCaptionEdge.outline,
    edgeColor: 0xFFFF0000,
  );

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
    addTearDown(() => SystemCaptionStyleService.debugSetInstance(SystemCaptionStyleService()));
  });

  group('SystemCaptionStyle.fromChannel', () {
    test('reads each part and keeps unset ones null', () {
      final style = SystemCaptionStyle.fromChannel({'textColor': -256, 'edge': 'shadow'})!;
      expect(style.textColor, 0xFFFFFF00, reason: 'a signed 32-bit ARGB from Android');
      expect(style.edge, SystemCaptionEdge.shadow);
      expect(style.textScale, isNull);
      expect(style.backgroundColor, isNull);
      expect(style.edgeColor, isNull);
    });

    test('no style, an empty or a malformed reply is no style', () {
      expect(SystemCaptionStyle.fromChannel(null), isNull);
      expect(SystemCaptionStyle.fromChannel(<String, Object?>{}), isNull);
      expect(SystemCaptionStyle.fromChannel('x'), isNull);
      expect(SystemCaptionStyle.fromChannel({'textScale': 'big', 'edge': 'glow', 'textColor': 'red'}), isNull);
      expect(SystemCaptionStyle.fromChannel({'textScale': 0.0}), isNull);
      expect(SystemCaptionStyle.fromChannel({'textScale': double.nan}), isNull);
    });
  });

  group('EffectiveSubtitleStyle', () {
    test('without a system style the settings are today\'s values', () {
      final style = EffectiveSubtitleStyle.resolve(settings, null);
      expect(style.followsSystem, isFalse);
      expect(style.fontSize, 38);
      expect(style.textColor, '#FFFFFF');
      expect(style.borderSize, 3);
      expect(style.borderColor, '#000000');
      expect(style.backgroundColor, '#000000');
      expect(style.backgroundOpacity, 0);
      expect(style.position, 100);
    });

    test('an untouched profile follows every part the system sets', () {
      final style = EffectiveSubtitleStyle.resolve(settings, yellowOnBlue);
      expect(style.followsSystem, isTrue);
      expect(style.fontSize, 57, reason: 'the default 38 at 1.5 times');
      expect(style.textColor, '#FFFF00');
      expect(style.backgroundColor, '#0000FF');
      expect(style.backgroundOpacity, 50);
      expect(style.borderSize, 3);
      expect(style.borderColor, '#FF0000');
      expect(style.position, 100, reason: 'the system has no placement');
    });

    test('a part the system leaves unset keeps the default', () {
      final style = EffectiveSubtitleStyle.resolve(settings, const SystemCaptionStyle(textColor: 0xFF00FF00));
      expect(style.textColor, '#00FF00');
      expect(style.fontSize, 38);
      expect(style.borderSize, 3);
      expect(style.borderColor, '#000000');
      expect(style.backgroundColor, '#000000');
      expect(style.backgroundOpacity, 0);
    });

    test('edges: none draws no border, outline the default one, shadow a thin one', () {
      EffectiveSubtitleStyle edge(SystemCaptionEdge e) =>
          EffectiveSubtitleStyle.resolve(settings, SystemCaptionStyle(edge: e));
      expect(edge(SystemCaptionEdge.none).borderSize, 0);
      expect(edge(SystemCaptionEdge.outline).borderSize, 3);
      expect(edge(SystemCaptionEdge.shadow).borderSize, 2);
    });

    test('size scales from the default and stays within the settings range', () {
      int size(double scale) => EffectiveSubtitleStyle.resolve(settings, SystemCaptionStyle(textScale: scale)).fontSize;
      expect(size(1.0), 38);
      expect(size(0.5), 19);
      expect(size(0.1), 10);
      expect(size(4.0), 80);
    });

    test('a fully transparent system background draws no box', () {
      final style = EffectiveSubtitleStyle.resolve(settings, const SystemCaptionStyle(backgroundColor: 0x00FF0000));
      expect(style.backgroundOpacity, 0);
    });

    test('an empty system style changes nothing', () {
      expect(EffectiveSubtitleStyle.resolve(settings, const SystemCaptionStyle()).followsSystem, isFalse);
    });

    test('any look setting changed in Kinora makes Kinora\'s settings win', () async {
      final changes = <(Pref<Object?>, Object)>[
        (SettingsService.subtitleFontSize, 44),
        (SettingsService.subtitleTextColor, '#00FF00'),
        (SettingsService.subtitleBorderSize, 1),
        (SettingsService.subtitleBorderColor, '#123456'),
        (SettingsService.subtitleBackgroundColor, '#654321'),
        (SettingsService.subtitleBackgroundOpacity, 40),
        (SettingsService.subtitleBold, true),
        (SettingsService.subtitleItalic, true),
      ];
      expect(changes.length, EffectiveSubtitleStyle.lookPrefs.length);
      for (final (pref, value) in changes) {
        await settings.write(pref, value);
        final style = EffectiveSubtitleStyle.resolve(settings, yellowOnBlue);
        expect(style.followsSystem, isFalse, reason: pref.key);
        expect(EffectiveSubtitleStyle.isCustomised(settings), isTrue, reason: pref.key);
        await settings.reset(pref);
        expect(
          EffectiveSubtitleStyle.resolve(settings, yellowOnBlue).followsSystem,
          isTrue,
          reason: 'reset ${pref.key}',
        );
      }
    });

    test('a customised look keeps every setting as stored, system style or not', () async {
      await settings.write(SettingsService.subtitleFontSize, 50);
      expect(EffectiveSubtitleStyle.resolve(settings, yellowOnBlue), EffectiveSubtitleStyle.resolve(settings, null));
    });

    test('writing a setting back to its default (any case of a colour) follows the system again', () async {
      await settings.write(SettingsService.subtitleTextColor, '#00FF00');
      expect(EffectiveSubtitleStyle.resolve(settings, yellowOnBlue).followsSystem, isFalse);
      await settings.write(SettingsService.subtitleTextColor, '#ffffff');
      expect(EffectiveSubtitleStyle.resolve(settings, yellowOnBlue).followsSystem, isTrue);
    });

    test('placement and technical settings are not part of the look', () async {
      await settings.write(SettingsService.subAssOverride, SubAssOverride.force);
      await settings.write(SettingsService.subtitleUseMargins, false);
      await settings.write(SettingsService.subtitleAnchorToScreen, true);
      expect(EffectiveSubtitleStyle.resolve(settings, yellowOnBlue).followsSystem, isTrue);
    });

    test('a profile or backup that stored a look is a customised look', () async {
      resetSharedPreferencesForTest(initialAsync: {'subtitle_font_size': 52});
      SettingsService.resetForTesting();
      final restored = await SettingsService.getInstance();
      final style = EffectiveSubtitleStyle.resolve(restored, yellowOnBlue);
      expect(style.followsSystem, isFalse);
      expect(style.fontSize, 52);
    });
  });

  group('SystemCaptionStyleService', () {
    test('reads lazily, only when asked', () async {
      var calls = 0;
      final service = _service(() async {
        calls++;
        return {'textScale': 1.25};
      });
      expect(calls, 0);
      expect(service.current, isNull);
      expect((await service.refresh())!.textScale, 1.25);
      expect(service.current!.textScale, 1.25);
      expect(calls, 1);
    });

    test('concurrent refreshes share one read and a later one asks again (a changed system style)', () async {
      var calls = 0;
      final service = _service(() async => {'textScale': 1.0 + ++calls});
      await Future.wait([service.refresh(), service.refresh()]);
      expect(calls, 1);
      expect((await service.refresh())!.textScale, 3.0);
    });

    test('a failing channel is no style and today\'s values', () async {
      for (final fetch in <Future<Object?> Function()>[
        () async => throw StateError('no plugin'),
        () => Future.error(Exception('boom')),
        () async => 42,
      ]) {
        final service = _service(fetch);
        SystemCaptionStyleService.debugSetInstance(service);
        expect(await service.refresh(), isNull);
        expect(await EffectiveSubtitleStyle.refreshed(settings), EffectiveSubtitleStyle.resolve(settings, null));
        expect(EffectiveSubtitleStyle.current(settings).fontSize, 38);
      }
    });

    test('a channel that never answers is bounded and no style', () async {
      final never = Completer<Object?>();
      final service = _service(() => never.future, timeout: const Duration(milliseconds: 30));
      final watch = Stopwatch()..start();
      expect(await service.refresh(), isNull);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });

    test('a failure after a style forgets the style', () async {
      var fail = false;
      final service = _service(() async => fail ? throw StateError('gone') : {'textScale': 2.0});
      expect(await service.refresh(), isNotNull);
      fail = true;
      expect(await service.refresh(), isNull);
      expect(service.current, isNull);
    });

    test('an unsupported platform never touches the channel', () async {
      var calls = 0;
      final service = SystemCaptionStyleService(
        supported: false,
        fetch: () async {
          calls++;
          return {'textScale': 2.0};
        },
      );
      expect(await service.refresh(), isNull);
      expect(calls, 0);
    });
  });

  group('both backends', () {
    test(
      'mpv (refreshed at open) and ExoPlayer (current) read one style, and the lift keeps the viewer\'s position',
      () async {
        SystemCaptionStyleService.debugSetInstance(_service(() async => {'textScale': 1.5, 'textColor': 0xFFFFFF00}));
        final mpv = await EffectiveSubtitleStyle.refreshed(settings);
        final exo = EffectiveSubtitleStyle.current(settings);
        expect(exo, mpv);
        expect(mpv.followsSystem, isTrue);
        expect(mpv.position, settings.read(SettingsService.subtitlePosition));

        // Moving the subtitles is not customising their look: the system's stays, at the new place.
        await settings.write(SettingsService.subtitlePosition, 80);
        final moved = await EffectiveSubtitleStyle.refreshed(settings);
        expect(moved.followsSystem, isTrue);
        expect(moved.fontSize, 57);
        expect(moved.position, 80);
        expect(EffectiveSubtitleStyle.current(settings), moved);

        // The viewer customises: both fall back to Kinora's settings together, nothing is left over.
        await settings.write(SettingsService.subtitleBold, true);
        final mpvAfter = await EffectiveSubtitleStyle.refreshed(settings);
        final exoAfter = EffectiveSubtitleStyle.current(settings);
        expect(exoAfter, mpvAfter);
        expect(mpvAfter.followsSystem, isFalse);
        expect(mpvAfter.position, 80);
        expect(mpvAfter.fontSize, 38);
      },
    );
  });
}
