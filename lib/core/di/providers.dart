import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/staff_member.dart';
import '../../domain/entities/sync_summary.dart';
import '../../domain/repositories/audit_log_repository.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/repositories/category_repository.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/repositories/staff_repository.dart';
import '../../domain/repositories/sync_repository.dart';
import '../../domain/repositories/transaction_repository.dart';
import '../observability/error_reporter.dart';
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
