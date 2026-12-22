/// Build-time configuration. API services add the /api endpoint prefix.
abstract final class EnvConfig {
  /// Android emulator default; override for iOS, physical devices or deployment
  /// with --dart-define=API_BASE_URL=https://your-backend.example.
  /// The value must be an origin without an /api suffix or credentials.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.0.103:8080',
  );
}
