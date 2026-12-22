import 'package:flutter/material.dart';

import '../../../kinora/phone_layout.dart';
import '../../../kinora/sheet_page.dart';
import '../../../widgets/bottom_sheet_page_scaffold.dart';

/// Base class for video control bottom sheets providing common UI structure
class BaseVideoControlSheet extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Color? iconColor;
  final VoidCallback? onBack;

  const BaseVideoControlSheet({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.iconColor,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    // Kinora phone, tablet and desktop: the one sheet header (no icon, no hairline); the body is the child's
    // own (grouped rows in a scroll view, or a list that scrolls by itself).
    if (kinoraPhoneLayout(context)) {
      return KSheetPage(title: title, onBack: onBack, scrollable: false, padding: EdgeInsets.zero, child: child);
    }
    return BottomSheetPageScaffold(
      title: title,
      icon: icon,
      iconColor: iconColor,
      onBack: onBack,
      titleStyle: const TextStyle(fontSize: 18, fontWeight: .bold),
      showHeaderBorder: false,
      showHeaderDivider: true,
      child: child,
    );
  }
}
