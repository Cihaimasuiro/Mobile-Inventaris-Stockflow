import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/observability/error_reporter.dart';
import 'package:stokflow/core/security/device_authenticator.dart';

/// Lama aplikasi boleh ditinggalkan sebelum terkunci lagi. Cukup untuk berbagi laporan atau
/// memilih foto tanpa harus membuka kunci berulang kali.
const Duration kAppLockGrace = Duration(minutes: 1);

class AppLockState {
  const AppLockState({
    this.loaded = false,
    this.enabled = false,
    this.locked = false,
    this.authenticating = false,
    this.lastResult,
  });

  /// Pengaturan sudah dibaca dari penyimpanan. Selama `false`, isi toko belum boleh tampil.
  final bool loaded;
  final bool enabled;
  final bool locked;

  /// Dialog sidik jari/PIN dari sistem sedang terbuka.
  final bool authenticating;

  /// Hasil percobaan buka kunci terakhir yang belum berhasil, untuk pesan di layar kunci.
  final DeviceAuthResult? lastResult;

  AppLockState copyWith({bool? loaded, bool? enabled, bool? locked, bool? authenticating}) => AppLockState(
    loaded: loaded ?? this.loaded,
    enabled: enabled ?? this.enabled,
    locked: locked ?? this.locked,
    authenticating: authenticating ?? this.authenticating,
    lastResult: lastResult,
  );

  AppLockState withResult(DeviceAuthResult? result) => AppLockState(
    loaded: loaded,
    enabled: enabled,
    locked: locked,
    authenticating: authenticating,
    lastResult: result,
  );
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// Layar kunci sedang menutupi aplikasi. Layar yang bekerja sendiri tanpa sentuhan (mis. kamera
/// scanner) harus berhenti selama nilainya `true`.
final appCoveredProvider = Provider<bool>((ref) {
  final lock = ref.watch(appLockProvider);
  return ref.watch(sessionProvider).value != null && (!lock.loaded || lock.locked);
});

/// Mengunci aplikasi saat dibuka dan setelah ditinggalkan selama [kAppLockGrace].
class AppLockController extends Notifier<AppLockState> {
  DateTime? _backgroundedAt;

  @override
  AppLockState build() {
    // Baru saja login dengan password sudah cukup membuktikan pemilik akun.
    ref.listen(sessionProvider, (previous, next) {
      final wasLoggedOut = previous != null && previous.hasValue && previous.value == null;
      if (wasLoggedOut && next.value != null) state = state.copyWith(locked: false).withResult(null);
    });
    unawaited(_load());
    return const AppLockState();
  }

  Future<void> _load() async {
    bool enabled;
    try {
      enabled = await ref.read(appLockStoreProvider).readEnabled();
    } on Object catch (e, stackTrace) {
      // Lebih aman mengunci daripada membuka toko karena pengaturan tidak terbaca.
      enabled = true;
      _report(e, stackTrace, 'app_lock_read');
    }
    if (ref.mounted) state = state.copyWith(loaded: true, enabled: enabled, locked: enabled);
  }

  void onBackground() => _backgroundedAt ??= clock.now();

  void onResume() {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    if (since == null || !state.enabled || state.locked) return;
    final away = clock.now().difference(since);
    // Negatif berarti jam HP dimundurkan; jangan jadikan celah untuk melewati kunci.
    if (away.isNegative || away >= kAppLockGrace) state = state.copyWith(locked: true).withResult(null);
  }

  Future<void> unlock() async {
    if (!state.locked || state.authenticating) return;
    final result = await _authenticate('Buka kunci untuk melihat data toko.');
    if (!ref.mounted) return;
    state = result == DeviceAuthResult.success
        ? state.copyWith(locked: false).withResult(null)
        : state.withResult(result);
  }

  /// Menyalakan atau mematikan kunci setelah pemilik HP terverifikasi.
  /// Melempar error penyimpanan bila pengaturan gagal disimpan; keadaan lama tetap berlaku.
  Future<DeviceAuthResult> setEnabled(bool enabled) async {
    if (state.authenticating) return DeviceAuthResult.canceled;
    final available = await _isAvailable();
    if (enabled && !available) return DeviceAuthResult.unavailable;
    if (available) {
      final result = await _authenticate(
        enabled ? 'Verifikasi untuk menyalakan kunci aplikasi.' : 'Verifikasi untuk mematikan kunci aplikasi.',
      );
      if (result != DeviceAuthResult.success) return result;
    }
    await ref.read(appLockStoreProvider).writeEnabled(enabled);
    if (ref.mounted) state = state.copyWith(enabled: enabled, locked: false).withResult(null);
    return DeviceAuthResult.success;
  }

  /// Jalan keluar bila kunci layar HP tidak bisa dipakai: keluar akun, lalu masuk dengan password.
  Future<void> logOut() async {
    await ref.read(authRepositoryProvider).logout();
    if (await _isAvailable()) return;
    // HP sudah tidak punya kunci layar, jadi kunci aplikasi tidak akan pernah bisa dibuka.
    try {
      await ref.read(appLockStoreProvider).writeEnabled(false);
      if (ref.mounted) state = state.copyWith(enabled: false, locked: false).withResult(null);
    } on Object catch (e, stackTrace) {
      _report(e, stackTrace, 'app_lock_disable');
    }
  }

  Future<DeviceAuthResult> _authenticate(String reason) async {
    state = state.copyWith(authenticating: true);
    DeviceAuthResult result;
    try {
      result = await ref.read(deviceAuthenticatorProvider).authenticate(reason);
    } on Object catch (e, stackTrace) {
      _report(e, stackTrace, 'app_lock_authenticate');
      result = DeviceAuthResult.failed;
    }
    // Waktu di layar PIN HP bukan waktu meninggalkan aplikasi.
    if (result == DeviceAuthResult.success) _backgroundedAt = null;
    if (ref.mounted) state = state.copyWith(authenticating: false);
    return result;
  }

  /// Bila tidak bisa dipastikan, anggap tersedia supaya kunci tidak mati karena gangguan sesaat.
  Future<bool> _isAvailable() async {
    try {
      return await ref.read(deviceAuthenticatorProvider).isAvailable();
    } on Object catch (e, stackTrace) {
      _report(e, stackTrace, 'app_lock_availability');
      return true;
    }
  }

  void _report(Object error, StackTrace stackTrace, String context) => ref
      .read(errorReporterProvider)
      .record(source: ErrorSource.platform, error: error, stackTrace: stackTrace, context: context);
}

/// Penjelasan untuk hasil yang belum berhasil.
String appLockMessage(DeviceAuthResult result) => switch (result) {
  DeviceAuthResult.lockedOut => 'Terlalu banyak percobaan. Tunggu sebentar, lalu coba lagi.',
  DeviceAuthResult.unavailable =>
    'Kunci layar HP belum aktif. Pasang PIN, pola, atau sidik jari di Pengaturan HP terlebih dahulu.',
  DeviceAuthResult.failed => 'Verifikasi gagal. Coba lagi.',
  DeviceAuthResult.canceled || DeviceAuthResult.success => 'Belum terbuka. Ketuk Buka Kunci untuk mencoba lagi.',
};
