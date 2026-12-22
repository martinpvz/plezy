#if os(iOS) || os(macOS)
  import CoreGraphics
  import MediaAccessibility
  #if os(macOS)
    import FlutterMacOS
  #else
    import Flutter
  #endif

  /// Answers `com.plezy/caption_style` on iOS, iPadOS and macOS: the Subtitles & Captioning style
  /// the user chose in System Settings, for the subtitles' default look (lib/services/system_caption_style.dart).
  ///
  /// MediaAccessibility reports each setting with a behavior: `.useValue` where the user chose it,
  /// `.useContentIfAvailable` where the content (or the app) decides, which is every part of a
  /// device nobody touched. A part is reported only for `.useValue`; with no part chosen the reply
  /// is nil, the app looks as it always did. Text and background colours are ARGB ints (opacity in
  /// the alpha byte); edges: none, outline (uniform) and shadow (raised, depressed, drop shadow).
  /// Read when Dart asks, never observed: a change shows the next time a video opens.
  final class SystemCaptionStylePlugin: NSObject, FlutterPlugin {
    static func register(with registrar: FlutterPluginRegistrar) {
      #if os(macOS)
        let messenger = registrar.messenger
      #else
        let messenger = registrar.messenger()
      #endif
      let channel = FlutterMethodChannel(name: "com.plezy/caption_style", binaryMessenger: messenger)
      registrar.addMethodCallDelegate(SystemCaptionStylePlugin(), channel: channel)
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
      switch call.method {
      case "getStyle":
        result(Self.style())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    private static func style() -> [String: Any]? {
      var style = [String: Any]()
      var behavior = MACaptionAppearanceBehavior.useContentIfAvailable

      let scale = MACaptionAppearanceGetRelativeCharacterSize(.user, &behavior)
      if behavior == .useValue, scale.isFinite, scale > 0 { style["textScale"] = Double(scale) }

      let text = MACaptionAppearanceCopyForegroundColor(.user, &behavior).takeRetainedValue()
      if behavior == .useValue, let argb = argb(text, opacity: 1) { style["textColor"] = argb }

      let background = MACaptionAppearanceCopyBackgroundColor(.user, &behavior).takeRetainedValue()
      let backgroundChosen = behavior == .useValue
      let opacity = MACaptionAppearanceGetBackgroundOpacity(.user, &behavior)
      if backgroundChosen || behavior == .useValue,
        let argb = argb(background, opacity: behavior == .useValue ? opacity : 1)
      {
        style["backgroundColor"] = argb
      }

      let edge = MACaptionAppearanceGetTextEdgeStyle(.user, &behavior)
      if behavior == .useValue {
        switch edge {
        case .none: style["edge"] = "none"
        case .uniform: style["edge"] = "outline"
        case .raised, .depressed, .dropShadow: style["edge"] = "shadow"
        default: break
        }
      }
      return style.isEmpty ? nil : style
    }

    /// `color` in sRGB at `opacity` as ARGB, alpha in the top byte; nil for a colour sRGB can't hold.
    private static func argb(_ color: CGColor, opacity: CGFloat) -> Int? {
      guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
        let converted = color.converted(to: sRGB, intent: .defaultIntent, options: nil),
        let parts = converted.components, parts.count >= 3
      else { return nil }
      func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
      return byte(opacity * converted.alpha) << 24 | byte(parts[0]) << 16 | byte(parts[1]) << 8 | byte(parts[2])
    }
  }
#endif
