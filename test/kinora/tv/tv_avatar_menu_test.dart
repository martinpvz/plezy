import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/tv/tv_menu.dart';
import 'package:plezy/navigation/navigation_tabs.dart';

void main() {
  setUp(() async => LocaleSettings.setLocale(AppLocale.es));

  final offline = NavigationTab.getVisibleTabs(isOffline: true);
  final extra = [
    for (final tab in offline)
      if (tab.id == NavigationTabId.downloads || tab.id == NavigationTabId.settings) tab,
  ];

  test('offline, the avatar menu opens with Reconectar (the pill the other layouts show)', () {
    final entries = kinoraTvAvatarMenuEntries(extraTabs: extra, isOffline: true);
    expect(entries.first.value, 'reconnect');
    expect(entries.first.label, 'Reconectar');
    expect(entries.last.value, 'switchProfile');
    expect(entries.map((e) => e.value), containsAll(['downloads', 'settings']));
  });

  test('online there is no Reconectar', () {
    final entries = kinoraTvAvatarMenuEntries(extraTabs: extra, isOffline: false);
    expect(entries.any((e) => e.value == 'reconnect'), isFalse);
    expect(entries.last.value, 'switchProfile');
  });
}
