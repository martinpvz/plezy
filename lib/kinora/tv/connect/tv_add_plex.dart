import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../onboarding/plex_link_code.dart';
import 'tv_form_page.dart';

/// "Add Plex account" on TV: the sign-in's link card, and the screen's error
/// under it.
class KTvAddPlex extends StatefulWidget {
  const KTvAddPlex({super.key, required this.onTokenReceived, this.error});

  final Future<void> Function(String token) onTokenReceived;
  final String? error;

  @override
  State<KTvAddPlex> createState() => _KTvAddPlexState();
}

class _KTvAddPlexState extends State<KTvAddPlex> {
  final _grid = KTvFormGrid();
  final _newCode = FocusNode(debugLabel: 'KTvAddPlex.newCode');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _newCode.requestFocus();
    });
  }

  @override
  void dispose() {
    _grid.dispose();
    _newCode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    _grid.rows = [
      [_newCode],
    ];
    return KTvFormPage(
      grid: _grid,
      title: t.addServer.addPlexTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            type: MaterialType.transparency,
            child: KPlexLinkCode(
              tv: true,
              tvFocusNode: _newCode,
              onTvUp: () => _grid.up(_newCode),
              onTokenReceived: widget.onTokenReceived,
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 24),
            Text(error, textAlign: TextAlign.center, style: kTvFormError),
          ],
        ],
      ),
    );
  }
}
