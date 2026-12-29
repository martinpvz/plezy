import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../loader.dart';
import '../tokens.dart';
import 'tv_button.dart';
import 'tv_tokens.dart';

/// The cancelable "preparing playback" wait on Kinora TV: the loader, what is
/// being done and a Cancel button under the D-pad, on the dialog's dim.
class KTvLoadingDialog extends StatelessWidget {
  const KTvLoadingDialog({super.key, required this.label, required this.onCancel});

  final String label;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return KTvCanvas(
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Container(
            width: 640,
            padding: const EdgeInsets.fromLTRB(48, 48, 48, 40),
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
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: KColors.text,
                  ),
                ),
                const SizedBox(height: 36),
                KTvButton(label: t.common.cancel, autofocus: true, onSelect: onCancel),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
