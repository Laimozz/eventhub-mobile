/// Build-time configuration. API endpoint paths add /api in TASK-002.
abstract final class EnvConfig {
  /// Android emulator default; override for iOS, physical devices or deployment
  /// with --dart-define=API_BASE_URL=https://your-backend.example.
  /// The value must be an origin without an /api suffix or credentials.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );
}
