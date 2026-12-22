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
    return PullPage(
      serverTime: DateTime.utc(2026, 12, 22, 12),
      products: const [],
      transactions: const [],
      hasMore: false,
    );
  }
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
    test('item yang terus menerus 500 saat server sehat dikarantina ke FAILED setelah 3 percobaan tanpa memblokir item lain', () async {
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

      // Siklus 1: item sehat langsung SYNCED (tidak terblokir); poison tetap PENDING (count=1).
      expect((await engine.run()).ok, isTrue);
      expect((await prodRepo.watchProduct(healthy.id).first)!.syncStatus, SyncStatus.synced);
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);
      expect(remote.syncedProductIds, [healthy.id]);

      // Siklus 2: poison gagal lagi saat server sehat (count=2, tetap PENDING).
      expect((await engine.run()).offline, isTrue);
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);

      // Siklus 3: poison dikarantina menjadi FAILED (SERVER_ERROR) & tercatat di ErrorReporter.
      expect((await engine.run()).ok, isTrue);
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
          expect((await engine.run()).offline, isTrue);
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

        // Server pulih tetapi badTx memang poison pill -> goodTx langsung SYNCED, badTx dikarantina di siklus 3.
        remote
          ..pushOutage = false
          ..pullOutage = false
          ..poisonTxIds.add(badTx.id);
        expect((await engine.run()).ok, isTrue);
        expect((await txRepo.watchTransaction(goodTx.id).first)!.syncStatus, SyncStatus.synced);
        expect((await txRepo.watchTransaction(badTx.id).first)!.syncStatus, SyncStatus.pending);

        expect((await engine.run()).offline, isTrue);
        expect((await engine.run()).ok, isTrue);
        final failed = (await txRepo.watchTransaction(badTx.id).first)!;
        expect(failed.syncStatus, SyncStatus.failed);
        expect(failed.syncErrorCode, 'SERVER_ERROR');
      },
    );
  });
}
