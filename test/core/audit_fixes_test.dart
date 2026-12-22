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
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';

class _PoisonPillSyncRemote implements SyncRemote {
  _PoisonPillSyncRemote({required this.poisonId});

  final String poisonId;
  final List<String> syncedIds = [];

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) async {
    if (products.any((p) => p.id == poisonId)) {
      throw const NetworkException('Server error 500', true);
    }
    for (final p in products) {
      syncedIds.add(p.id);
    }
    return [for (final p in products) PushItemResult.ok(p.id)];
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) async => const [];

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async =>
      PullPage(serverTime: DateTime.utc(2026, 12, 22, 12), products: const [], transactions: const [], hasMore: false);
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

  group('SyncEngine — Isolasi HTTP 5xx Poison Pill', () {
    test('item yang terus menerus 500 dikarantina ke FAILED setelah 3 percobaan tanpa memblokir item lain', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.businessDao.upsert(
        BusinessesCompanion.insert(
          id: kDemoSession.businessId,
          code: kDemoSession.businessCode,
          name: kDemoSession.businessName,
          status: BusinessStatus.active,
          updatedAt: DateTime.utc(2026, 12, 22),
        ),
      );

      final prodRepo = DriftProductRepository(db, kDemoSession);
      final poison = await prodRepo.create(
        const ProductInput(name: 'Item Rusak 500', unit: 'pcs', sellingPrice: 5000),
        initialStock: 1,
      );
      final remote = _PoisonPillSyncRemote(poisonId: poison.id);
      final reporter = ErrorReporter();
      final engine = SyncEngine(
        db: db,
        remote: remote,
        session: kDemoSession,
        maxConsecutiveServerErrors: 3,
        errorReporter: reporter,
      );

      // Percobaan 1 & 2: dianggap gangguan sementara (tetap PENDING, offline=true).
      expect((await engine.run()).offline, isTrue);
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);
      expect((await engine.run()).offline, isTrue);
      expect((await prodRepo.watchProduct(poison.id).first)!.syncStatus, SyncStatus.pending);

      // Percobaan 3: dikarantina menjadi FAILED (SERVER_ERROR) & tercatat di ErrorReporter.
      expect((await engine.run()).ok, isTrue);
      final quarantined = (await prodRepo.watchProduct(poison.id).first)!;
      expect(quarantined.syncStatus, SyncStatus.failed);
      expect(quarantined.syncErrorCode, 'SERVER_ERROR');
      expect(reporter.count, 1);

      // Item sehat baru setelahnya langsung tersinkron tanpa terblokir.
      final healthy = await prodRepo.create(
        const ProductInput(name: 'Item Sehat', unit: 'pcs', sellingPrice: 7000),
        initialStock: 2,
      );
      expect((await engine.run()).ok, isTrue);
      expect((await prodRepo.watchProduct(healthy.id).first)!.syncStatus, SyncStatus.synced);
      expect(remote.syncedIds, [healthy.id]);
    });
  });
}
