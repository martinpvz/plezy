import 'package:flutter/widgets.dart';

import '../../utils/platform_detector.dart';

/// Whether the Kinora phone design applies here: a touch handheld that is not
/// a tablet. TV, desktop and tablets keep Plezy's layouts untouched.
bool useKinoraPhoneLayout(BuildContext context) => PlatformDetector.isPhone(context);
