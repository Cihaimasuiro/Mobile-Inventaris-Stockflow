import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/product_batch.dart';
import '../../domain/entities/purchase_order.dart';
import '../../domain/entities/staff_member.dart';
import '../../domain/entities/stock_transaction.dart';
import '../../domain/entities/super_admin_models.dart';
import '../../domain/entities/supplier.dart';
import '../../domain/entities/sync_summary.dart';
import '../../domain/repositories/audit_log_repository.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/repositories/batch_repository.dart';
import '../../domain/repositories/category_repository.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/repositories/purchase_order_repository.dart';
import '../../domain/repositories/staff_repository.dart';
import '../../domain/repositories/super_admin_repository.dart';
import '../../domain/repositories/supplier_repository.dart';
import '../../domain/repositories/sync_repository.dart';
import '../../domain/repositories/transaction_repository.dart';
import '../constants/app_config.dart';
import '../observability/error_reporter.dart';
import '../security/app_lock_store.dart';
import '../security/device_authenticator.dart';
import '../storage/store_logo_storage.dart';
import '../update/app_update_checker.dart';
import '../utils/report_sharer.dart';

/// Provider ABSTRAK. Implementasinya diisi lewat `ProviderScope(overrides: ...)` di
/// `main.dart` (asli) atau `dev/main_fake.dart` (fake). Layer presentation hanya
/// mengimpor file ini, tidak pernah `data/`.
Never _notWired(String name) =>
    throw UnimplementedError('$name belum di-override. Isi di main.dart atau dev/main_fake.dart.');

final authRepositoryProvider = Provider<AuthRepository>((ref) => _notWired('authRepositoryProvider'));
final productRepositoryProvider = Provider<ProductRepository>((ref) => _notWired('productRepositoryProvider'));
final transactionRepositoryProvider = Provider<TransactionRepository>(
  (ref) => _notWired('transactionRepositoryProvider'),
);
final syncRepositoryProvider = Provider<SyncRepository>((ref) => _notWired('syncRepositoryProvider'));

/// Fallback aman bila tes widget terisolasi belum meng-override auditLogRepositoryProvider.
class _NoopAuditLogRepository implements AuditLogRepository {
  const _NoopAuditLogRepository();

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

final auditLogRepositoryProvider = Provider<AuditLogRepository>((ref) => const _NoopAuditLogRepository());

/// Fallback aman bila tes widget terisolasi belum meng-override staffRepositoryProvider.
class _NoopStaffRepository implements StaffRepository {
  const _NoopStaffRepository();

  @override
  Stream<List<StaffMember>> watchStaff({bool includeInactive = true}) => Stream.value(const []);

  @override
  Future<StaffMember> createStaff({required String name, required String identifier, bool canViewCostPrice = false}) =>
      throw UnimplementedError('staffRepositoryProvider belum di-override.');

  @override
  Future<StaffMember> setStatus(String id, StaffStatus status) =>
      throw UnimplementedError('staffRepositoryProvider belum di-override.');

  @override
  Future<StaffMember> setCanViewCostPrice(String id, bool canViewCostPrice) =>
      throw UnimplementedError('staffRepositoryProvider belum di-override.');
}

final staffRepositoryProvider = Provider<StaffRepository>((ref) => const _NoopStaffRepository());

/// Fallback aman bila tes widget terisolasi belum meng-override categoryRepositoryProvider.
class _NoopCategoryRepository implements CategoryRepository {
  const _NoopCategoryRepository();

  @override
  Stream<List<ProductCategory>> watchCategories() => Stream.value(const []);

  @override
  Future<ProductCategory> createCategory(String name) =>
      throw UnimplementedError('categoryRepositoryProvider belum di-override.');

  @override
  Future<ProductCategory> renameCategory(String id, String newName) =>
      throw UnimplementedError('categoryRepositoryProvider belum di-override.');

  @override
  Future<void> deleteCategory(String id) => throw UnimplementedError('categoryRepositoryProvider belum di-override.');
}

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) => const _NoopCategoryRepository());

class _NoopSupplierRepository implements SupplierRepository {
  const _NoopSupplierRepository();

  @override
  Stream<List<Supplier>> watchSuppliers({bool includeArchived = false}) => Stream.value(const []);

  @override
  Future<Supplier> createSupplier({required String name, String? phone, String? address, String? notes}) =>
      throw UnimplementedError('supplierRepositoryProvider belum di-override.');

  @override
  Future<Supplier> updateSupplier(String id, {required String name, String? phone, String? address, String? notes}) =>
      throw UnimplementedError('supplierRepositoryProvider belum di-override.');

  @override
  Future<Supplier> setStatus(String id, SupplierStatus status) =>
      throw UnimplementedError('supplierRepositoryProvider belum di-override.');
}

final supplierRepositoryProvider = Provider<SupplierRepository>((ref) => const _NoopSupplierRepository());

class _NoopPurchaseOrderRepository implements PurchaseOrderRepository {
  const _NoopPurchaseOrderRepository();

  @override
  Stream<List<PurchaseOrder>> watchOrders({PurchaseOrderStatus? status}) => Stream.value(const []);

  @override
  Future<PurchaseOrder> createOrder({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  }) => throw UnimplementedError('purchaseOrderRepositoryProvider belum di-override.');

  @override
  Future<PurchaseOrder> markOrdered(String orderId) =>
      throw UnimplementedError('purchaseOrderRepositoryProvider belum di-override.');

  @override
  Future<({PurchaseOrder order, StockTransaction transaction})> receiveOrder(String orderId, {String? notes}) =>
      throw UnimplementedError('purchaseOrderRepositoryProvider belum di-override.');

  @override
  Future<PurchaseOrder> cancelOrder(String orderId) =>
      throw UnimplementedError('purchaseOrderRepositoryProvider belum di-override.');
}

final purchaseOrderRepositoryProvider = Provider<PurchaseOrderRepository>(
  (ref) => const _NoopPurchaseOrderRepository(),
);

class _NoopBatchRepository implements BatchRepository {
  const _NoopBatchRepository();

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
  }) => throw UnimplementedError('batchRepositoryProvider belum di-override.');
}

final batchRepositoryProvider = Provider<BatchRepository>((ref) => const _NoopBatchRepository());

class _NoopSuperAdminRepository implements SuperAdminRepository {
  const _NoopSuperAdminRepository();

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
      throw UnimplementedError('superAdminRepositoryProvider belum di-override.');

  @override
  Stream<List<PlatformAccount>> watchAccounts({String? businessId}) => Stream.value(const []);

  @override
  Future<PlatformAccount> updateAccount(
    String accountId, {
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  }) => throw UnimplementedError('superAdminRepositoryProvider belum di-override.');

  @override
  Stream<List<AuditLog>> watchPlatformAuditLogs({AuditAction? action, String? businessId, int limit = 200}) =>
      Stream.value(const []);
}

final superAdminRepositoryProvider = Provider<SuperAdminRepository>((ref) => const _NoopSuperAdminRepository());

/// Pencatat crash & error ter-sanitasi (zero JWT/PII).
final errorReporterProvider = Provider<ErrorReporter>((ref) => ErrorReporter());

/// Pembagi file laporan (CSV, Excel `.xlsx`, PDF) ke aplikasi eksternal (WhatsApp/Excel/Drive).
final reportSharerProvider = Provider<ReportSharer>((ref) => const SharePlusReportSharer());

/// Sesi aktif (`null` = belum login). Repository asli dibuat per sesi dari nilai ini.
final sessionProvider = StreamProvider<AuthSession?>((ref) => ref.watch(authRepositoryProvider).watchSession());

/// Status sinkronisasi untuk badge, dialog logout, dan loader initial pull.
final syncSummaryProvider = StreamProvider<SyncSummary>((ref) => ref.watch(syncRepositoryProvider).watchSummary());

/// Pemeriksa pembaruan rilis berbasis `version.json` GitHub Releases.
final appUpdateCheckerProvider = Provider<AppUpdateChecker>((ref) => HttpAppUpdateChecker());

/// Layanan pemilihan & penyimpanan lokal logo toko terisolasi per `businessId`.
final storeLogoServiceProvider = Provider<StoreLogoService>((ref) => DeviceStoreLogoService());

/// Pilihan "Kunci aplikasi" di perangkat ini. `main.dart` mengisi [SecureAppLockStore]; tes dan mode fake
/// memakai penyimpanan sementara (kunci mati).
final appLockStoreProvider = Provider<AppLockStore>((ref) => InMemoryAppLockStore());

/// Pemeriksa sidik jari, wajah, atau PIN lewat kunci layar HP.
final deviceAuthenticatorProvider = Provider<DeviceAuthenticator>((ref) => LocalAuthDeviceAuthenticator());

/// Feature flags aktif: `main.dart` mengisi dari [AppConfig.featureFlags] (default off untuk layar
/// yang belum memiliki endpoint backend); `dev/main_fake.dart` dan tes default mengaktifkan semua.
final featureFlagsProvider = Provider<FeatureFlags>((ref) => const FeatureFlags.allEnabled());
