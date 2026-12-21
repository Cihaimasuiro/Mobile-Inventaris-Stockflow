import 'dart:io';

import 'package:clock/clock.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:stokflow/core/errors/app_exception.dart';

enum StoreLogoSource { gallery, camera }

/// Kontrak pemilihan dan penyimpanan lokal logo toko (terisolasi per `businessId`).
abstract interface class StoreLogoService {
  /// Memilih gambar dari galeri/kamera dan menyimpannya di direktori dokumen aplikasi.
  /// Mengembalikan `null` jika pengguna membatalkan pemilihan.
  Future<String?> pickAndSaveLogo({required String businessId, required StoreLogoSource source});

  /// Menghapus file logo lokal untuk [businessId].
  Future<void> deleteLogo({required String businessId, String? currentPath});
}

typedef LogoImagePickerFn = Future<XFile?> Function(StoreLogoSource source);
typedef LogoRootDirFn = Future<Directory> Function();

/// Implementasi penyimpanan logo toko berbasis `image_picker` (kompresi native OS 512px)
/// dan `path_provider` dengan isolasi ketat per `businessId`.
class DeviceStoreLogoService implements StoreLogoService {
  DeviceStoreLogoService({LogoImagePickerFn? pickImage, LogoRootDirFn? getRootDir})
    : _pickImage = pickImage ?? _defaultPickImage,
      _getRootDir = getRootDir ?? getApplicationDocumentsDirectory;

  static const int maxLogoBytes = 5 * 1024 * 1024;
  static const String _folderName = 'store_logos';

  final LogoImagePickerFn _pickImage;
  final LogoRootDirFn _getRootDir;

  static Future<XFile?> _defaultPickImage(StoreLogoSource source) {
    final picker = ImagePicker();
    return picker.pickImage(
      source: source == StoreLogoSource.camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
  }

  static String sanitizeBusinessId(String businessId) {
    final cleaned = businessId.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'store' : cleaned;
  }

  Future<Directory> _logoDirectory() async {
    final root = await _getRootDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}$_folderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<String?> pickAndSaveLogo({required String businessId, required StoreLogoSource source}) async {
    final picked = await _pickImage(source);
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw ValidationException({'logo': 'Berkas gambar kosong atau rusak.'});
    }
    if (bytes.length > maxLogoBytes) {
      throw ValidationException({'logo': 'Ukuran foto terlalu besar (maksimal 5 MB).'});
    }

    final dir = await _logoDirectory();
    final safeId = sanitizeBusinessId(businessId);
    final prefix = 'logo_${safeId}_';
    final filename = '$prefix${clock.now().millisecondsSinceEpoch}.jpg';
    final target = File('${dir.path}${Platform.pathSeparator}$filename');
    await target.writeAsBytes(bytes, flush: true);

    await _cleanupOldFiles(dir, prefix: prefix, keepFilename: filename);
    return target.path;
  }

  @override
  Future<void> deleteLogo({required String businessId, String? currentPath}) async {
    final dir = await _logoDirectory();
    final safeId = sanitizeBusinessId(businessId);
    final prefix = 'logo_${safeId}_';
    await _cleanupOldFiles(dir, prefix: prefix);

    if (currentPath != null && currentPath.isNotEmpty) {
      final canonicalDirPrefix = '${dir.absolute.path}${Platform.pathSeparator}';
      final candidate = File(currentPath).absolute;
      if (candidate.path.startsWith(canonicalDirPrefix) && await candidate.exists()) {
        try {
          await candidate.delete();
        } on Object {
          // Best-effort hapus berkas lokal.
        }
      }
    }
  }

  Future<void> _cleanupOldFiles(Directory dir, {required String prefix, String? keepFilename}) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isNotEmpty ? entity.uri.pathSegments.last : '';
      if (!name.startsWith(prefix) || name == keepFilename) continue;
      try {
        await entity.delete();
      } on Object {
        // Jangan gagalkan simpan logo baru hanya karena file lama terkunci.
      }
    }
  }
}
