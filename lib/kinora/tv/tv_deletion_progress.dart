import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../models/download_models.dart';
import '../loader.dart';
import '../tokens.dart';
import 'tv_tokens.dart';

/// The wait while downloads are being deleted, on Kinora TV. Nothing to press:
/// it closes by itself.
class KTvDeletionProgress extends StatelessWidget {
  const KTvDeletionProgress({super.key, required this.progress});

  final DeletionProgress progress;

  static const TextStyle _quiet = TextStyle(
    fontFamily: 'Inter',
    fontSize: KTv.textSmall,
    height: 1.35,
    color: KColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final operation = progress.currentOperation;
    return KTvCanvas(
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Container(
            width: 760,
            padding: const EdgeInsets.all(48),
            decoration: const BoxDecoration(
              color: Color(0xFF1C1C1E),
              borderRadius: BorderRadius.all(Radius.circular(32)),
              border: Border.fromBorderSide(BorderSide(color: KColors.hairline)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const KLoader(size: 80),
                const SizedBox(height: 28),
                Text(
                  t.downloads.deletingWithProgress(
                    title: progress.itemTitle,
                    current: progress.currentItem,
                    total: progress.totalItems,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: KColors.text,
                  ),
                ),
                const SizedBox(height: 28),
                LinearProgressIndicator(
                  value: progress.progressPercent,
                  minHeight: 8,
                  color: KColors.text,
                  backgroundColor: const Color(0x33FFFFFF),
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                ),
                const SizedBox(height: 16),
                Text('${progress.progressPercentInt}%', style: _quiet),
                if (operation != null) ...[
                  const SizedBox(height: 8),
                  Text(operation, textAlign: TextAlign.center, style: _quiet),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
