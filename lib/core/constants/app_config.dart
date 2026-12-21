/// Konfigurasi runtime lewat `--dart-define` (tanpa file `.env` di bundle aplikasi).
/// Kunci sama dengan `.env.example`:
///
///   flutter run --dart-define=API_BASE_URL=https://stokflow-be.vercel.app/api
class AppConfig {
  AppConfig({required String apiBaseUrl, required this.requestTimeout, required this.syncInterval})
    : apiBaseUrl = normalizeAndValidateBaseUrl(apiBaseUrl);

  factory AppConfig.fromEnvironment() => AppConfig(
    apiBaseUrl: const String.fromEnvironment('API_BASE_URL', defaultValue: defaultApiBaseUrl),
    requestTimeout: const Duration(milliseconds: int.fromEnvironment('REQUEST_TIMEOUT_MS', defaultValue: 15000)),
    syncInterval: const Duration(seconds: int.fromEnvironment('OFFLINE_SYNC_INTERVAL_SEC', defaultValue: 30)),
  );

  /// Backend produksi. Path API: `/api/...` (BUKAN `/api/v1`); `/health` ada di root.
  static const String defaultApiBaseUrl = 'https://stokflow-be.vercel.app/api';

  static const Set<String> _localHttpHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

  /// Normalisasi trailing slash dan wajibkan HTTPS untuk host non-lokal.
  static String normalizeAndValidateBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(rawUrl, 'apiBaseUrl', 'API base URL tidak boleh kosong.');
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ArgumentError.value(rawUrl, 'apiBaseUrl', 'Format API base URL tidak valid.');
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final allowed = scheme == 'https' || (scheme == 'http' && _localHttpHosts.contains(host));
    if (!allowed) {
      throw ArgumentError.value(
        rawUrl,
        'apiBaseUrl',
        'API base URL wajib menggunakan HTTPS kecuali host lokal (localhost, 127.0.0.1, 10.0.2.2).',
      );
    }
    return trimmed.replaceFirst(RegExp(r'/+$'), '');
  }

  final String apiBaseUrl;
  final Duration requestTimeout;

  /// Interval ticker sync latar belakang.
  final Duration syncInterval;
}
