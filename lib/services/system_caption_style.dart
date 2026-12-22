import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/app_logger.dart';
import 'settings_service.dart';

/// How the system draws the edge of a caption.
enum SystemCaptionEdge { none, outline, shadow }

/// The caption style the system (Android's Captions settings, iOS/macOS
/// Subtitles & Captioning) asks apps to draw, with every part the user left
/// unset kept `null`. Colours are ARGB ints, alpha in the top byte.
///
/// The platform reports a style only when the user really set one up (see
/// `SystemCaptionStyleMapper.kt` and `SystemCaptionStylePlugin.swift`): a
/// device where nobody touched the captions settings reports none, so it looks
/// exactly as before.
@immutable
class SystemCaptionStyle {
  const SystemCaptionStyle({this.textScale, this.textColor, this.backgroundColor, this.edge, this.edgeColor});

  /// The caption size relative to the default (1.0).
  final double? textScale;
  final int? textColor;
  final int? backgroundColor;
  final SystemCaptionEdge? edge;
  final int? edgeColor;

  bool get isEmpty =>
      textScale == null && textColor == null && backgroundColor == null && edge == null && edgeColor == null;

  /// The style a channel reply describes; `null` for no style, an empty or a
  /// malformed reply, never an exception.
  static SystemCaptionStyle? fromChannel(Object? raw) {
    if (raw is! Map) return null;
    int? color(Object? v) => v is int ? v & 0xFFFFFFFF : null;
    final scale = raw['textScale'];
    final style = SystemCaptionStyle(
      textScale: scale is num && scale.isFinite && scale > 0 ? scale.toDouble() : null,
      textColor: color(raw['textColor']),
      backgroundColor: color(raw['backgroundColor']),
      edge: switch (raw['edge']) {
        'none' => SystemCaptionEdge.none,
        'outline' => SystemCaptionEdge.outline,
        'shadow' => SystemCaptionEdge.shadow,
        _ => null,
      },
      edgeColor: color(raw['edgeColor']),
    );
    return style.isEmpty ? null : style;
  }

  @override
  bool operator ==(Object other) =>
      other is SystemCaptionStyle &&
      other.textScale == textScale &&
      other.textColor == textColor &&
      other.backgroundColor == backgroundColor &&
      other.edge == edge &&
      other.edgeColor == edgeColor;

  @override
  int get hashCode => Object.hash(textScale, textColor, backgroundColor, edge, edgeColor);

  @override
  String toString() =>
      'SystemCaptionStyle(scale: $textScale, text: $textColor, background: $backgroundColor, edge: $edge, edgeColor: $edgeColor)';
}

/// Reads the system's caption style from the platform, lazily: nothing runs at
/// startup, the player and the subtitle styling page call [refresh] when they
/// first need it. A read is bounded by [timeout] and any failure (no plugin,
/// error, timeout) means "no system style" ([current] `null`), never an
/// exception or a held-up video.
///
/// Android, iOS and macOS have a system style; elsewhere [refresh] does not
/// touch a channel. A change of the system's style while the app runs shows at
/// the next [refresh], i.e. the next time a video opens.
class SystemCaptionStyleService {
  SystemCaptionStyleService({
    Future<Object?> Function()? fetch,
    this.timeout = const Duration(milliseconds: 700),
    bool? supported,
  }) : _fetch = fetch ?? _channelFetch,
       supported = supported ?? (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static SystemCaptionStyleService instance = SystemCaptionStyleService();

  @visibleForTesting
  static void debugSetInstance(SystemCaptionStyleService service) => instance = service;

  static const _channel = MethodChannel('com.plezy/caption_style');
  static Future<Object?> _channelFetch() => _channel.invokeMethod<Object?>('getStyle');

  final Future<Object?> Function() _fetch;
  final Duration timeout;

  /// Whether this platform has a system caption style at all.
  final bool supported;

  final ValueNotifier<SystemCaptionStyle?> _current = ValueNotifier(null);
  Future<SystemCaptionStyle?>? _inFlight;

  /// The style as of the last [refresh]; `null` before one, or when there is none.
  ValueListenable<SystemCaptionStyle?> get listenable => _current;
  SystemCaptionStyle? get current => _current.value;

  /// Asks the platform for its style again. Concurrent calls share one read.
  Future<SystemCaptionStyle?> refresh() {
    if (!supported) return Future.value(null);
    return _inFlight ??= _read().whenComplete(() => _inFlight = null);
  }

  Future<SystemCaptionStyle?> _read() async {
    SystemCaptionStyle? style;
    try {
      style = SystemCaptionStyle.fromChannel(await _fetch().timeout(timeout));
    } catch (e) {
      appLogger.d('SystemCaptionStyle: none ($e)');
    }
    _current.value = style;
    return style;
  }

  /// Forgets what was read (tests).
  @visibleForTesting
  void clear() => _current.value = null;
}

/// The subtitle look in force: the system's caption style while the viewer has
/// not changed any subtitle look setting in Kinora, Kinora's own settings from
/// the first change on. Both player backends are fed from one of these, so
/// mpv, ExoPlayer, the controls' lift and the settings page agree.
///
/// Rules:
///  * "Customised" is any look setting whose value differs from its default
///    ([isCustomised]); resetting a setting to its default (or "Reset
///    settings") therefore goes back to following the system. A restored
///    backup or imported profile counts through the values it stored.
///  * Following the system, each part it sets replaces Kinora's default; a
///    part it leaves unset keeps the default. Placement ([position]), bold and
///    italic, which the system style has no part for, stay Kinora's.
///  * Size: the default size scaled by the system's caption size. Edge: none
///    is no border, outline is the default border (in the edge colour when the
///    system sets one), raised/depressed/drop shadow, which mpv's and
///    ExoPlayer's styling here have no counterpart for, draw as a thin
///    border. Text alpha is not carried; the background's is its opacity.
@immutable
class EffectiveSubtitleStyle {
  const EffectiveSubtitleStyle({
    required this.fontSize,
    required this.textColor,
    required this.borderSize,
    required this.borderColor,
    required this.backgroundColor,
    required this.backgroundOpacity,
    required this.bold,
    required this.italic,
    required this.position,
    required this.followsSystem,
  });

  final int fontSize;

  /// `#RRGGBB` (or whatever the viewer stored) for the text.
  final String textColor;
  final int borderSize;
  final String borderColor;
  final String backgroundColor;

  /// 0–100.
  final int backgroundOpacity;
  final bool bold;
  final bool italic;

  /// mpv's `sub-pos`, 0–150; the viewer's own, the system has no placement.
  final int position;

  /// Whether [system] shaped this style.
  final bool followsSystem;

  /// The subtitle look settings: those the system style stands in for, and the
  /// placement setting of the same page.
  static List<Pref<Object?>> get lookPrefs => [
    SettingsService.subtitleFontSize,
    SettingsService.subtitleTextColor,
    SettingsService.subtitleBorderSize,
    SettingsService.subtitleBorderColor,
    SettingsService.subtitleBackgroundColor,
    SettingsService.subtitleBackgroundOpacity,
    SettingsService.subtitleBold,
    SettingsService.subtitleItalic,
    SettingsService.subtitlePosition,
  ];

  /// Whether the viewer has changed any subtitle look setting.
  static bool isCustomised(SettingsService settings) {
    for (final pref in lookPrefs) {
      final value = settings.read(pref);
      final fallback = pref.resolvedDefault;
      if (value is String && fallback is String ? value.toUpperCase() != fallback.toUpperCase() : value != fallback) {
        return true;
      }
    }
    return false;
  }

  /// Kinora's settings, or the system's style over their defaults when
  /// [system] is given and nothing is customised.
  factory EffectiveSubtitleStyle.resolve(SettingsService settings, SystemCaptionStyle? system) {
    final own = EffectiveSubtitleStyle(
      fontSize: settings.read(SettingsService.subtitleFontSize),
      textColor: settings.read(SettingsService.subtitleTextColor),
      borderSize: settings.read(SettingsService.subtitleBorderSize),
      borderColor: settings.read(SettingsService.subtitleBorderColor),
      backgroundColor: settings.read(SettingsService.subtitleBackgroundColor),
      backgroundOpacity: settings.read(SettingsService.subtitleBackgroundOpacity),
      bold: settings.read(SettingsService.subtitleBold),
      italic: settings.read(SettingsService.subtitleItalic),
      position: settings.read(SettingsService.subtitlePosition),
      followsSystem: false,
    );
    if (system == null || system.isEmpty || isCustomised(settings)) return own;
    return own.drawnAs(system);
  }

  /// [this] with each part [system] sets in its place (see the class notes).
  EffectiveSubtitleStyle drawnAs(SystemCaptionStyle system) {
    String rgb(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final scale = system.textScale;
    final background = system.backgroundColor;
    final edge = system.edge;
    return EffectiveSubtitleStyle(
      fontSize: scale == null ? fontSize : (fontSize * scale).round().clamp(10, 80),
      textColor: system.textColor == null ? textColor : rgb(system.textColor!),
      borderSize: switch (edge) {
        null => borderSize,
        SystemCaptionEdge.none => 0,
        SystemCaptionEdge.outline => borderSize,
        SystemCaptionEdge.shadow => borderSize.clamp(0, 2),
      },
      borderColor: system.edgeColor == null ? borderColor : rgb(system.edgeColor!),
      backgroundColor: background == null ? backgroundColor : rgb(background),
      backgroundOpacity: background == null ? backgroundOpacity : (((background >> 24) & 0xFF) * 100 / 255).round(),
      bold: bold,
      italic: italic,
      position: position,
      followsSystem: true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EffectiveSubtitleStyle &&
      other.fontSize == fontSize &&
      other.textColor == textColor &&
      other.borderSize == borderSize &&
      other.borderColor == borderColor &&
      other.backgroundColor == backgroundColor &&
      other.backgroundOpacity == backgroundOpacity &&
      other.bold == bold &&
      other.italic == italic &&
      other.position == position &&
      other.followsSystem == followsSystem;

  @override
  int get hashCode => Object.hash(
    fontSize,
    textColor,
    borderSize,
    borderColor,
    backgroundColor,
    backgroundOpacity,
    bold,
    italic,
    position,
    followsSystem,
  );

  /// The style in force now, from the last system read ([SystemCaptionStyleService.current]).
  static EffectiveSubtitleStyle current(SettingsService settings) =>
      EffectiveSubtitleStyle.resolve(settings, SystemCaptionStyleService.instance.current);

  /// As [current], after reading the system's style again (bounded; a failed
  /// read is no style).
  static Future<EffectiveSubtitleStyle> refreshed(SettingsService settings) async {
    final system = await SystemCaptionStyleService.instance.refresh();
    return EffectiveSubtitleStyle.resolve(settings, system);
  }
}
