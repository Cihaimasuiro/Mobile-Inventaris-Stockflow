import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/api_error_mapper.dart';

import 'device_abi_stub.dart' if (dart.library.ffi) 'device_abi_native.dart';

/// Versi aplikasi aktif yang disuntikkan via `--dart-define` oleh pipeline rilis.
const String kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.3.0-beta.2');

/// Build number aktif (`+BUILD` pada `pubspec.yaml`) untuk perbandingan update monotonik.
const int kAppBuildNumber = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 6);

/// URL statis CDN GitHub Releases (tanpa rate limit 60 req/jam GitHub REST API).
const String kDefaultUpdateManifestUrl = String.fromEnvironment(
  'UPDATE_MANIFEST_URL',
  defaultValue: 'https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/releases/latest/download/version.json',
);

/// Metadata rilis terbaru hasil parsing `version.json` dari GitHub Releases.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.tag,
    required this.version,
    required this.buildNumber,
    required this.prerelease,
    required this.releaseUrl,
    required this.notesMarkdown,
    this.androidDownloadUrl,
    this.androidSha256,
    this.androidArm32DownloadUrl,
    this.androidArm32Sha256,
    this.iosDownloadUrl,
    this.iosSha256,
  });

  final String tag;
  final String version;
  final int buildNumber;
  final bool prerelease;
  final String releaseUrl;
  final String notesMarkdown;
  final String? androidDownloadUrl;
  final String? androidSha256;
  final String? androidArm32DownloadUrl;
  final String? androidArm32Sha256;
  final String? iosDownloadUrl;
  final String? iosSha256;

  bool isNewerThan(int currentBuild) => buildNumber > currentBuild;

  /// Memilih tautan unduhan sesuai platform & arsitektur CPU perangkat.
  /// Perangkat Android 32-bit (`armeabi-v7a`) diarahkan ke APK `arm32` (atau halaman rilis
  /// bila aset `arm32` belum tersedia — tidak pernah diberi APK 64-bit yang gagal dipasang).
  String preferredDownloadUrl({required bool isIos, required bool isAndroidArm32}) {
    if (isIos) return iosDownloadUrl ?? releaseUrl;
    if (isAndroidArm32) return androidArm32DownloadUrl ?? releaseUrl;
    return androidDownloadUrl ?? releaseUrl;
  }
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult.upToDate({this.latest}) : hasUpdate = false;

  const AppUpdateCheckResult.available(AppUpdateInfo this.latest) : hasUpdate = true;

  final bool hasUpdate;
  final AppUpdateInfo? latest;
}

abstract interface class AppUpdateChecker {
  int get currentBuildNumber;

  String get currentVersion;

  /// `true` saat aplikasi berjalan di perangkat Android 32-bit (`armeabi-v7a`).
  bool get isAndroidArm32;

  Future<AppUpdateCheckResult> checkForUpdate();
}

/// Pemeriksa pembaruan ringan berbasis `version.json` CDN GitHub Releases.
/// Menggunakan instance [Dio] terpisah tanpa [AuthInterceptor] agar token JWT tidak pernah
/// dikirim ke host eksternal di luar backend StokFlow.
class HttpAppUpdateChecker implements AppUpdateChecker {
  HttpAppUpdateChecker({
    this.manifestUrl = kDefaultUpdateManifestUrl,
    this.currentVersion = kAppVersion,
    this.currentBuildNumber = kAppBuildNumber,
    bool? isAndroidArm32,
    Dio? dio,
  }) : isAndroidArm32 = isAndroidArm32 ?? detectIsAndroidArm32(),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 10),
               responseType: ResponseType.plain,
               headers: const {'Accept': 'application/json'},
             ),
           );

  final String manifestUrl;
  @override
  final String currentVersion;
  @override
  final int currentBuildNumber;
  @override
  final bool isAndroidArm32;
  final Dio _dio;

  @override
  Future<AppUpdateCheckResult> checkForUpdate() async {
    try {
      final response = await _dio.get<List<int>>(
        manifestUrl,
        options: Options(responseType: ResponseType.bytes, validateStatus: (_) => true),
      );
      final status = response.statusCode;
      if (status == 404) {
        // 404 terjadi saat belum ada rilis stabil (`latest`) di GitHub Releases.
        return const AppUpdateCheckResult.upToDate();
      }
      if (status == null || status < 200 || status >= 300) {
        throw mapHttpFailure(statusCode: status, data: null);
      }
      final raw = utf8.decode(response.data ?? const <int>[]);
      final map = _decodeJsonMap(raw);
      final info = parseManifest(map);
      if (info.isNewerThan(currentBuildNumber)) {
        return AppUpdateCheckResult.available(info);
      }
      return AppUpdateCheckResult.upToDate(latest: info);
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  /// Parser murni `version.json` agar mudah diuji unit.
  static AppUpdateInfo parseManifest(Map<String, dynamic> map) {
    final tag = _requireString(map, 'tag');
    final version = _readString(map, 'version') ?? tag.replaceFirst(RegExp(r'^v'), '');
    final rawBuild = map['build_number'];
    final buildNumber = rawBuild is int
        ? rawBuild
        : rawBuild is num
        ? rawBuild.round()
        : int.tryParse(rawBuild?.toString() ?? '');
    if (buildNumber == null || buildNumber < 1) {
      throw const UnexpectedException('Metadata pembaruan tidak valid (build_number).');
    }

    final android = map['android'] is Map<String, dynamic> ? map['android'] as Map<String, dynamic> : null;
    final androidArm32 = android?['arm32'] is Map<String, dynamic> ? android!['arm32'] as Map<String, dynamic> : null;
    final ios = map['ios'] is Map<String, dynamic> ? map['ios'] as Map<String, dynamic> : null;

    return AppUpdateInfo(
      tag: tag,
      version: version,
      buildNumber: buildNumber,
      prerelease: map['prerelease'] == true,
      releaseUrl: _safeHttpsUrl(_readString(map, 'release_url')) ?? '',
      notesMarkdown: (_readString(map, 'notes_markdown') ?? '').trim(),
      androidDownloadUrl: _safeHttpsUrl(_readString(android, 'download_url')),
      androidSha256: _readString(android, 'sha256'),
      androidArm32DownloadUrl: _safeHttpsUrl(_readString(androidArm32, 'download_url')),
      androidArm32Sha256: _readString(androidArm32, 'sha256'),
      iosDownloadUrl: _safeHttpsUrl(_readString(ios, 'download_url')),
      iosSha256: _readString(ios, 'sha256'),
    );
  }

  static Map<String, dynamic> _decodeJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    throw const UnexpectedException('Format berkas pembaruan tidak valid.');
  }

  static String? _readString(Map<String, dynamic>? map, String key) {
    final v = map?[key];
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  static String _requireString(Map<String, dynamic> map, String key) {
    final v = _readString(map, key);
    if (v == null) throw UnexpectedException('Metadata pembaruan tidak lengkap ($key).');
    return v;
  }

  static String? _safeHttpsUrl(String? raw) {
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) return null;
    return raw;
  }
}
