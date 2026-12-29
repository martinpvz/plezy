import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_text_field.dart';
import '../../../i18n/strings.g.dart';
import '../../loader.dart';
import '../../tokens.dart';
import '../tv_button.dart';
import '../tv_text_field.dart';
import 'tv_form_page.dart';

/// "Edit Jellyfin / Emby connection" on TV: the server addresses and Save.
class KTvEditJellyfin extends StatefulWidget {
  const KTvEditJellyfin({
    super.key,
    required this.title,
    required this.intro,
    required this.formKey,
    required this.controller,
    required this.urlsFocus,
    required this.saveFocus,
    required this.validator,
    required this.busy,
    required this.onSave,
    this.error,
  });

  final String title;
  final String intro;
  final GlobalKey<FormState> formKey;
  final TextEditingController controller;
  final FocusNode urlsFocus;
  final FocusNode saveFocus;
  final FormFieldValidator<String> validator;
  final bool busy;
  final VoidCallback onSave;
  final String? error;

  @override
  State<KTvEditJellyfin> createState() => _KTvEditJellyfinState();
}

class _KTvEditJellyfinState extends State<KTvEditJellyfin> {
  final _grid = KTvFormGrid();

  @override
  void dispose() {
    _grid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urlsFocus;
    final error = widget.error;
    _grid
      ..rows = [
        [urls],
        [widget.saveFocus],
      ]
      ..fields = {urls};
    return KTvFormPage(
      grid: _grid,
      title: widget.title,
      subtitle: widget.intro,
      child: Form(
        key: widget.formKey,
        child: KTvFormCard(
          children: [
            Text(t.addServer.serverUrls, style: kTvFormLabel),
            const SizedBox(height: 16),
            KTvTextField(
              controller: widget.controller,
              node: urls,
              label: t.addServer.serverUrls,
              presentation: TvTextInputPresentation.flutterOverlay,
              autofocus: true,
              // Arriving must not bury the page under the keyboard: Select opens it.
              autoOpen: deferredUrlFieldAutoOpen,
              keyboardType: TextInputType.url,
              minLines: 1,
              maxLines: 5,
              enabled: !widget.busy,
              validator: widget.validator,
              onUp: () => _grid.up(urls),
              onDown: () => _grid.down(urls),
              onLeft: () => _grid.left(urls),
              onRight: () {},
            ),
            const SizedBox(height: 40),
            KTvButton(
              focusNode: widget.saveFocus,
              primary: true,
              expand: true,
              icon: widget.busy ? null : Symbols.save_rounded,
              leading: widget.busy
                  ? const RepaintBoundary(child: KLoader(size: 30, color: KColors.textSecondary))
                  : null,
              label: t.common.save,
              onSelect: () {
                if (!widget.busy) widget.onSave();
              },
            ),
            if (error != null) ...[
              const SizedBox(height: 24),
              Text(error, textAlign: TextAlign.center, style: kTvFormError),
            ],
          ],
        ),
      ),
    );
  }
}
