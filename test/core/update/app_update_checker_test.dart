import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/update/app_update_checker.dart';

class _FakeUpdateAdapter implements HttpClientAdapter {
  _FakeUpdateAdapter({required this.status, required this.body});

  final int status;
  final String body;
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _sampleManifest({
  int buildNumber = 3,
  String androidUrl = 'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app-arm64.apk',
  String? androidArm32Url = 'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app-armeabi-v7a.apk',
}) => jsonEncode({
  'schema_version': 1,
  'app_id': 'com.stokflow.stokflow',
  'tag': 'v0.1.0-beta.3',
  'version': '0.1.0-beta.3',
  'version_name': '0.1.0',
  'build_number': buildNumber,
  'prerelease': true,
  'release_url': 'https://github.com/org/repo/releases/tag/v0.1.0-beta.3',
  'notes_markdown': 'Perbaikan sinkronisasi dan performa.',
  'android': {
    'file': 'app-arm64.apk',
    'download_url': androidUrl,
    'sha256': 'abc123',
    'size_bytes': 12345,
    if (androidArm32Url != null)
      'arm32': {
        'file': 'app-armeabi-v7a.apk',
        'download_url': androidArm32Url,
        'sha256': 'arm32sha',
        'size_bytes': 11111,
      },
  },
  'ios': {
    'file': 'app.ipa',
    'download_url': 'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app.ipa',
    'sha256': 'def456',
    'size_bytes': 6789,
    'unsigned': true,
  },
});

void main() {
  test('mendeteksi pembaruan saat build_number lebih baru dan tidak mengirim header Authorization', () async {
    final adapter = _FakeUpdateAdapter(status: 200, body: _sampleManifest(buildNumber: 5));
    final dio = Dio(BaseOptions(responseType: ResponseType.plain))..httpClientAdapter = adapter;
    final checker = HttpAppUpdateChecker(
      manifestUrl: 'https://github.com/org/repo/releases/latest/download/version.json',
      currentVersion: '0.1.0-beta.2',
      currentBuildNumber: 2,
      dio: dio,
    );

    final result = await checker.checkForUpdate();

    expect(result.hasUpdate, isTrue);
    expect(result.latest?.tag, 'v0.1.0-beta.3');
    expect(result.latest?.buildNumber, 5);
    expect(result.latest?.androidDownloadUrl, contains('https://'));
    expect(adapter.lastOptions?.headers.containsKey('Authorization'), isFalse);
  });

  test('mengembalikan upToDate saat build_number sama atau lebih lama', () async {
    final adapter = _FakeUpdateAdapter(status: 200, body: _sampleManifest(buildNumber: 2));
    final dio = Dio(BaseOptions(responseType: ResponseType.plain))..httpClientAdapter = adapter;
    final checker = HttpAppUpdateChecker(currentVersion: '0.1.0-beta.2', currentBuildNumber: 2, dio: dio);

    final result = await checker.checkForUpdate();

    expect(result.hasUpdate, isFalse);
  });

  test('404 (belum ada rilis latest stabil) diperlakukan aman sebagai upToDate', () async {
    final adapter = _FakeUpdateAdapter(status: 404, body: 'Not Found');
    final dio = Dio(BaseOptions(responseType: ResponseType.plain))..httpClientAdapter = adapter;
    final checker = HttpAppUpdateChecker(currentVersion: '0.1.0-beta.2', currentBuildNumber: 2, dio: dio);

    final result = await checker.checkForUpdate();

    expect(result.hasUpdate, isFalse);
    expect(result.latest, isNull);
  });

  test('menolak URL unduhan non-HTTPS dan melempar NetworkException pada 503', () async {
    final info = HttpAppUpdateChecker.parseManifest(
      jsonDecode(
        _sampleManifest(
          androidUrl: 'http://insecure.example/app-arm64.apk',
          androidArm32Url: 'http://insecure.example/app-arm32.apk',
        ),
      ) as Map<String, dynamic>,
    );
    expect(info.androidDownloadUrl, isNull);
    expect(info.androidArm32DownloadUrl, isNull);

    final adapter = _FakeUpdateAdapter(status: 503, body: 'Unavailable');
    final dio = Dio(BaseOptions(responseType: ResponseType.plain))..httpClientAdapter = adapter;
    final checker = HttpAppUpdateChecker(currentBuildNumber: 2, dio: dio);

    await expectLater(checker.checkForUpdate(), throwsA(isA<NetworkException>()));
  });

  test('memilih tautan APK armeabi-v7a untuk Android 32-bit dan jatuh balik ke releaseUrl jika tidak ada', () {
    final withArm32 = HttpAppUpdateChecker.parseManifest(jsonDecode(_sampleManifest()) as Map<String, dynamic>);
    expect(withArm32.androidArm32Sha256, 'arm32sha');
    expect(
      withArm32.preferredDownloadUrl(isIos: false, isAndroidArm32: true),
      'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app-armeabi-v7a.apk',
    );
    expect(
      withArm32.preferredDownloadUrl(isIos: false, isAndroidArm32: false),
      'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app-arm64.apk',
    );
    expect(
      withArm32.preferredDownloadUrl(isIos: true, isAndroidArm32: false),
      'https://github.com/org/repo/releases/download/v0.1.0-beta.3/app.ipa',
    );

    final withoutArm32 = HttpAppUpdateChecker.parseManifest(
      jsonDecode(_sampleManifest(androidArm32Url: null)) as Map<String, dynamic>,
    );
    // Perangkat 32-bit tidak pernah diberi APK 64-bit; jatuh balik aman ke halaman rilis.
    expect(
      withoutArm32.preferredDownloadUrl(isIos: false, isAndroidArm32: true),
      'https://github.com/org/repo/releases/tag/v0.1.0-beta.3',
    );
  });
}
