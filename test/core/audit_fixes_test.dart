import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/constants/app_config.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/observability/error_reporter.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/data/datasources/remote/http_sync_remote.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/drift_product_repository.dart';
import 'package:stokflow/data/repositories/drift_transaction_repository.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';

class _ConfigurableSyncRemote implements SyncRemote {
  _ConfigurableSyncRemote({Set<String>? poisonIds, Set<String>? poisonTxIds})
    : poisonIds = poisonIds ?? <String>{},
      poisonTxIds = poisonTxIds ?? <String>{};

  final Set<String> poisonIds;
  final Set<String> poisonTxIds;
  bool pushOutage = false;
  bool pullOutage = false;

  /// Tulisan mulai gagal tepat setelah satu push produk diterima.
  bool breakWritesAfterProductPush = false;
  DateTime serverTime = DateTime.utc(2026, 12, 22, 12);
  final List<String> syncedProductIds = [];
  final List<String> syncedTxIds = [];

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) async {
    if (pushOutage || products.any((p) => poisonIds.contains(p.id))) {
      throw const NetworkException('Server error 500', true);
    }
    for (final p in products) {
      syncedProductIds.add(p.id);
    }
    if (breakWritesAfterProductPush) pushOutage = true;
    return [for (final p in products) PushItemResult.ok(p.id)];
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) async {
    if (pushOutage || transactions.any((t) => poisonTxIds.contains(t.id))) {
      throw const NetworkException('Server error 500', true);
    }
    for (final t in transactions) {
      syncedTxIds.add(t.id);
    }
    return [for (final t in transactions) PushItemResult.ok(t.id, serverNumber: t.number)];
  }

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    if (pullOutage) {
      throw const NetworkException('Server error 500', true);
    }
    return PullPage(serverTime: serverTime, products: const [], transactions: const [], hasMore: false);
  }
}

/// Push lewat [HttpSyncRemote] asli, pull lewat fake.
class _HttpPushRemote implements SyncRemote {
  _HttpPushRemote(this._http, this._pull);

  final HttpSyncRemote _http;
  final SyncRemote _pull;

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) => _http.pushProducts(products);

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) =>
      _http.pushTransactions(transactions);

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) => _pull.pull(since: since, cursor: cursor);
}

/// PUT dijawab HTTP 500 bila [fails] bernilai benar, selain itu 200.
class _PutAdapter implements HttpClientAdapter {
  _PutAdapter(this.fails);

  final bool Function(String path) fails;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final status = fails(options.path) ? 500 : 200;
    return ResponseBody.fromString(
      '{"success":${status == 200}}',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<AppDatabase> _openSeededDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.businessDao.upsert(
    BusinessesCompanion.insert(
      id: kDemoSession.businessId,
      code: kDemoSession.businessCode,
      name: kDemoSession.businessName,
      status: BusinessStatus.active,
      updatedAt: DateTime.utc(2026, 12, 22),
    ),
  );
  return db;
}

void main() {
  group('FeatureFlags — Sembunyikan Layar Tanpa Backend di Build Produksi', () {
    test('appRedirect mengalihkan /forgot-password, /staff, dan /admin saat productionDefaults aktif', () {
      const prod = FeatureFlags.productionDefaults();
      expect(
        appRedirect(session: const AsyncData(null), location: AppRoutes.forgotPassword, flags: prod),
        AppRoutes.login,
      );
      expect(
        appRedirect(session: const AsyncData(kDemoSession), location: AppRoutes.staff, flags: prod),
        AppRoutes.profile,
      );
      expect(
        appRedirect(
          session: AsyncData(kDemoSession.copyWith(role: UserRole.superAdmin)),
          location: AppRoutes.admin,
          flags: prod,
        ),
        AppRoutes.profile,
      );
    });

    testWidgets('AuthScreen dan ProfileScreen menyembunyikan tombol unbacked saat productionDefaults aktif', (
      tester,
    ) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      backend.session = null;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureFlagsProvider.overrideWithValue(const FeatureFlags.productionDefaults()),
            authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
          ],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth-forgot-password')), findsNothing);

      // ProfileScreen (SUPER_ADMIN sekalipun) menyembunyikan Staff & Admin saat flag produksi off.
      backend.session = kDemoSession.copyWith(role: UserRole.superAdmin);
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('profile-prod-scope'),
          overrides: [
            featureFlagsProvider.overrideWithValue(const FeatureFlags.productionDefaults()),
            authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
            syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
          ],
          child: MaterialApp(theme: buildAppTheme(), home: const ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile-open-staff')), findsNothing);
      expect(find.byKey(const Key('profile-open-admin')), findsNothing);
      expect(find.byKey(const Key('profile-open-reports')), findsOneWidget);
    });
  });

  group('SyncEngine — Isolasi HTTP 500 Poison Pill vs Outage Server', () {
    test('item yang terus 500 dikarantina ke FAILED setelah 3 kali disusul unggahan yang diterima', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final poison = await prodRepo.create(
        const ProductInput(name: 'Item Rusak 500', unit: 'pcs', sellingPrice: 5000),
        initialStock: 1,
      );
      final healthy = await prodRepo.create(
        const ProductInput(name: 'Item Sehat', unit: 'pcs', sellingPrice: 7000),
        initialStock: 2,
      );
      final remote = _ConfigurableSyncRemote(poisonIds: {poison.id});
      final reporter = ErrorReporter();
      final engine = SyncEngine(
        db: db,
        remote: remote,
        session: kDemoSession,
        maxConsecutiveServerErrors: 3,
        errorReporter: reporter,
      );

      // Siklus 1: item sehat langsung SYNCED (tidak terblokir); poison dihitung 1.
      expect((await engine.run()).ok, isTrue);
      expect((await prodRepo.watchProduct(healthy.id).first)!.syncStatus, SyncStatus.synced);
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);
      expect(remote.syncedProductIds, [healthy.id]);

      // Tanpa unggahan lain yang diterima hitungan berhenti: tidak dikarantina, dan bukan "offline".
      for (var i = 0; i < 4; i++) {
        final idle = await engine.run();
        expect(idle.offline, isFalse);
        expect(idle.retryLater, isTrue);
      }
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);
      expect(reporter.count, 0);

      // Dua unggahan sehat berikutnya menjadi hitungan ke-2 dan ke-3.
      for (final name in ['Sehat 2', 'Sehat 3']) {
        await prodRepo.create(ProductInput(name: name, unit: 'pcs', sellingPrice: 7000));
        expect((await engine.run()).ok, isTrue);
      }
      final quarantined = (await prodRepo.watchProduct(poison.id).first)!;
      expect(quarantined.syncStatus, SyncStatus.failed);
      expect(quarantined.syncErrorCode, 'SERVER_ERROR');
      expect(reporter.count, 1);
    });

    test(
      'outage server (HTTP 500 total maupun khusus tulis) TIDAK boleh menandai produk sehat sebagai FAILED',
      () async {
        final db = await _openSeededDb();
        addTearDown(db.close);

        final prodRepo = DriftProductRepository(db, kDemoSession);
        final p1 = await prodRepo.create(const ProductInput(name: 'Produk A', unit: 'pcs', sellingPrice: 5000));
        final p2 = await prodRepo.create(const ProductInput(name: 'Produk B', unit: 'pcs', sellingPrice: 6000));
        final p3 = await prodRepo.create(const ProductInput(name: 'Produk C', unit: 'pcs', sellingPrice: 7000));
        final remote = _ConfigurableSyncRemote()
          ..pushOutage = true
          ..pullOutage = true;
        final reporter = ErrorReporter();
        final engine = SyncEngine(
          db: db,
          remote: remote,
          session: kDemoSession,
          maxConsecutiveServerErrors: 3,
          errorReporter: reporter,
        );

        // 5 siklus berturut-turut saat outage total (push & pull 500): SEMUA tetap PENDING.
        for (var i = 0; i < 5; i++) {
          expect((await engine.run()).offline, isTrue);
        }
        // 5 siklus tambahan saat outage tulis saja (push 500, pull 200): SEMUA tetap PENDING.
        remote.pullOutage = false;
        for (var i = 0; i < 5; i++) {
          final outcome = await engine.run();
          expect(outcome.offline, isFalse);
          expect(outcome.retryLater, isTrue);
        }
        for (final id in [p1.id, p2.id, p3.id]) {
          expect((await prodRepo.watchProduct(id).first)!.syncStatus, SyncStatus.pending);
        }
        expect(reporter.count, 0);

        // Begitu server pulih, seluruh 3 produk otomatis terunggah menjadi SYNCED tanpa klik Retry.
        remote.pushOutage = false;
        expect((await engine.run()).ok, isTrue);
        for (final id in [p1.id, p2.id, p3.id]) {
          expect((await prodRepo.watchProduct(id).first)!.syncStatus, SyncStatus.synced);
        }
      },
    );

    test('outage total saat hanya 1 produk dalam antrean TIDAK mengkarantina item sehat tersebut', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final single = await prodRepo.create(const ProductInput(name: 'Produk Tunggal', unit: 'pcs', sellingPrice: 5000));
      final remote = _ConfigurableSyncRemote()
        ..pushOutage = true
        ..pullOutage = true;
      final engine = SyncEngine(db: db, remote: remote, session: kDemoSession, maxConsecutiveServerErrors: 3);

      for (var i = 0; i < 5; i++) {
        expect((await engine.run()).offline, isTrue);
      }
      expect((await prodRepo.watchProduct(single.id).first)!.syncStatus, SyncStatus.pending);

      remote
        ..pushOutage = false
        ..pullOutage = false;
      expect((await engine.run()).ok, isTrue);
      expect((await prodRepo.watchProduct(single.id).first)!.syncStatus, SyncStatus.synced);
    });

    test(
      'transaksi: outage membiarkan PENDING; poison pill tunggal diisolasi tanpa memblokir transaksi sehat',
      () async {
        final db = await _openSeededDb();
        addTearDown(db.close);

        final prodRepo = DriftProductRepository(db, kDemoSession);
        final txRepo = DriftTransactionRepository(db, kDemoSession);
        final p = await prodRepo.create(
          const ProductInput(name: 'Gula Pasir', unit: 'kg', sellingPrice: 16000),
          initialStock: 20,
        );
        final remote = _ConfigurableSyncRemote();
        final engine = SyncEngine(db: db, remote: remote, session: kDemoSession, maxConsecutiveServerErrors: 3);
        expect((await engine.run()).ok, isTrue);

        final badTx = await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: p.id, quantity: 1)],
          ),
        );
        final goodTx = await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: p.id, quantity: 2)],
          ),
        );

        // Outage total selama 4 siklus -> kedua transaksi tetap PENDING.
        remote
          ..pushOutage = true
          ..pullOutage = true;
        for (var i = 0; i < 4; i++) {
          expect((await engine.run()).offline, isTrue);
        }
        expect((await txRepo.watchTransaction(badTx.id).first)!.syncStatus, SyncStatus.pending);
        expect((await txRepo.watchTransaction(goodTx.id).first)!.syncStatus, SyncStatus.pending);

        // Server pulih tetapi badTx memang poison pill -> goodTx langsung SYNCED, badTx dihitung 1.
        remote
          ..pushOutage = false
          ..pullOutage = false
          ..poisonTxIds.add(badTx.id);
        expect((await engine.run()).ok, isTrue);
        expect((await txRepo.watchTransaction(goodTx.id).first)!.syncStatus, SyncStatus.synced);
        expect((await txRepo.watchTransaction(badTx.id).first)!.syncStatus, SyncStatus.pending);

        // Dua penjualan berikutnya menjadi hitungan ke-2 dan ke-3.
        for (var i = 0; i < 2; i++) {
          await txRepo.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: p.id, quantity: 1)],
            ),
          );
          expect((await engine.run()).ok, isTrue);
        }
        final failed = (await txRepo.watchTransaction(badTx.id).first)!;
        expect(failed.syncStatus, SyncStatus.failed);
        expect(failed.syncErrorCode, 'SERVER_ERROR');
      },
    );

    test('outage tulis saat hanya 1 item dalam antrean TIDAK mengkarantina item tersebut', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final single = await prodRepo.create(const ProductInput(name: 'Produk Tunggal', unit: 'pcs', sellingPrice: 5000));
      // POST ditolak 500, tetapi pull tetap dijawab sehingga health check lolos.
      final remote = _ConfigurableSyncRemote()..pushOutage = true;
      final reporter = ErrorReporter();
      final engine = SyncEngine(db: db, remote: remote, session: kDemoSession, errorReporter: reporter);

      for (var i = 0; i < 5; i++) {
        final outcome = await engine.run();
        expect(outcome.offline, isFalse);
        expect(outcome.retryLater, isTrue);
      }
      expect((await prodRepo.watchProduct(single.id).first)!.syncStatus, SyncStatus.pending);
      expect(reporter.count, 0);

      remote.pushOutage = false;
      expect((await engine.run()).ok, isTrue);
      expect((await prodRepo.watchProduct(single.id).first)!.syncStatus, SyncStatus.synced);
    });

    test('dua record rusak tidak menahan penjualan maupun unduhan, lalu dikarantina pada hitungan ke-3', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final txRepo = DriftTransactionRepository(db, kDemoSession);
      final gula = await prodRepo.create(
        const ProductInput(name: 'Gula Pasir', unit: 'kg', sellingPrice: 16000),
        initialStock: 20,
      );
      final remote = _ConfigurableSyncRemote();
      final engine = SyncEngine(db: db, remote: remote, session: kDemoSession);
      expect((await engine.run()).ok, isTrue);

      final sale = await txRepo.createTransaction(
        NewTransaction(
          type: TransactionType.stockOut,
          items: [NewTransactionItem(productId: gula.id, quantity: 1)],
        ),
      );
      final bad1 = await prodRepo.create(const ProductInput(name: 'Rusak 1', unit: 'pcs', sellingPrice: 1000));
      final bad2 = await prodRepo.create(const ProductInput(name: 'Rusak 2', unit: 'pcs', sellingPrice: 1000));
      remote
        ..poisonIds.addAll([bad1.id, bad2.id])
        ..serverTime = DateTime.utc(2026, 12, 22, 13);

      // Siklus 1: penjualan tetap terkirim dan pull tetap berjalan.
      expect((await engine.run()).ok, isTrue);
      expect((await txRepo.watchTransaction(sale.id).first)!.syncStatus, SyncStatus.synced);
      expect((await db.syncQueueDao.lastPullServerTime(kDemoSession.businessId))?.toUtc(), remote.serverTime);

      // Tanpa unggahan lain, hitungan berhenti di 1.
      expect((await engine.run()).retryLater, isTrue);
      expect((await engine.run()).retryLater, isTrue);
      expect((await prodRepo.watchProduct(bad1.id).first)!.syncStatus, SyncStatus.pending);

      // Dua penjualan berikutnya: hitungan ke-2 dan ke-3, lalu dikarantina.
      for (var i = 0; i < 2; i++) {
        await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: gula.id, quantity: 1)],
          ),
        );
        expect((await engine.run()).ok, isTrue);
      }
      for (final id in [bad1.id, bad2.id]) {
        final product = (await prodRepo.watchProduct(id).first)!;
        expect(product.syncStatus, SyncStatus.failed);
        expect(product.syncErrorCode, 'SERVER_ERROR');
      }
    });

    test('edit produk yang selalu HTTP 500 tetap dikarantina walau dikirim bersama edit yang sehat', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final bad = await prodRepo.create(const ProductInput(name: 'Edit Rusak', unit: 'pcs', sellingPrice: 1000));
      final good = await prodRepo.create(const ProductInput(name: 'Edit Sehat', unit: 'pcs', sellingPrice: 1000));
      // Sync awal agar keduanya dikenal server dan perubahan berikutnya dikirim sebagai PUT.
      final fake = _ConfigurableSyncRemote();
      expect((await SyncEngine(db: db, remote: fake, session: kDemoSession).run()).ok, isTrue);
      await prodRepo.update(bad.id, const ProductInput(name: 'Edit Rusak', unit: 'pcs', sellingPrice: 1500));

      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api'))
        ..httpClientAdapter = _PutAdapter((path) => path.endsWith(bad.id));
      final engine = SyncEngine(db: db, remote: _HttpPushRemote(HttpSyncRemote(dio), fake), session: kDemoSession);

      for (var cycle = 1; cycle <= 3; cycle++) {
        await prodRepo.update(good.id, ProductInput(name: 'Edit Sehat', unit: 'pcs', sellingPrice: 1000 + cycle));
        expect((await engine.run()).ok, isTrue);
        expect((await prodRepo.watchProduct(good.id).first)!.syncStatus, SyncStatus.synced);
        final status = (await prodRepo.watchProduct(bad.id).first)!.syncStatus;
        expect(status, cycle < 3 ? SyncStatus.pending : SyncStatus.failed);
      }
      expect((await prodRepo.watchProduct(bad.id).first)!.syncErrorCode, 'SERVER_ERROR');
    });

    test('server mati di tengah siklus tidak membuat edit yang sehat dikarantina', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final ids = <String>[];
      for (final name in ['E1', 'E2', 'E3']) {
        ids.add((await prodRepo.create(ProductInput(name: name, unit: 'pcs', sellingPrice: 1000))).id);
      }
      final fake = _ConfigurableSyncRemote();
      expect((await SyncEngine(db: db, remote: fake, session: kDemoSession).run()).ok, isTrue);
      for (final (i, id) in ids.indexed) {
        await prodRepo.update(id, ProductInput(name: 'E${i + 1}', unit: 'pcs', sellingPrice: 1500));
      }

      // PUT pertama diterima, lalu database mati: semua permintaan berikutnya 500, termasuk pull.
      var puts = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api'))
        ..httpClientAdapter = _PutAdapter((_) {
          if (++puts == 1) return false;
          fake.pullOutage = true;
          return true;
        });
      final reporter = ErrorReporter();
      final engine = SyncEngine(
        db: db,
        remote: _HttpPushRemote(HttpSyncRemote(dio), fake),
        session: kDemoSession,
        errorReporter: reporter,
      );

      for (var i = 0; i < 5; i++) {
        expect((await engine.run()).offline, isTrue);
      }
      for (final id in ids.skip(1)) {
        expect((await prodRepo.watchProduct(id).first)!.syncStatus, SyncStatus.pending);
      }
      expect(reporter.count, 0);
    });

    test('tulisan yang mati setelah satu unggahan diterima tidak mengkarantina penjualan', () async {
      final db = await _openSeededDb();
      addTearDown(db.close);

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final txRepo = DriftTransactionRepository(db, kDemoSession);
      final gula = await prodRepo.create(
        const ProductInput(name: 'Gula Pasir', unit: 'kg', sellingPrice: 16000),
        initialStock: 20,
      );
      final remote = _ConfigurableSyncRemote();
      final reporter = ErrorReporter();
      final engine = SyncEngine(db: db, remote: remote, session: kDemoSession, errorReporter: reporter);
      expect((await engine.run()).ok, isTrue);

      final saleIds = <String>[];
      for (var i = 0; i < 3; i++) {
        final sale = await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: gula.id, quantity: 1)],
          ),
        );
        saleIds.add(sale.id);
      }
      await prodRepo.create(const ProductInput(name: 'Produk Baru', unit: 'pcs', sellingPrice: 1000));
      remote.breakWritesAfterProductPush = true;

      for (var i = 0; i < 5; i++) {
        await engine.run();
      }
      for (final id in saleIds) {
        expect((await txRepo.watchTransaction(id).first)!.syncStatus, SyncStatus.pending);
      }
      expect(reporter.count, 0);
    });
  });
}
