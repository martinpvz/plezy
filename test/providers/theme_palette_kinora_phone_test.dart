import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/services/settings_service.dart' as settings;
import 'package:plezy/theme/kinora_look.dart';
import 'package:plezy/theme/mono_theme.dart';

void main() {
  tearDown(() {
    debugKinoraPhoneDeviceOverride = null;
    debugKinoraPhoneLookOverride = null;
  });

  test('on a Kinora phone every stored choice paints Kinora', () {
    debugKinoraPhoneDeviceOverride = true;
    debugKinoraPhoneLookOverride = true;
    for (final mode in settings.ThemeMode.values) {
      expect(ThemeProvider.paletteFor(mode, customPalette: MonoPalette.plum), MonoPalette.kinora, reason: '$mode');
    }
  });

  test('off the phone each choice keeps its palette', () {
    debugKinoraPhoneDeviceOverride = false;
    debugKinoraPhoneLookOverride = true; // tablet: System is Kinora, picks stay
    expect(ThemeProvider.paletteFor(settings.ThemeMode.system), MonoPalette.kinora);
    expect(ThemeProvider.paletteFor(settings.ThemeMode.light), MonoPalette.light);
    expect(ThemeProvider.paletteFor(settings.ThemeMode.oled), MonoPalette.oled);
    expect(ThemeProvider.paletteFor(settings.ThemeMode.custom, customPalette: MonoPalette.plum), MonoPalette.plum);
    debugKinoraPhoneLookOverride = false; // desktop
    expect(ThemeProvider.paletteFor(settings.ThemeMode.system), isNull);
  });

  test('resolve paints Kinora for a stored Light on a Kinora phone', () {
    debugKinoraPhoneDeviceOverride = true;
    debugKinoraPhoneLookOverride = true;
    final choice = ThemeProvider.resolve(settings.ThemeMode.light, null, unlocked: true);
    expect(choice.palette, MonoPalette.kinora);
  });
}
