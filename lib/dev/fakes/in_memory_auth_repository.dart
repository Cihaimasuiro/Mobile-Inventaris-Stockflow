import '../../core/errors/app_exception.dart';
import '../../core/utils/transaction_number.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/inputs.dart';
import '../../domain/repositories/auth_repository.dart';
import 'demo_seed.dart';
import 'fake_backend.dart';

/// Fake AuthRepository. Login uji: password apa pun >= 6 karakter berhasil sebagai toko demo;
/// password `salah` -> UnauthorizedException. Register dengan kode `TMJ01` -> ConflictException.
class InMemoryAuthRepository implements AuthRepository {
  InMemoryAuthRepository(this._backend);

  final FakeBackend _backend;

  @override
  Stream<AuthSession?> watchSession() => _backend.watch(() => _backend.session);

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    final errors = <String, String>{
      if (identifier.trim().isEmpty) 'identifier': 'Email atau nomor HP wajib diisi.',
      if (password.isEmpty) 'password': 'Password wajib diisi.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);
    if (password == 'salah' || password.length < 6) {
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

    final session = AuthSession(
      userId: _backend.ids.newId(),
      userName: input.name.trim(),
      businessId: _backend.ids.newId(),
      businessCode: input.businessCode,
      businessName: input.businessName.trim(),
      businessType: input.businessType?.trim().isEmpty ?? true ? null : input.businessType!.trim(),
      address: input.address?.trim().isEmpty ?? true ? null : input.address!.trim(),
    );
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
}
