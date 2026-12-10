import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import 'idle_gate.dart';
import 'profile_entry.dart';
import 'tokens.dart';

/// Grows Impeller's glyph atlas with Home's text before the first scroll.
///
/// Impeller keeps one glyph atlas across frames and only re-uploads it when a
/// frame draws a glyph (font, size, weight) it has not seen. Home's rows bring
/// most of their text on screen only when they are scrolled to, so the first
/// fling paid for `CreateGlyphAtlas` (a bitmap rebuild plus two Vulkan
/// allocations, ~24 ms) in a single frame. Flutter does not cull occluded
/// paint, so drawing the same glyphs for ONE frame under an opaque rect makes
/// Impeller grow the atlas then, while nothing moves, and nobody sees it.
///
/// Once per app session: [requestAfterHomeSettled] arms it, the first call
/// wins. It waits for a profile entry flight to land (or, on a normal launch,
/// [settleDelay] after Home settled), then for [KIdleGate], mounts
/// [KGlyphWarmupLayer] for one frame and removes it.
class KGlyphWarmup {
  KGlyphWarmup._();

  /// Tests leave this off so no extra layer shows up in their trees.
  @visibleForTesting
  static bool enabled = !_isFlutterTest;

  static bool get _isFlutterTest {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  /// How long Home must have been settled, on a launch without a flight.
  static const Duration settleDelay = Duration(seconds: 1);

  /// True while the warm-up block is mounted (a single frame).
  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  static bool _armed = false;

  /// Whether the warm-up has run (or is running) this session.
  static bool get done => _armed;

  /// Home has its first rows. Safe to call many times.
  static void requestAfterHomeSettled() {
    if (!enabled || _armed) return;
    _armed = true;
    unawaited(_run());
  }

  static Future<void> _run() async {
    final flight = ProfileEntryFlight.current;
    if (flight != null && !flight.finished) {
      final landed = Completer<void>();
      void check() {
        if (flight.finished && !landed.isCompleted) landed.complete();
      }

      flight.addListener(check);
      await landed.future;
      flight.removeListener(check);
    }
    await Future<void>.delayed(settleDelay);
    if (KIdleGate.instance.busy) await KIdleGate.instance.whenIdle();
    final binding = WidgetsBinding.instance;
    active.value = true;
    binding.ensureVisualUpdate();
    // Drawn by the frame that builds it; gone by the next.
    binding.addPostFrameCallback((_) {
      binding.addPostFrameCallback((_) => active.value = false);
      binding.ensureVisualUpdate();
    });
  }

  @visibleForTesting
  static void debugReset() {
    _armed = false;
    active.value = false;
  }

  /// The text styles Home's rows paint (phone sizes): section titles, card
  /// titles and captions, hero title/subtitle/chip, Top 10 labels and digits,
  /// buttons.
  static const List<TextStyle> styles = [
    KText.section,
    KText.title,
    KText.callout,
    KText.caption,
    KText.button,
    // Card title / caption (media_card).
    TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, height: 1.1, letterSpacing: -0.1),
    TextStyle(fontFamily: 'Inter', fontSize: 11, fontWeight: FontWeight.w500, height: 1.1),
    // Card overlays: title on wide cards, badges, "next episode".
    TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600, height: 1.2, letterSpacing: -0.2),
    TextStyle(fontFamily: 'Inter', fontSize: 11, fontWeight: FontWeight.w700, height: 1),
    // Hero: title, subtitle (callout 15), chip label, play button.
    TextStyle(fontFamily: 'Inter', fontSize: 40, fontWeight: FontWeight.w800, height: 1, letterSpacing: -0.8),
    TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w500),
    TextStyle(fontFamily: 'Inter', fontSize: 10, fontWeight: FontWeight.w700, height: 1.2),
    TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w600),
    // Top 10 / featured row subtitle.
    TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500, height: 1.2),
  ];

  /// Top 10 rank digits (128 / w900, see KTop10Rank).
  static const TextStyle rankStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 128,
    fontWeight: FontWeight.w900,
    height: 1,
    letterSpacing: -8,
  );

  /// Latin letters, digits, Spanish accents and the punctuation Home shows.
  static const String glyphs =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789 '
      'ÁÉÍÓÚÜÑ áéíóúüñ ¿¡ ·:,.-()/\'"';
}

/// The warm-up block: one laid-out [RichText] per style, then an opaque rect
/// over it. Put it as the bottom-most child of Home's [Stack], under the
/// background. Builds to nothing unless [KGlyphWarmup.active].
class KGlyphWarmupLayer extends StatelessWidget {
  const KGlyphWarmupLayer({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: KGlyphWarmup.active,
    builder: (context, on, _) {
      if (!on) return const SizedBox.shrink();
      return Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final style in KGlyphWarmup.styles)
                            RichText(
                              text: TextSpan(
                                text: KGlyphWarmup.glyphs,
                                style: style.copyWith(color: KColors.text),
                              ),
                              textDirection: TextDirection.ltr,
                              textScaler: MediaQuery.textScalerOf(context),
                            ),
                          RichText(
                            text: TextSpan(
                              text: '0123456789',
                              style: KGlyphWarmup.rankStyle.copyWith(color: KColors.text),
                            ),
                            textDirection: TextDirection.ltr,
                            textScaler: TextScaler.noScaling,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const ColoredBox(color: KColors.bg),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
