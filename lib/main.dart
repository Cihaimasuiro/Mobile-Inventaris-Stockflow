import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/constants/app_config.dart';
import 'core/di/providers.dart';
import 'core/network/dio_client.dart';
import 'core/observability/error_reporter.dart';
import 'core/security/app_lock_store.dart';
import 'core/storage/app_database.dart';
import 'core/storage/secure_session_store.dart';
import 'data/datasources/remote/http_sync_remote.dart';
import 'data/repositories/drift_audit_log_repository.dart';
import 'data/repositories/drift_batch_repository.dart';
import 'data/repositories/drift_category_repository.dart';
import 'data/repositories/drift_product_repository.dart';
import 'data/repositories/drift_purchase_order_repository.dart';
import 'data/repositories/drift_staff_repository.dart';
import 'data/repositories/drift_super_admin_repository.dart';
import 'data/repositories/drift_supplier_repository.dart';
import 'data/repositories/drift_sync_repository.dart';
import 'data/repositories/drift_transaction_repository.dart';
import 'data/repositories/remote_auth_repository.dart';
import 'data/repositories/sync_engine.dart';
import 'domain/entities/audit_log.dart';
import 'domain/entities/auth_session.dart';
import 'domain/entities/category.dart';
import 'domain/entities/enums.dart';
import 'domain/entities/product_batch.dart';
import 'domain/entities/purchase_order.dart';
import 'domain/entities/staff_member.dart';
import 'domain/entities/stock_transaction.dart';
import 'domain/entities/super_admin_models.dart';
import 'domain/entities/supplier.dart';
import 'domain/entities/sync_summary.dart';
import 'domain/repositories/audit_log_repository.dart';
import 'domain/repositories/batch_repository.dart';
import 'domain/repositories/category_repository.dart';
import 'domain/repositories/purchase_order_repository.dart';
import 'domain/repositories/staff_repository.dart';
import 'domain/repositories/super_admin_repository.dart';
import 'domain/repositories/supplier_repository.dart';
import 'domain/repositories/sync_repository.dart';

/// Repository asli dibuat PER SESI: bisnis dan pengguna datang dari [AuthSession],
/// bukan parameter method. Saat sesi berubah, provider ini dibangun ulang otomatis.
AuthSession _requireSession(Ref ref) =>
    ref.watch(sessionProvider).value ?? (throw StateError('Repository diminta saat belum login.'));

/// Placeholder aman saat pengguna belum login atau sedang berpindah ke layar login saat logout.
class _IdleSyncRepository implements SyncRepository {
  const _IdleSyncRepository();

  @override
  Stream<SyncSummary> watchSummary() => Stream<SyncSummary>.value(const SyncSummary());

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> retryFailed() async {}
}

class _IdleAuditLogRepository implements AuditLogRepository {
  const _IdleAuditLogRepository();

  @override
  Stream<List<AuditLog>> watchLogs({AuditAction? action, int limit = 100}) => Stream.value(const []);

  @override
  Future<void> record({
    required AuditAction action,
    required String entityType,
    required String entityId,
    required String summary,
  }) async {}
}

class _IdleStaffRepository implements StaffRepository {
  const _IdleStaffRepository();

  @override
  Stream<List<StaffMember>> watchStaff({bool includeInactive = true}) => Stream.value(const []);

  @override
  Future<StaffMember> createStaff({required String name, required String identifier, bool canViewCostPrice = false}) =>
      throw StateError('StaffRepository diminta saat belum login.');

  @override
  Future<StaffMember> setStatus(String id, StaffStatus status) =>
      throw StateError('StaffRepository diminta saat belum login.');

  @override
  Future<StaffMember> setCanViewCostPrice(String id, bool canViewCostPrice) =>
      throw StateError('StaffRepository diminta saat belum login.');
}

class _IdleCategoryRepository implements CategoryRepository {
  const _IdleCategoryRepository();

  @override
  Stream<List<ProductCategory>> watchCategories() => Stream.value(const []);

  @override
  Future<ProductCategory> createCategory(String name) =>
      throw StateError('CategoryRepository diminta saat belum login.');

  @override
  Future<ProductCategory> renameCategory(String id, String newName) =>
      throw StateError('CategoryRepository diminta saat belum login.');

  @override
  Future<void> deleteCategory(String id) => throw StateError('CategoryRepository diminta saat belum login.');
}

class _IdleSupplierRepository implements SupplierRepository {
  const _IdleSupplierRepository();

  @override
  Stream<List<Supplier>> watchSuppliers({bool includeArchived = false}) => Stream.value(const []);

  @override
  Future<Supplier> createSupplier({required String name, String? phone, String? address, String? notes}) =>
      throw StateError('SupplierRepository diminta saat belum login.');

  @override
  Future<Supplier> updateSupplier(String id, {required String name, String? phone, String? address, String? notes}) =>
      throw StateError('SupplierRepository diminta saat belum login.');

  @override
  Future<Supplier> setStatus(String id, SupplierStatus status) =>
      throw StateError('SupplierRepository diminta saat belum login.');
}

class _IdlePurchaseOrderRepository implements PurchaseOrderRepository {
  const _IdlePurchaseOrderRepository();

  @override
  Stream<List<PurchaseOrder>> watchOrders({PurchaseOrderStatus? status}) => Stream.value(const []);

  @override
  Future<PurchaseOrder> createOrder({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  }) => throw StateError('PurchaseOrderRepository diminta saat belum login.');

  @override
  Future<PurchaseOrder> markOrdered(String orderId) =>
      throw StateError('PurchaseOrderRepository diminta saat belum login.');

  @override
  Future<({PurchaseOrder order, StockTransaction transaction})> receiveOrder(String orderId, {String? notes}) =>
      throw StateError('PurchaseOrderRepository diminta saat belum login.');

  @override
  Future<PurchaseOrder> cancelOrder(String orderId) =>
      throw StateError('PurchaseOrderRepository diminta saat belum login.');
}

class _IdleBatchRepository implements BatchRepository {
  const _IdleBatchRepository();

  @override
  Stream<List<ProductBatch>> watchBatches({String? productId, bool onlyPositive = true}) => Stream.value(const []);

  @override
  Future<ProductBatch> addBatch({
    required String productId,
    required String batchCode,
    required DateTime expiryDate,
    required int quantity,
    int? unitCost,
    bool recordStockIn = false,
  }) => throw StateError('BatchRepository diminta saat belum login.');
}

class _IdleSuperAdminRepository implements SuperAdminRepository {
  const _IdleSuperAdminRepository();

  @override
  Stream<PlatformStats> watchDashboardStats() => Stream.value(
    const PlatformStats(
      totalBusinesses: 0,
      activeBusinesses: 0,
      inactiveBusinesses: 0,
      totalAccounts: 0,
      activeAccounts: 0,
      inactiveAccounts: 0,
    ),
  );

  @override
  Stream<List<PlatformBusiness>> watchBusinesses() => Stream.value(const []);

  @override
  Future<PlatformBusiness> setBusinessStatus(String businessId, BusinessStatus status, {String? reason}) =>
      throw StateError('SuperAdminRepository diminta saat belum login.');

  @override
  Stream<List<PlatformAccount>> watchAccounts({String? businessId}) => Stream.value(const []);

  @override
  Future<PlatformAccount> updateAccount(
    String accountId, {
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  }) => throw StateError('SuperAdminRepository diminta saat belum login.');

  @override
  Stream<List<AuditLog>> watchPlatformAuditLogs({AuditAction? action, String? businessId, int limit = 200}) =>
      Stream.value(const []);
}

void _installGlobalErrorHandlers(ErrorReporter reporter) {
  FlutterError.onError = (FlutterErrorDetails details) {
    reporter.record(
      source: ErrorSource.flutter,
      error: details.exception,
      stackTrace: details.stack,
      context: details.context?.toDescription() ?? 'ui',
    );
    if (kDebugMode) {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    reporter.record(source: ErrorSource.platform, error: error, stackTrace: stack, context: 'platform_dispatcher');
    return true;
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final errorReporter = ErrorReporter();
  _installGlobalErrorHandlers(errorReporter);

  final config = AppConfig.fromEnvironment();
  final db = AppDatabase.open();
  final sessionStore = SecureSessionStore();

  late final RemoteAuthRepository authRepository;
  final dio = createDio(config: config, readToken: () => authRepository.readToken());
  authRepository = RemoteAuthRepository(dio: dio, store: sessionStore, db: db);

  final syncRemote = HttpSyncRemote(dio);
  final connectivityRestored = Connectivity().onConnectivityChanged
      .where((results) => results.any((r) => r != ConnectivityResult.none))
      .map<void>((_) {});

  runApp(
    ProviderScope(
      overrides: [
        featureFlagsProvider.overrideWithValue(config.featureFlags),
        errorReporterProvider.overrideWithValue(errorReporter),
        appLockStoreProvider.overrideWithValue(SecureAppLockStore()),
        authRepositoryProvider.overrideWithValue(authRepository),
        productRepositoryProvider.overrideWith((ref) => DriftProductRepository(db, _requireSession(ref))),
        transactionRepositoryProvider.overrideWith((ref) => DriftTransactionRepository(db, _requireSession(ref))),
        auditLogRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleAuditLogRepository();
          return DriftAuditLogRepository(db, session);
        }),
        staffRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleStaffRepository();
          return DriftStaffRepository(db, session);
        }),
        categoryRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleCategoryRepository();
          return DriftCategoryRepository(db, session);
        }),
        supplierRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleSupplierRepository();
          return DriftSupplierRepository(db, session);
        }),
        purchaseOrderRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdlePurchaseOrderRepository();
          return DriftPurchaseOrderRepository(db, session);
        }),
        batchRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleBatchRepository();
          return DriftBatchRepository(db, session);
        }),
        superAdminRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleSuperAdminRepository();
          return DriftSuperAdminRepository(db, session);
        }),
        syncRepositoryProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider).value;
          if (session == null) return const _IdleSyncRepository();
          final repo = DriftSyncRepository(
            db: db,
            session: session,
            engine: SyncEngine(db: db, remote: syncRemote, session: session, errorReporter: errorReporter),
            tickInterval: config.syncInterval,
            connectivityRestored: connectivityRestored,
          )..start();
          ref.onDispose(() => unawaited(repo.dispose()));
          return repo;
        }),
      ],
      child: const StokflowApp(),
    ),
  );
}
