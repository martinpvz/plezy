import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../utils/media_quality_labels.dart';
import '../../widgets/video_controls/sheets/base_video_control_sheet.dart';
import '../tokens.dart';
import 'player_labels.dart';

/// "Info" sheet of the touch player: what is playing, its quality and the
/// synopsis. Read-only; reuses the player's sheet scaffold so it slides,
/// dismisses and takes focus like the other player sheets.
class PlayerInfoSheet extends StatelessWidget {
  const PlayerInfoSheet({super.key, required this.metadata, this.versionIndex = 0});

  final MediaItem metadata;
  final int versionIndex;

  @override
  Widget build(BuildContext context) {
    final episodeLine = playerEpisodeLine(metadata);
    final qualities = buildMediaQualityLabels(metadata, versionIndex: versionIndex);
    final summary = metadata.summary?.trim();
    return BaseVideoControlSheet(
      title: t.kinoraPlayer.info,
      icon: Symbols.info_rounded,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (episodeLine != null) Text(episodeLine, style: KText.callout),
            Text(metadata.title ?? t.common.unknown, style: KText.title),
            if (qualities.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final q in qualities) _QualityTag(q)]),
            ],
            const SizedBox(height: 14),
            Text(
              summary == null || summary.isEmpty ? t.messages.noDescriptionAvailable : summary,
              style: KText.body.copyWith(color: KColors.textSecondary, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _QualityTag extends StatelessWidget {
  const _QualityTag(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: KColors.textTertiary),
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: Text(
          label,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w700, color: KColors.text),
        ),
      ),
    );
  }
}
