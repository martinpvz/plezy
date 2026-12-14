import 'package:flutter/foundation.dart';

/// Whether this build may use services the Plezy project runs or registered:
/// the `ice.plezy.app` relay (tracker OAuth proxy, log uploads, Discord
/// posters) and Plezy's Trakt, Simkl and MDBList app registrations
/// (see `TRADEMARKS.md`).
///
/// Off in Kinora builds. A build that runs its own relay and registrations
/// can opt back in with `--dart-define=KINORA_PLEZY_SERVICES=true`.
///
/// Update checks, donations and Sentry are already off by default behind
/// `ENABLE_UPDATE_CHECK`, `ENABLE_DONATIONS` and `ENABLE_SENTRY`.
class KinoraPlezyServices {
  KinoraPlezyServices._();

  static bool _enabled = const bool.fromEnvironment('KINORA_PLEZY_SERVICES');

  static bool get enabled => _enabled;

  @visibleForTesting
  static set debugEnabled(bool value) => _enabled = value;
}
