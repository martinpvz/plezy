import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/utils/language_codes.dart';
import 'package:plezy/utils/track_label_builder.dart';

void main() {
  tearDown(() async => LocaleSettings.setLocale(AppLocale.en));

  test('language names follow the app language and fall back to English', () async {
    expect(LanguageCodes.getLanguageName('eng'), 'English');
    expect(LanguageCodes.localizedName('eng'), isNull);

    await LocaleSettings.setLocale(AppLocale.es);
    expect(LanguageCodes.getLanguageName('eng'), 'Inglés');
    expect(LanguageCodes.getLanguageName('GER'), 'Alemán');
    expect(LanguageCodes.getDisplayName('es-419'), 'Español (Latinoamérica)');
    expect(LanguageCodes.getDisplayName('pt-BR'), 'Portugués (Brasil)');
    expect(LanguageCodes.getLanguageName('aa'), 'Afar');
    expect(LanguageCodes.getLanguageName('zzz'), isNull);
    // Árabe sorts with the A's.
    final names = [for (final l in LanguageCodes.getAllLanguages()) l.name];
    expect(names.indexOf('Árabe'), lessThan(names.indexOf('Búlgaro')));
  });

  test('a track titled with the English language name does not repeat it', () async {
    await LocaleSettings.setLocale(AppLocale.es);
    final label = TrackLabelBuilder.audioLabel(title: 'English', languageCode: 'eng', codec: 'eac3', index: 0);
    expect(label.primary, 'Inglés');
    expect(label.secondary, isNot(contains('English')));
  });
}
