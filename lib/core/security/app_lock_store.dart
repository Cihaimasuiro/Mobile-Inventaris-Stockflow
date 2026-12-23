import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:stokflow/core/storage/secure_session_store.dart';

/// Menyimpan pilihan "Kunci aplikasi" per perangkat. PIN atau sidik jari TIDAK pernah disimpan;
/// pemeriksaannya sepenuhnya dilakukan oleh sistem HP.
abstract interface class AppLockStore {
  Future<bool> readEnabled();

  Future<void> writeEnabled(bool enabled);
}

class SecureAppLockStore implements AppLockStore {
  SecureAppLockStore([FlutterSecureStorage? storage]) : _storage = storage ?? SecureSessionStore.defaultStorage;

  static const String storageKey = 'stokflow.app_lock.v1';
  static const String _enabledValue = 'on';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> readEnabled() async => await _storage.read(key: storageKey) == _enabledValue;

  @override
  Future<void> writeEnabled(bool enabled) =>
      enabled ? _storage.write(key: storageKey, value: _enabledValue) : _storage.delete(key: storageKey);
}

/// Untuk tes dan mode fake. Tidak menyimpan apa pun ke perangkat.
class InMemoryAppLockStore implements AppLockStore {
  InMemoryAppLockStore({this.enabled = false});

  bool enabled;

  @override
  Future<bool> readEnabled() async => enabled;

  @override
  Future<void> writeEnabled(bool enabled) async => this.enabled = enabled;
}
