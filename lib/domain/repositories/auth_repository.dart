import '../entities/auth_session.dart';
import '../entities/enums.dart';
import '../entities/inputs.dart';
import '../entities/otp_models.dart';

abstract interface class AuthRepository {
  /// `null` = belum login. Emit nilai saat ini segera setelah di-listen.
  Stream<AuthSession?> watchSession();

  /// Throw: [ValidationException] (400), [UnauthorizedException] (401),
  /// [BusinessInactiveException] (403), [NetworkException].
  Future<AuthSession> login({required String identifier, required String password});

  /// API mengembalikan JWT, jadi register langsung login.
  /// Throw: [ValidationException], [ConflictException] (409: kode toko/email/HP sudah ada), [NetworkException].
  Future<AuthSession> register(RegisterInput input);

  /// Hapus token dan sesi. TIDAK menghapus data lokal.
  /// UI membaca `SyncRepository.watchSummary()` untuk memutuskan dialog peringatan (FR-02).
  Future<void> logout();

  /// Memperbarui profil toko & logo lokal untuk sesi aktif (khusus `OWNER`).
  /// Throw: [UnauthorizedException], [ForbiddenException], [ValidationException].
  Future<AuthSession> updateProfile(UpdateProfileInput input);

  /// Mengirim / mengirim ulang kode OTP ke email atau nomor HP (PRD Fase 2: FR-23, FR-24, FR-26).
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose});

  /// Memverifikasi kode OTP registrasi sehingga akun terverifikasi dapat mengakses fitur utama (FR-25).
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code});

  /// Mereset kata sandi menggunakan kode OTP yang valid (FR-26).
  Future<void> resetPasswordWithOtp({required String destination, required String code, required String newPassword});
}
