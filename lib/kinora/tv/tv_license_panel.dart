import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../screens/settings/licenses_screen.dart' show MergedLicenseEntry;
import '../tokens.dart';
import 'tv_side_panel.dart';
import 'tv_tokens.dart';

/// A package's licence on Kinora TV: the side panel, whose Up / Down scroll
/// long text (a page of plain text has nothing for the D-pad to walk).
void showKTvLicense(BuildContext context, MergedLicenseEntry license) {
  const body = TextStyle(fontFamily: 'Inter', fontSize: KTv.textSmall, height: 1.4, color: KColors.textSecondary);
  const heading = TextStyle(fontFamily: 'Inter', fontSize: KTv.textBody, fontWeight: FontWeight.w700);
  final entries = license.licenseEntries;
  unawaited(
    showKTvSidePanel<void>(
      context,
      builder: (panelContext) => KTvPanelScaffold(
        title: license.packageName,
        subtitle: license.allPackageNames.length > 1 ? license.allPackageNames.join(', ') : null,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (entries.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    t.licenses.licenseNumber(number: i + 1),
                    style: heading.copyWith(color: KColors.text),
                  ),
                ),
              for (final paragraph in entries[i].paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(paragraph.text, style: body),
                ),
            ],
          ],
        ),
        footer: KTvPanelButton(
          label: t.common.close,
          autofocus: true,
          onSelect: () => Navigator.of(panelContext).pop(),
        ),
      ),
    ),
  );
}
