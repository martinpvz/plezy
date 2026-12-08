/// Whether this build compiles Sentry crash reporting in (`ENABLE_SENTRY`
/// dart-define). Fork builds without a DSN leave it off, so nothing can be
/// reported and the opt-in setting has no effect.
const bool sentryCompiledIn = bool.fromEnvironment('ENABLE_SENTRY', defaultValue: false);
