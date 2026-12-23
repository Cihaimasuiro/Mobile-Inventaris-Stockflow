import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart' show AuthMessages;
import 'package:stokflow/core/security/app_lock_store.dart';
import 'package:stokflow/core/security/device_authenticator.dart';

class _FakeLocalAuth extends Fake implements LocalAuthentication {
  _FakeLocalAuth(this.onAuthenticate);

  final Future<bool> Function() onAuthenticate;
  bool? biometricOnly;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<AuthMessages> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    this.biometricOnly = biometricOnly;
    return onAuthenticate();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SecureAppLockStore mati secara bawaan, lalu menyimpan nyala dan mati', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect(await SecureAppLockStore().readEnabled(), isFalse);

    await SecureAppLockStore().writeEnabled(true);
    expect(await SecureAppLockStore().readEnabled(), isTrue);

    await SecureAppLockStore().writeEnabled(false);
    expect(await SecureAppLockStore().readEnabled(), isFalse);
  });

  group('LocalAuthDeviceAuthenticator', () {
    test('berhasil dan mengizinkan PIN HP sebagai pengganti sidik jari', () async {
      final auth = _FakeLocalAuth(() async => true);
      final authenticator = LocalAuthDeviceAuthenticator(auth);
      expect(await authenticator.isAvailable(), isTrue);
      expect(await authenticator.authenticate('Buka'), DeviceAuthResult.success);
      expect(auth.biometricOnly, isFalse);
    });

    test('hasil false berarti gagal', () async {
      final auth = _FakeLocalAuth(() async => false);
      expect(await LocalAuthDeviceAuthenticator(auth).authenticate('Buka'), DeviceAuthResult.failed);
    });

    const expected = {
      LocalAuthExceptionCode.userCanceled: DeviceAuthResult.canceled,
      LocalAuthExceptionCode.systemCanceled: DeviceAuthResult.canceled,
      LocalAuthExceptionCode.temporaryLockout: DeviceAuthResult.lockedOut,
      LocalAuthExceptionCode.biometricLockout: DeviceAuthResult.lockedOut,
      LocalAuthExceptionCode.noCredentialsSet: DeviceAuthResult.unavailable,
      LocalAuthExceptionCode.uiUnavailable: DeviceAuthResult.failed,
      LocalAuthExceptionCode.unknownError: DeviceAuthResult.failed,
    };
    for (final MapEntry(key: code, value: result) in expected.entries) {
      test('kode ${code.name} menjadi ${result.name}', () async {
        final auth = _FakeLocalAuth(() async => throw LocalAuthException(code: code));
        expect(await LocalAuthDeviceAuthenticator(auth).authenticate('Buka'), result);
      });
    }
  });
}
