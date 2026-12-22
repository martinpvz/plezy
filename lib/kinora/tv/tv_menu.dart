import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../navigation/navigation_tabs.dart';
import '../../widgets/app_icon.dart';
import '../motion.dart';
import '../tokens.dart';
import 'tv_focus.dart';
import 'tv_page_route.dart';
import 'tv_tokens.dart';

/// One line of a [showKTvMenu] list.
class KTvMenuEntry<T> {
  const KTvMenuEntry({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// The lines of the avatar's menu on the Kinora TV top bar: [extraTabs] (the
/// destinations that are not pills), the profile switch and, offline, the same
/// "Reconectar" action the other layouts show as a pill (first, so it is under
/// the D-pad on open). Values: the tab's name, `switchProfile`, `reconnect`.
List<KTvMenuEntry<String>> kinoraTvAvatarMenuEntries({
  required List<NavigationTab> extraTabs,
  required bool isOffline,
}) => [
  if (isOffline) KTvMenuEntry(value: 'reconnect', label: t.common.reconnect, icon: Symbols.wifi_rounded),
  for (final tab in extraTabs) KTvMenuEntry(value: tab.id.name, label: tab.getLabel(), icon: tab.icon),
  KTvMenuEntry(value: 'switchProfile', label: t.profiles.sectionTitle, icon: Symbols.switch_account_rounded),
];

/// A small centred menu for the D-pad (the profile avatar's menu): a dark
/// panel on the canvas with one [KTvFocusable] line per entry, the first
/// focused. Up / Down move, Select picks, Back closes. Flat: no blur.
///
/// Reusable for other TV pickers; keep lists short (it is not scrollable).
Future<T?> showKTvMenu<T>(BuildContext context, {String? title, required List<KTvMenuEntry<T>> entries}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title ?? 'menu',
    barrierColor: const Color(0xB3000000),
    transitionDuration: KMotion.d(context, const Duration(milliseconds: 220)),
    transitionBuilder: (_, animation, _, child) => KTvFadeScale(animation: animation, from: 0.94, child: child),
    pageBuilder: (dialogContext, _, _) => KTvCanvas(
      child: Center(
        child: _KTvMenu<T>(title: title, entries: entries),
      ),
    ),
  );
}

class _KTvMenu<T> extends StatelessWidget {
  const _KTvMenu({required this.title, required this.entries});

  final String? title;
  final List<KTvMenuEntry<T>> entries;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xF21C1C1F),
          borderRadius: BorderRadius.all(Radius.circular(28)),
          border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
        ),
        child: SizedBox(
          width: 640,
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                    child: Text(title!, style: KText.title.copyWith(fontSize: 32, color: KColors.text)),
                  ),
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  KTvFocusable(
                    autofocus: i == 0,
                    scrollIntoView: false,
                    shadow: false,
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    semanticLabel: entries[i].label,
                    onSelect: () => Navigator.of(context).pop(entries[i].value),
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0x14FFFFFF),
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                      ),
                      child: SizedBox(
                        height: 72,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Row(
                            children: [
                              if (entries[i].icon != null) ...[
                                AppIcon(entries[i].icon!, fill: 0, weight: 500, size: 30, color: KColors.text),
                                const SizedBox(width: 20),
                              ],
                              Expanded(
                                child: Text(
                                  entries[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 26,
                                    fontWeight: FontWeight.w600,
                                    color: KColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
