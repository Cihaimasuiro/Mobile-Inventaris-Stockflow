import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

enum DeviceAuthResult {
  success,

  /// Dibatalkan pengguna atau sistem (mis. ada telepon masuk).
  canceled,

  /// Terlalu banyak percobaan salah.
  lockedOut,

  /// HP tidak punya kunci layar (PIN, pola, sidik jari, atau wajah).
  unavailable,

  failed,
}

/// Memastikan pemilik HP lewat kunci layar bawaan: sidik jari, wajah, atau PIN/pola HP.
abstract interface class DeviceAuthenticator {
  Future<bool> isAvailable();

  Future<DeviceAuthResult> authenticate(String reason);
}

class LocalAuthDeviceAuthenticator implements DeviceAuthenticator {
  LocalAuthDeviceAuthenticator([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isAvailable() => _auth.isDeviceSupported();

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    try {
      final passed = await _auth.authenticate(
        localizedReason: reason,
        authMessages: const [AndroidAuthMessages(signInTitle: 'StokFlow', signInHint: '', cancelButton: 'Batal')],
        // Tanpa langkah "Konfirmasi" tambahan setelah wajah dikenali.
        sensitiveTransaction: false,
      );
      return passed ? DeviceAuthResult.success : DeviceAuthResult.failed;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.userRequestedFallback ||
        LocalAuthExceptionCode.authInProgress => DeviceAuthResult.canceled,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => DeviceAuthResult.lockedOut,
        LocalAuthExceptionCode.noCredentialsSet => DeviceAuthResult.unavailable,
        _ => DeviceAuthResult.failed,
      };
    }
  }
}
