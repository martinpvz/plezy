import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../kinora/settings/settings_style.dart';
import '../../kinora/sheet_menu.dart';
import '../../kinora/tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/overlay_sheet.dart';
import '../providers/watch_together_provider.dart';
import 'watch_labels.dart';
import 'watch_room_sections.dart';

/// Opens the room's session sheet: from the player's header indicator, or
/// anywhere below an [OverlaySheetHost].
Future<void> showWatchSessionSheet(BuildContext context) => OverlaySheetController.showAdaptive<void>(
  context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const WatchSessionSheet(),
);

/// The room at a glance, with a page each for the media and matching, the
/// participants and the offset, and the host's settings, leave and end.
///
/// [nested] when pushed as a page of another sheet (the video settings).
class WatchSessionSheet extends StatelessWidget {
  const WatchSessionSheet({super.key, this.nested = false});

  final bool nested;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final code = provider.formattedRoomCode ?? '';
    final media = provider.media;
    final status = provider.isReconnecting
        ? t.watchTogether.reconnecting
        : provider.isConnected
        ? t.watchTogether.connected
        : t.watchTogether.connecting;
    if (watchKinora(context)) {
      return WatchSheetPage(
        title: t.watchTogether.title,
        nested: nested,
        children: _kinoraChildren(context, provider, code, media, status),
      );
    }
    return WatchSheetPage(
      title: t.watchTogether.title,
      nested: nested,
      children: [
        FocusableListTile(
          leading: const AppIcon(Symbols.tag_rounded, fill: 1),
          title: Text(
            code,
            style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold),
          ),
          subtitle: Text([status, t.watchTogether.participantCount(n: provider.participantCount)].join(' · ')),
          trailing: const AppIcon(Symbols.content_copy_rounded, fill: 1),
          onTap: () => unawaited(copyRoomCode(context, code)),
        ),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: WatchReconnectingBanner()),
        FocusableListTile(
          leading: const AppIcon(Symbols.movie_rounded, fill: 1),
          title: Text(media == null ? t.watchTogether.nothingPlaying : watchMediaTitle(media)),
          subtitle: switch (watchMatchSummary(provider)) {
            final summary? => Text(summary),
            null => null,
          },
          trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
          onTap: () => unawaited(showWatchPage<void>(context, (nested) => WatchMediaPage(nested: nested))),
        ),
        if (provider.canJoinPlayback)
          FocusableListTile(
            leading: const AppIcon(Symbols.play_arrow_rounded, fill: 1),
            title: Text(t.watchTogether.joinCurrentPlayback),
            subtitle: Text(t.watchTogether.joinCurrentPlaybackDescription),
            onTap: () => unawaited(provider.openRoomCopy()),
          ),
        FocusableListTile(
          leading: const AppIcon(Symbols.group_rounded, fill: 1),
          title: Text(t.watchTogether.participants),
          subtitle: Text(t.watchTogether.participantCount(n: provider.participantCount)),
          trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
          onTap: () => unawaited(showWatchPage<void>(context, (nested) => WatchParticipantsPage(nested: nested))),
        ),
        FocusableListTile(
          leading: const AppIcon(Symbols.av_timer_rounded, fill: 1),
          title: Text(t.watchTogether.syncOffset),
          subtitle: Text(watchOffsetText(provider.state.offsetMs)),
          trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
          onTap: () => unawaited(showWatchPage<void>(context, (nested) => WatchOffsetPage(nested: nested))),
        ),
        const WatchHostSettingsSection(),
        FocusableListTile(
          leading: const AppIcon(Symbols.logout_rounded, fill: 1),
          title: Text(t.watchTogether.leaveRoom),
          onTap: () => unawaited(confirmLeaveRoom(context)),
        ),
        if (provider.isHost)
          FocusableListTile(
            leading: const AppIcon(Symbols.cancel_rounded, fill: 1),
            title: Text(t.watchTogether.endRoom),
            onTap: () => unawaited(confirmEndRoom(context)),
          ),
      ],
    );
  }
}

/// The sheet in the Kinora look: inset groups of rows (room, then the host's
/// switches, then leave and end, which is red and last).
List<Widget> _kinoraChildren(
  BuildContext context,
  WatchTogetherProvider provider,
  String code,
  owp.Media? media,
  String status,
) {
  Widget group(List<Widget> rows) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: KSheetGroup(children: rows),
  );
  Widget pageRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget Function(bool nested) page,
  }) => KSettingsRow(
    icon: icon,
    title: Text(title),
    subtitle: Text(subtitle, maxLines: 2),
    trailing: const SettingsChevron(),
    onTap: () => unawaited(showWatchPage<void>(context, page)),
  );
  return [
    group([
      KSettingsRow(
        icon: Symbols.tag_rounded,
        title: Text(
          code,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: KColors.text,
          ),
        ),
        subtitle: Text([status, t.watchTogether.participantCount(n: provider.participantCount)].join(' · ')),
        trailing: const AppIcon(Symbols.content_copy_rounded, size: 20, color: KSettings.value),
        onTap: () => unawaited(copyRoomCode(context, code)),
      ),
      pageRow(
        icon: Symbols.movie_rounded,
        title: media == null ? t.watchTogether.nothingPlaying : watchMediaTitle(media),
        subtitle: watchMatchSummary(provider) ?? t.watchTogether.nowPlaying,
        page: (nested) => WatchMediaPage(nested: nested),
      ),
      if (provider.canJoinPlayback)
        KSettingsRow(
          icon: Symbols.play_arrow_rounded,
          title: Text(t.watchTogether.joinCurrentPlayback),
          subtitle: Text(t.watchTogether.joinCurrentPlaybackDescription, maxLines: 3),
          onTap: () => unawaited(provider.openRoomCopy()),
        ),
      pageRow(
        icon: Symbols.group_rounded,
        title: t.watchTogether.participants,
        subtitle: t.watchTogether.participantCount(n: provider.participantCount),
        page: (nested) => WatchParticipantsPage(nested: nested),
      ),
      pageRow(
        icon: Symbols.av_timer_rounded,
        title: t.watchTogether.syncOffset,
        subtitle: watchOffsetText(provider.state.offsetMs),
        page: (nested) => WatchOffsetPage(nested: nested),
      ),
    ]),
    const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 12), child: WatchReconnectingBanner()),
    if (provider.isHost) group(watchHostSettingRows(provider)),
    group(watchLeaveRows(context, provider)),
  ];
}

/// The room's media and this user's match.
class WatchMediaPage extends StatelessWidget {
  const WatchMediaPage({super.key, required this.nested});

  final bool nested;

  @override
  Widget build(BuildContext context) => WatchSheetPage(
    title: t.watchTogether.nowPlaying,
    nested: nested,
    children: const [Padding(padding: watchPagePadding, child: WatchMediaSection())],
  );
}

class WatchParticipantsPage extends StatelessWidget {
  const WatchParticipantsPage({super.key, required this.nested});

  final bool nested;

  @override
  Widget build(BuildContext context) => WatchSheetPage(
    title: t.watchTogether.participants,
    nested: nested,
    children: const [WatchParticipantsSection(inSheet: true)],
  );
}

class WatchOffsetPage extends StatelessWidget {
  const WatchOffsetPage({super.key, required this.nested});

  final bool nested;

  @override
  Widget build(BuildContext context) => WatchSheetPage(
    title: t.watchTogether.syncOffset,
    nested: nested,
    children: const [Padding(padding: watchPagePadding, child: WatchOffsetSection())],
  );
}

/// The mismatch prompt the player opens: the offered copy, and play anyway,
/// choose another copy, or don't play. It closes once that mismatch is
/// settled, here or elsewhere.
class WatchMismatchPrompt extends StatefulWidget {
  const WatchMismatchPrompt({super.key, required this.promptKey});

  /// The mismatch it asks about, as [watchMismatchPromptKey] gives it.
  final String promptKey;

  @override
  State<WatchMismatchPrompt> createState() => _WatchMismatchPromptState();
}

class _WatchMismatchPromptState extends State<WatchMismatchPrompt> {
  bool _closing = false;

  @override
  Widget build(BuildContext context) {
    final key = context.select<WatchTogetherProvider, String?>(watchMismatchPromptKey);
    if (key != widget.promptKey && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) OverlaySheetController.closeAdaptive(context);
      });
    }
    return WatchSheetPage(
      title: t.watchTogether.mismatchTitle,
      nested: false,
      children: const [Padding(padding: watchPagePadding, child: WatchMismatchBlock(showTitle: false))],
    );
  }
}

/// The mismatch the player asks about, once per media epoch and offered file;
/// null when there is none to ask about (none, or the host's own media).
String? watchMismatchPromptKey(WatchTogetherProvider provider) {
  final mismatch = provider.state.mismatch;
  if (!provider.isConnected || mismatch == null) return null;
  final copy = provider.roomCopy;
  if (provider.isHost && copy != null && copy.id.isEmpty) return null;
  return '${provider.room?.epoch}|${mismatch.candidate.id}';
}
