import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/constants/app_config.dart';

void main() {
  test('default: backend produksi di /api (bukan /api/v1), timeout 15 dtk, ticker sync 30 dtk', () {
    final config = AppConfig.fromEnvironment();

    expect(config.apiBaseUrl, 'https://stokflow-be.vercel.app/api');
    expect(config.apiBaseUrl, isNot(contains('/v1')));
    expect(config.requestTimeout, const Duration(seconds: 15));
    expect(config.syncInterval, const Duration(seconds: 30));
  });

  test('menghapus trailing slash dari apiBaseUrl', () {
    final config = AppConfig(
      apiBaseUrl: 'https://stokflow-be.vercel.app/api///',
      requestTimeout: const Duration(seconds: 10),
      syncInterval: const Duration(seconds: 30),
    );

    expect(config.apiBaseUrl, 'https://stokflow-be.vercel.app/api');
  });

  test('mengizinkan http hanya untuk host lokal (localhost, 127.0.0.1, 10.0.2.2)', () {
    for (final raw in ['http://localhost:3000/api/', 'http://127.0.0.1:8080/api', 'http://10.0.2.2:3000/api/']) {
      final config = AppConfig(
        apiBaseUrl: raw,
        requestTimeout: const Duration(seconds: 10),
        syncInterval: const Duration(seconds: 30),
      );
      expect(config.apiBaseUrl, isNot(endsWith('/')), reason: raw);
    }
  });

  test('menolak http untuk host remote, skema non-http, dan URL tidak valid dengan ArgumentError', () {
    for (final invalid in [
      'http://stokflow-be.vercel.app/api',
      'http://localhost.evil.com/api',
      'ftp://stokflow-be.vercel.app/api',
      '',
      '   ',
      'bukan-url',
    ]) {
      expect(
        () => AppConfig(
          apiBaseUrl: invalid,
          requestTimeout: const Duration(seconds: 10),
          syncInterval: const Duration(seconds: 30),
        ),
        throwsArgumentError,
        reason: invalid,
      );
    }
  });
}
