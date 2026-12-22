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
  /// A device nobody ever set a style on reports one all the same, the system's own (the `.default` domain).
  /// Following that would change every subtitle, so, as on Android: the look counts when it differs from the
  /// system's own, and then whole; the text size counts when it differs, on its own. With neither the reply is
  /// nil and the app looks as it always did. Each part's "video override" switch, on by default, is not asked:
  /// the files' text subtitles bring no style of their own to prefer.
  /// Text and background colours are ARGB ints (opacity in the alpha byte); edges: none, outline (uniform) and
  /// shadow (raised, depressed, drop shadow). Read when Dart asks, never observed: a change shows the next time
  /// a video opens.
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

    private struct Look: Equatable {
      let text: Int?
      let background: Int?
      let edge: MACaptionAppearanceTextEdgeStyle

      init(_ domain: MACaptionAppearanceDomain) {
        text = SystemCaptionStylePlugin.argb(MACaptionAppearanceCopyForegroundColor(domain, nil).takeRetainedValue(), opacity: 1)
        background = SystemCaptionStylePlugin.argb(
          MACaptionAppearanceCopyBackgroundColor(domain, nil).takeRetainedValue(),
          opacity: MACaptionAppearanceGetBackgroundOpacity(domain, nil))
        edge = MACaptionAppearanceGetTextEdgeStyle(domain, nil)
      }
    }

    private static func style() -> [String: Any]? {
      var style = [String: Any]()

      let scale = MACaptionAppearanceGetRelativeCharacterSize(.user, nil)
      let ownScale = MACaptionAppearanceGetRelativeCharacterSize(.default, nil)
      if scale.isFinite, scale > 0, abs(scale - ownScale) > 0.001 { style["textScale"] = Double(scale) }

      let look = Look(.user)
      if look != Look(.default) {
        if let text = look.text { style["textColor"] = text }
        if let background = look.background { style["backgroundColor"] = background }
        switch look.edge {
        case .none: style["edge"] = "none"
        case .uniform: style["edge"] = "outline"
        case .raised, .depressed, .dropShadow: style["edge"] = "shadow"
        default: break
        }
      }
      return style.isEmpty ? nil : style
    }

    /// `color` in sRGB at `opacity` as ARGB, alpha in the top byte; nil for a colour sRGB can't hold.
    fileprivate static func argb(_ color: CGColor, opacity: CGFloat) -> Int? {
      guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
        let converted = color.converted(to: sRGB, intent: .defaultIntent, options: nil),
        let parts = converted.components, parts.count >= 3
      else { return nil }
      func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
      return byte(opacity * converted.alpha) << 24 | byte(parts[0]) << 16 | byte(parts[1]) << 8 | byte(parts[2])
    }
  }
#endif
