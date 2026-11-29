/// Konfigurasi terpusat untuk alamat backend NaDy.
///
/// Bisa diubah saat build dengan:
/// `--dart-define=BACKEND_URL=http://192.168.1.10:3000`
/// atau melalui pengaturan server di layar Chatbot.
class AppConfig {
  static String backendBaseUrl = const String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );
}
