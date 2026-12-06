import 'package:flutter/widgets.dart';

export '../phone_layout.dart' show kinoraPhoneLayout;

/// Bottom padding that clears the floating glass tab bar. Inside the main
/// tabs the shell already folds the bar's height into MediaQuery padding.
double kinoraTabBarClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;
