import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/transaction_number.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/inputs.dart';
import '../../domain/entities/otp_models.dart';
import '../../domain/repositories/auth_repository.dart';
import 'demo_seed.dart';
import 'fake_backend.dart';

class _OtpRecord {
  _OtpRecord({required this.code, required this.expiresAt, required this.lastSentAt, required this.resendsUsed});

  final String code;
  final DateTime expiresAt;
  final DateTime lastSentAt;
  final int resendsUsed;
  int attempts = 0;
  bool used = false;
}

/// Fake AuthRepository dengan mesin OTP penuh (masa berlaku 5 menit, sekali pakai, batas
/// percobaan 5x, dan jeda kirim ulang 60 detik) untuk pengujian Fase 2 FR-23..FR-26.
class InMemoryAuthRepository implements AuthRepository {
  InMemoryAuthRepository(this._backend, {this.requireOtpOnRegister = false, this.demoOtpCode = '123456'});

  static const Duration otpLifetime = Duration(minutes: 5);
  static const Duration resendCooldown = Duration(seconds: 60);
  static const int maxAttempts = 5;
  static const int maxResends = 3;

  final FakeBackend _backend;

  /// Jika `true`, registrasi baru menghasilkan sesi `isVerified: false` dan langsung mengirim OTP.
  final bool requireOtpOnRegister;
  final String demoOtpCode;

  final Map<String, _OtpRecord> _otps = {};
  final Map<String, String> _passwords = {};

  String _otpKey(String destination, OtpPurpose purpose) => '${purpose.wire}:${destination.trim().toLowerCase()}';

  @override
  Stream<AuthSession?> watchSession() => _backend.watch(() => _backend.session);

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    final trimmedId = identifier.trim();
    final errors = <String, String>{
      if (trimmedId.isEmpty) 'identifier': 'Email atau nomor HP wajib diisi.',
      if (password.isEmpty) 'password': 'Password wajib diisi.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);
    final overriddenPassword = _passwords[trimmedId.toLowerCase()];
    if (overriddenPassword != null) {
      if (password != overriddenPassword) {
        throw const UnauthorizedException('Identitas atau kata sandi salah.');
      }
    } else if (password == 'salah' || password.length < 6) {
      throw const UnauthorizedException('Identitas atau kata sandi salah.');
    }
    if (_backend.statusOf(kDemoSession.businessId) != BusinessStatus.active) {
      throw const BusinessInactiveException();
    }
    _backend.session = kDemoSession;
    _backend.notify();
    return kDemoSession;
  }

  @override
  Future<AuthSession> register(RegisterInput input) async {
    final errors = <String, String>{
      if (input.name.trim().isEmpty) 'name': 'Nama wajib diisi.',
      if (input.identifier.trim().isEmpty) 'identifier': 'Email atau nomor HP wajib diisi.',
      if (input.password.length < 6) 'password': 'Password minimal 6 karakter.',
      if (input.businessName.trim().isEmpty) 'businessName': 'Nama toko wajib diisi.',
      if (!isValidBusinessCode(input.businessCode)) 'businessCode': 'Kode toko 2-10 karakter huruf besar atau angka.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);
    if (input.businessCode == kDemoSession.businessCode) throw const ConflictException();

    final trimmedId = input.identifier.trim();
    final session = AuthSession(
      userId: _backend.ids.newId(),
      userName: input.name.trim(),
      businessId: _backend.ids.newId(),
      businessCode: input.businessCode,
      businessName: input.businessName.trim(),
      identifier: trimmedId,
      isVerified: !requireOtpOnRegister,
      businessType: input.businessType?.trim().isEmpty ?? true ? null : input.businessType!.trim(),
      address: input.address?.trim().isEmpty ?? true ? null : input.address!.trim(),
    );
    _passwords[trimmedId.toLowerCase()] = input.password;
    if (requireOtpOnRegister) {
      final now = clock.now().toUtc();
      _otps[_otpKey(trimmedId, OtpPurpose.register)] = _OtpRecord(
        code: demoOtpCode,
        expiresAt: now.add(otpLifetime),
        lastSentAt: now,
        resendsUsed: 0,
      );
    }
    _backend.session = session;
    _backend.notify();
    return session;
  }

  @override
  Future<void> logout() async {
    _backend.session = null;
    _backend.notify();
  }

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) async {
    final current = _backend.session;
    if (current == null) {
      throw const UnauthorizedException('Sesi tidak aktif. Silakan masuk kembali.');
    }
    if (!current.canEditProfile) {
      throw const ForbiddenException('Hanya Owner yang dapat mengubah profil toko.');
    }
    final trimmedUser = input.userName.trim();
    final trimmedBiz = input.businessName.trim();
    final trimmedType = input.businessType?.trim();
    final trimmedAddress = input.address?.trim();
    final errors = <String, String>{
      if (trimmedUser.isEmpty)
        'userName': 'Nama pemilik wajib diisi.'
      else if (trimmedUser.length > 100)
        'userName': 'Nama pemilik maksimal 100 karakter.',
      if (trimmedBiz.isEmpty)
        'businessName': 'Nama toko wajib diisi.'
      else if (trimmedBiz.length > 120)
        'businessName': 'Nama toko maksimal 120 karakter.',
      if (trimmedType != null && trimmedType.length > 60) 'businessType': 'Jenis usaha maksimal 60 karakter.',
      if (trimmedAddress != null && trimmedAddress.length > 300) 'address': 'Alamat toko maksimal 300 karakter.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final updated = current.copyWith(
      userName: trimmedUser,
      businessName: trimmedBiz,
      businessType: (trimmedType == null || trimmedType.isEmpty) ? null : trimmedType,
      address: (trimmedAddress == null || trimmedAddress.isEmpty) ? null : trimmedAddress,
      logoPath: input.updateLogo
          ? ((input.logoPath == null || input.logoPath!.trim().isEmpty) ? null : input.logoPath!.trim())
          : current.logoPath,
    );
    _backend.session = updated;
    _backend.notify();
    return updated;
  }

  @override
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose}) async {
    final trimmed = destination.trim();
    if (trimmed.isEmpty) {
      throw ValidationException({'destination': 'Email atau nomor HP wajib diisi.'});
    }
    final now = clock.now().toUtc();
    final key = _otpKey(trimmed, purpose);
    final previous = _otps[key];
    var resendsUsed = 0;
    if (previous != null) {
      final elapsed = now.difference(previous.lastSentAt);
      if (elapsed < resendCooldown) {
        final waitSec = (resendCooldown - elapsed).inSeconds.clamp(1, resendCooldown.inSeconds);
        throw ValidationException({'destination': 'Tunggu $waitSec detik sebelum mengirim ulang OTP.'});
      }
      resendsUsed = previous.resendsUsed + 1;
      if (resendsUsed > maxResends) {
        throw ValidationException({'destination': 'Batas kirim ulang OTP tercapai. Coba lagi nanti.'});
      }
    }

    final expiresAt = now.add(otpLifetime);
    _otps[key] = _OtpRecord(code: demoOtpCode, expiresAt: expiresAt, lastSentAt: now, resendsUsed: resendsUsed);
    return OtpSendResult(
      destination: trimmed,
      channel: OtpChannel.fromDestination(trimmed),
      purpose: purpose,
      expiresAt: expiresAt,
      cooldownSeconds: resendCooldown.inSeconds,
      remainingResends: (maxResends - resendsUsed).clamp(0, maxResends),
    );
  }

  void _consumeOtp({required String destination, required OtpPurpose purpose, required String code}) {
    final trimmedCode = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(trimmedCode)) {
      throw ValidationException({'code': 'Masukkan 6 digit kode OTP.'});
    }
    final key = _otpKey(destination, purpose);
    final record = _otps[key];
    if (record == null || record.used) {
      throw ValidationException({'code': 'Kode OTP tidak ditemukan atau sudah dipakai. Kirim ulang kode baru.'});
    }
    if (clock.now().toUtc().isAfter(record.expiresAt)) {
      throw ValidationException({'code': 'Kode OTP sudah kedaluwarsa. Silakan kirim ulang kode baru.'});
    }
    if (record.attempts >= maxAttempts) {
      throw ValidationException({'code': 'Terlalu banyak percobaan gagal. Kirim ulang kode OTP baru.'});
    }
    if (record.code != trimmedCode) {
      record.attempts++;
      final remaining = maxAttempts - record.attempts;
      throw ValidationException({
        'code': remaining > 0
            ? 'Kode OTP salah (sisa $remaining percobaan).'
            : 'Batas percobaan OTP habis. Kirim ulang kode OTP baru.',
      });
    }
    record.used = true;
  }

  @override
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code}) async {
    final current = _backend.session;
    if (current == null) throw const UnauthorizedException('Sesi tidak aktif.');
    final trimmedDest = destination.trim();
    _consumeOtp(destination: trimmedDest, purpose: OtpPurpose.register, code: code);
    final now = clock.now().toUtc();
    final isEmail = trimmedDest.contains('@');
    final verified = current.copyWith(
      identifier: trimmedDest,
      isVerified: true,
      emailVerifiedAt: isEmail ? now : current.emailVerifiedAt,
      phoneVerifiedAt: isEmail ? current.phoneVerifiedAt : now,
    );
    _backend.session = verified;
    _backend.notify();
    return verified;
  }

  @override
  Future<void> resetPasswordWithOtp({
    required String destination,
    required String code,
    required String newPassword,
  }) async {
    final trimmedDest = destination.trim();
    final errors = <String, String>{
      if (trimmedDest.isEmpty) 'destination': 'Email atau nomor HP wajib diisi.',
      if (newPassword.length < 6) 'newPassword': 'Kata sandi baru minimal 6 karakter.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);
    _consumeOtp(destination: trimmedDest, purpose: OtpPurpose.resetPassword, code: code);
    _passwords[trimmedDest.toLowerCase()] = newPassword;
  }
}
