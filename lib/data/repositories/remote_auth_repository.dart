import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/api_error_mapper.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/storage/secure_session_store.dart';
import 'package:stokflow/core/utils/transaction_number.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';

/// Implementasi [AuthRepository] terhadap Stockflow REST API (`/api/auth/*`) dengan
/// persistensi token di [SessionStore] (Android Keystore / iOS Keychain) dan cache
/// profil bisnis di Drift [AppDatabase] agar operasi offline-first langsung aktif.
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository({required this._dio, required this._store, required this._db});

  final Dio _dio;
  final SessionStore _store;
  final AppDatabase _db;

  final StreamController<AuthSession?> _controller = StreamController<AuthSession?>.broadcast();
  StoredSession? _cached;
  Future<void>? _loading;
  bool _loaded = false;
  bool _disposed = false;

  /// Membaca JWT aktif untuk [AuthInterceptor].
  Future<String?> readToken() async {
    await _ensureLoaded();
    return _cached?.token;
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final existing = _loading;
    if (existing != null) {
      await existing;
      return;
    }
    final future = _loadFromStore();
    _loading = future;
    try {
      await future;
    } finally {
      _loading = null;
    }
  }

  Future<void> _loadFromStore() async {
    var stored = await _store.read();
    if (stored != null) {
      // Pastikan baris bisnis ada di SQLite lokal walau DB baru dibuat ulang saat token masih ada.
      final existingBiz = await _db.businessDao.getById(stored.session.businessId);
      if (existingBiz == null) {
        await _db.businessDao.upsert(
          BusinessesCompanion.insert(
            id: stored.session.businessId,
            code: stored.session.businessCode,
            name: stored.session.businessName,
            businessType: Value(stored.session.businessType),
            address: Value(stored.session.address),
            logoPath: Value(stored.session.logoPath),
            status: BusinessStatus.active,
            updatedAt: clock.now().toUtc(),
          ),
        );
      } else {
        final hydrated = stored.session.copyWith(
          businessName: existingBiz.name,
          businessType: stored.session.businessType ?? existingBiz.businessType,
          address: stored.session.address ?? existingBiz.address,
          logoPath: stored.session.logoPath ?? existingBiz.logoPath,
        );
        if (hydrated != stored.session) {
          stored = StoredSession(token: stored.token, session: hydrated);
        }
      }
    }
    _cached = stored;
    _loaded = true;
  }

  @override
  Stream<AuthSession?> watchSession() {
    late StreamController<AuthSession?> subController;
    StreamSubscription<AuthSession?>? broadcastSub;

    subController = StreamController<AuthSession?>(
      onListen: () async {
        await _ensureLoaded();
        if (subController.isClosed) return;
        subController.add(_cached?.session);
        broadcastSub = _controller.stream.listen((session) {
          if (!subController.isClosed) subController.add(session);
        });
      },
      onCancel: () async {
        await broadcastSub?.cancel();
      },
    );

    return subController.stream;
  }

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    final trimmedId = identifier.trim();
    final errors = <String, String>{
      if (trimmedId.isEmpty) 'identifier': 'Email atau nomor HP wajib diisi.',
      if (password.isEmpty) 'password': 'Password wajib diisi.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final response = await guardApi(
      () => _dio.post<Map<String, dynamic>>('/auth/login', data: {'identifier': trimmedId, 'password': password}),
    );

    return _persistAuthResponse(response.data);
  }

  @override
  Future<AuthSession> register(RegisterInput input) async {
    final trimmedName = input.name.trim();
    final trimmedId = input.identifier.trim();
    final trimmedBizName = input.businessName.trim();
    final normalizedCode = input.businessCode.trim().toUpperCase();
    final errors = <String, String>{
      if (trimmedName.isEmpty) 'name': 'Nama wajib diisi.',
      if (trimmedId.isEmpty) 'identifier': 'Email atau nomor HP wajib diisi.',
      if (input.password.length < 6) 'password': 'Password minimal 6 karakter.',
      if (trimmedBizName.isEmpty) 'businessName': 'Nama toko wajib diisi.',
      if (!isValidBusinessCode(normalizedCode)) 'businessCode': 'Kode toko 2-10 karakter huruf besar atau angka.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final isEmail = trimmedId.contains('@');
    final trimmedType = input.businessType?.trim();
    final trimmedAddress = input.address?.trim();

    final response = await guardApi(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: {
          'name': trimmedName,
          if (isEmail) 'email': trimmedId else 'phone': trimmedId,
          'password': input.password,
          'business_name': trimmedBizName,
          'business_code': normalizedCode,
          if (trimmedType != null && trimmedType.isNotEmpty) 'business_type': trimmedType,
          if (trimmedAddress != null && trimmedAddress.isNotEmpty) 'address': trimmedAddress,
        },
      ),
    );

    return _persistAuthResponse(response.data);
  }

  @override
  Future<void> logout() async {
    // Best-effort ke server; logout offline tetap harus berhasil membersihkan token lokal.
    try {
      await _dio.post<void>('/auth/logout');
    } on Object {
      // Abaikan error jaringan/401 saat logout; sesi lokal tetap dibersihkan.
    }

    await _store.clear();
    _cached = null;
    _loaded = true;
    if (!_disposed && !_controller.isClosed) {
      _controller.add(null);
    }
  }

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) async {
    await _ensureLoaded();
    final stored = _cached;
    if (stored == null) {
      throw const UnauthorizedException('Sesi tidak aktif. Silakan masuk kembali.');
    }
    if (!stored.session.canEditProfile) {
      throw const ForbiddenException('Hanya Owner yang dapat mengubah profil toko.');
    }

    final trimmedUser = input.userName.trim();
    final trimmedBiz = input.businessName.trim();
    final trimmedType = _normalizeOptional(input.businessType);
    final trimmedAddress = _normalizeOptional(input.address);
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

    final nextLogoPath = input.updateLogo ? _normalizeOptional(input.logoPath) : stored.session.logoPath;
    final updatedSession = stored.session.copyWith(
      userName: trimmedUser,
      businessName: trimmedBiz,
      businessType: trimmedType,
      address: trimmedAddress,
      logoPath: nextLogoPath,
    );

    final existingBiz = await _db.businessDao.getById(updatedSession.businessId);
    await _db.businessDao.upsert(
      BusinessesCompanion.insert(
        id: updatedSession.businessId,
        code: updatedSession.businessCode,
        name: updatedSession.businessName,
        businessType: Value(updatedSession.businessType),
        address: Value(updatedSession.address),
        logoPath: Value(updatedSession.logoPath),
        status: existingBiz?.status ?? BusinessStatus.active,
        updatedAt: clock.now().toUtc(),
      ),
    );

    final nextStored = StoredSession(token: stored.token, session: updatedSession);
    await _store.save(nextStored);
    _cached = nextStored;
    _loaded = true;
    if (!_disposed && !_controller.isClosed) {
      _controller.add(updatedSession);
    }
    return updatedSession;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }

  Future<AuthSession> _persistAuthResponse(Map<String, dynamic>? body) async {
    final data = _asMap(body?['data']);
    final token = _requireString(data, 'token');
    final user = _asMap(data['user']);
    final business = _asMap(data['business']);

    final statusWire = _readString(business, 'status') ?? BusinessStatus.active.wire;
    final businessStatus = BusinessStatus.fromWire(statusWire);
    final businessId = _requireString(business, 'id');
    final existingBiz = await _db.businessDao.getById(businessId);
    final businessType =
        _normalizeOptional(_readString(business, 'business_type', 'businessType')) ?? existingBiz?.businessType;
    final address = _normalizeOptional(_readString(business, 'address')) ?? existingBiz?.address;
    final logoPath = existingBiz?.logoPath;

    final session = AuthSession(
      userId: _requireString(user, 'id'),
      userName: _requireString(user, 'name'),
      businessId: businessId,
      businessCode: _requireString(business, 'code'),
      businessName: _requireString(business, 'name'),
      role: UserRole.fromWire(_readString(user, 'role')),
      businessType: businessType,
      address: address,
      logoPath: logoPath,
    );

    await _db.businessDao.upsert(
      BusinessesCompanion.insert(
        id: session.businessId,
        code: session.businessCode,
        name: session.businessName,
        businessType: Value(session.businessType),
        address: Value(session.address),
        logoPath: Value(session.logoPath),
        status: businessStatus,
        updatedAt: clock.now().toUtc(),
      ),
    );

    final stored = StoredSession(token: token, session: session);
    await _store.save(stored);
    _cached = stored;
    _loaded = true;
    if (!_disposed && !_controller.isClosed) {
      _controller.add(session);
    }
    return session;
  }

  static String? _normalizeOptional(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static Map<String, dynamic> _asMap(Object? value) =>
      value is Map<String, dynamic> ? value : const <String, dynamic>{};

  static String? _readString(Map<String, dynamic> map, String k1, [String? k2]) {
    for (final key in [k1, ?k2]) {
      final v = map[key];
      if (v is String) return v;
    }
    return null;
  }

  static String _requireString(Map<String, dynamic> map, String k1, [String? k2]) {
    final v = _readString(map, k1, k2);
    if (v == null || v.isEmpty) {
      throw UnexpectedException('Respons autentikasi tidak lengkap ($k1).');
    }
    return v;
  }
}
