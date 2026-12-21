import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/constants/app_config.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/dio_client.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/storage/secure_session_store.dart';
import 'package:stokflow/data/repositories/remote_auth_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';

typedef _Handler = ({int status, String body}) Function(RequestOptions options, Map<String, dynamic>? body);

class _FakeAuthAdapter implements HttpClientAdapter {
  _FakeAuthAdapter(this._handler);

  final _Handler _handler;
  final List<(RequestOptions, Map<String, dynamic>?)> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = options.data is Map<String, dynamic> ? options.data as Map<String, dynamic> : null;
    requests.add((options, data));
    final res = _handler(options, data);
    return ResponseBody.fromString(
      res.body,
      res.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final _config = AppConfig(
  apiBaseUrl: 'https://api.test/api',
  requestTimeout: const Duration(seconds: 5),
  syncInterval: const Duration(seconds: 30),
);

Map<String, dynamic> _authSuccessPayload({String token = 'jwt.abc.123', String code = 'TMJ01'}) => {
  'success': true,
  'message': 'Berhasil.',
  'data': {
    'token': token,
    'user': {'id': 'u-1', 'name': 'Budi Santoso', 'email': 'budi@toko.id', 'role': 'OWNER', 'status': 'ACTIVE'},
    'business': {
      'id': 'b-1',
      'code': code,
      'name': 'Toko Maju Jaya',
      'business_type': 'ritel',
      'address': 'Jl. Merdeka 1',
      'status': 'ACTIVE',
    },
  },
};

void main() {
  late AppDatabase db;
  late InMemorySessionStore store;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = InMemorySessionStore();
  });

  tearDown(() async {
    await db.close();
  });

  RemoteAuthRepository createRepo(_FakeAuthAdapter adapter) {
    late final RemoteAuthRepository repo;
    final dio = createDio(config: _config, readToken: () => repo.readToken(), adapter: adapter);
    repo = RemoteAuthRepository(dio: dio, store: store, db: db);
    return repo;
  }

  test('login menyimpan token ke SessionStore, upsert Businesses ke Drift, dan emit ke watchSession', () async {
    final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: jsonEncode(_authSuccessPayload())));
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    final emitted = <AuthSession?>[];
    final sub = repo.watchSession().listen(emitted.add);
    addTearDown(sub.cancel);
    await Future<void>.delayed(Duration.zero);
    expect(emitted, [null]);

    final session = await repo.login(identifier: 'budi@toko.id', password: 'Password123!');
    await Future<void>.delayed(Duration.zero);

    expect(session.businessCode, 'TMJ01');
    expect(await repo.readToken(), 'jwt.abc.123');
    expect((await store.read())?.token, 'jwt.abc.123');
    expect(emitted.last, session);

    final bizRow = await db.businessDao.getById('b-1');
    expect(bizRow, isNotNull);
    expect(bizRow!.code, 'TMJ01');
    expect(bizRow.status, BusinessStatus.active);
    expect(bizRow.businessType, 'ritel');
  });

  test('register memetakan email vs phone dari identifier dan menormalisasi kode bisnis ke huruf besar', () async {
    final adapter = _FakeAuthAdapter((_, _) => (status: 201, body: jsonEncode(_authSuccessPayload(code: 'WRG01'))));
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    await repo.register(
      const RegisterInput(
        name: 'Siti',
        identifier: '081234567890',
        password: 'Password123!',
        businessName: 'Warung Siti',
        businessCode: 'wrg01',
        businessType: 'kuliner',
      ),
    );

    final sent = adapter.requests.single.$2!;
    expect(sent['phone'], '081234567890');
    expect(sent.containsKey('email'), isFalse);
    expect(sent['business_code'], 'WRG01');
    expect(sent['business_type'], 'kuliner');
  });

  test('cold start memulihkan sesi dari SessionStore dan memastikan baris Businesses ada di Drift', () async {
    await store.save(
      const StoredSession(
        token: 'saved.jwt',
        session: AuthSession(
          userId: 'u-9',
          userName: 'Adi',
          businessId: 'b-9',
          businessCode: 'ADI01',
          businessName: 'Toko Adi',
        ),
      ),
    );
    final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: '{"success":true}'));
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    final restored = await repo.watchSession().first;
    expect(restored?.businessId, 'b-9');
    expect(await repo.readToken(), 'saved.jwt');
    final biz = await db.businessDao.getById('b-9');
    expect(biz, isNotNull);
    expect(biz!.status, BusinessStatus.active);
  });

  test('logout membersihkan SessionStore walau server offline dan mempertahankan data SQLite', () async {
    final adapter = _FakeAuthAdapter((options, _) {
      if (options.path == '/auth/login') return (status: 200, body: jsonEncode(_authSuccessPayload()));
      return (status: 503, body: '{"success":false}');
    });
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    await repo.login(identifier: 'budi@toko.id', password: 'Password123!');
    await repo.logout();

    expect(await store.read(), isNull);
    expect(await repo.readToken(), isNull);
    // Data bisnis lokal tidak dihapus saat logout (FR-02).
    expect(await db.businessDao.getById('b-1'), isNotNull);
  });

  test('login 401 dan register 409 memetakan AppException yang tepat', () async {
    final adapter = _FakeAuthAdapter((options, _) {
      if (options.path == '/auth/login') return (status: 401, body: '{"success":false,"message":"Password salah."}');
      return (status: 409, body: '{"success":false,"message":"Kode bisnis sudah dipakai."}');
    });
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    await expectLater(repo.login(identifier: 'a@b.id', password: 'wrong'), throwsA(isA<UnauthorizedException>()));
    await expectLater(
      repo.register(
        const RegisterInput(
          name: 'Budi',
          identifier: 'a@b.id',
          password: 'Password123!',
          businessName: 'Toko',
          businessCode: 'TMJ01',
        ),
      ),
      throwsA(isA<ConflictException>()),
    );
  });

  test(
    'updateProfile memperbarui sesi, SecureSessionStore, Drift Businesses, dan logo bertahan saat login ulang',
    () async {
      final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: jsonEncode(_authSuccessPayload())));
      final repo = createRepo(adapter);
      addTearDown(repo.dispose);

      await repo.login(identifier: 'budi@toko.id', password: 'Password123!');

      final updated = await repo.updateProfile(
        const UpdateProfileInput(
          userName: 'Budi Pemilik',
          businessName: 'Toko Maju Berkah',
          businessType: 'grosir',
          address: 'Jl. Sudirman No. 9',
          logoPath: '/tmp/logo_b-1_123.jpg',
          updateLogo: true,
        ),
      );

      expect(updated.businessName, 'Toko Maju Berkah');
      expect(updated.userName, 'Budi Pemilik');
      expect(updated.businessType, 'grosir');
      expect(updated.address, 'Jl. Sudirman No. 9');
      expect(updated.logoPath, '/tmp/logo_b-1_123.jpg');
      expect((await store.read())?.session, updated);

      final bizRow = await db.businessDao.getById('b-1');
      expect(bizRow?.name, 'Toko Maju Berkah');
      expect(bizRow?.businessType, 'grosir');
      expect(bizRow?.address, 'Jl. Sudirman No. 9');
      expect(bizRow?.logoPath, '/tmp/logo_b-1_123.jpg');

      // Validasi nama kosong ditolak.
      await expectLater(
        repo.updateProfile(const UpdateProfileInput(userName: '  ', businessName: '')),
        throwsA(isA<ValidationException>()),
      );

      // Logout lalu login ulang -> logoPath lokal tetap dipertahankan di perangkat.
      await repo.logout();
      final relogged = await repo.login(identifier: 'budi@toko.id', password: 'Password123!');
      expect(relogged.logoPath, '/tmp/logo_b-1_123.jpg');
    },
  );

  test('updateProfile menolak peran STAFF dengan ForbiddenException', () async {
    await store.save(
      const StoredSession(
        token: 'staff.jwt',
        session: AuthSession(
          userId: 'u-staff',
          userName: 'Rina Staf',
          businessId: 'b-1',
          businessCode: 'TMJ01',
          businessName: 'Toko Maju',
          role: UserRole.staff,
        ),
      ),
    );
    final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: '{"success":true}'));
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    await expectLater(
      repo.updateProfile(const UpdateProfileInput(userName: 'Rina', businessName: 'Toko Baru')),
      throwsA(isA<ForbiddenException>()),
    );
  });

  test(
    'updateProfile memperbarui sesi, SecureSessionStore, Drift Businesses, dan logo bertahan saat login ulang',
    () async {
      final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: jsonEncode(_authSuccessPayload())));
      final repo = createRepo(adapter);
      addTearDown(repo.dispose);

      await repo.login(identifier: 'budi@toko.id', password: 'Password123!');

      final updated = await repo.updateProfile(
        const UpdateProfileInput(
          userName: 'Budi Pemilik',
          businessName: 'Toko Maju Berkah',
          businessType: 'grosir',
          address: 'Jl. Sudirman No. 9',
          logoPath: '/tmp/logo_b-1_123.jpg',
          updateLogo: true,
        ),
      );

      expect(updated.businessName, 'Toko Maju Berkah');
      expect(updated.userName, 'Budi Pemilik');
      expect(updated.businessType, 'grosir');
      expect(updated.address, 'Jl. Sudirman No. 9');
      expect(updated.logoPath, '/tmp/logo_b-1_123.jpg');
      expect((await store.read())?.session, updated);

      final bizRow = await db.businessDao.getById('b-1');
      expect(bizRow?.name, 'Toko Maju Berkah');
      expect(bizRow?.businessType, 'grosir');
      expect(bizRow?.address, 'Jl. Sudirman No. 9');
      expect(bizRow?.logoPath, '/tmp/logo_b-1_123.jpg');

      // Validasi nama kosong ditolak.
      await expectLater(
        repo.updateProfile(const UpdateProfileInput(userName: '  ', businessName: '')),
        throwsA(isA<ValidationException>()),
      );

      // Logout lalu login ulang -> logoPath lokal tetap dipertahankan di perangkat.
      await repo.logout();
      final relogged = await repo.login(identifier: 'budi@toko.id', password: 'Password123!');
      expect(relogged.logoPath, '/tmp/logo_b-1_123.jpg');
    },
  );

  test('updateProfile menolak peran STAFF dengan ForbiddenException', () async {
    await store.save(
      const StoredSession(
        token: 'staff.jwt',
        session: AuthSession(
          userId: 'u-staff',
          userName: 'Rina Staf',
          businessId: 'b-1',
          businessCode: 'TMJ01',
          businessName: 'Toko Maju',
          role: UserRole.staff,
        ),
      ),
    );
    final adapter = _FakeAuthAdapter((_, _) => (status: 200, body: '{"success":true}'));
    final repo = createRepo(adapter);
    addTearDown(repo.dispose);

    await expectLater(
      repo.updateProfile(const UpdateProfileInput(userName: 'Rina', businessName: 'Toko Baru')),
      throwsA(isA<ForbiddenException>()),
    );
  });
}
