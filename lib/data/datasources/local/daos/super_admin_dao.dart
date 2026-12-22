import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/audit_logs.dart';
import '../tables/businesses.dart';
import '../tables/platform_accounts.dart';

part 'super_admin_dao.g.dart';

@DriftAccessor(tables: [Businesses, PlatformAccounts, AuditLogs])
class SuperAdminDao extends DatabaseAccessor<AppDatabase> with _$SuperAdminDaoMixin {
  SuperAdminDao(super.attachedDatabase);

  Stream<List<BusinessRow>> watchAllBusinesses() =>
      (select(businesses)..orderBy([(b) => OrderingTerm(expression: b.name.lower())])).watch();

  Future<BusinessRow?> getBusinessById(String id) =>
      (select(businesses)..where((b) => b.id.equals(id))).getSingleOrNull();

  Stream<List<PlatformAccountRow>> watchAllAccounts({String? businessId}) {
    final query = select(platformAccounts);
    if (businessId != null && businessId.isNotEmpty) {
      query.where((a) => a.businessId.equals(businessId));
    }
    query.orderBy([(a) => OrderingTerm(expression: a.name.lower())]);
    return query.watch();
  }

  Future<PlatformAccountRow?> getAccountById(String id) =>
      (select(platformAccounts)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<void> upsertAccount(PlatformAccountsCompanion row) => into(platformAccounts).insertOnConflictUpdate(row);

  Future<void> updateBusiness(String id, BusinessesCompanion patch) =>
      (update(businesses)..where((b) => b.id.equals(id))).write(patch);

  Future<void> updateAccount(String id, PlatformAccountsCompanion patch) =>
      (update(platformAccounts)..where((a) => a.id.equals(id))).write(patch);

  /// Cascade penonaktifan bisnis: semua akun `ACTIVE` milik bisnis ini ikut `INACTIVE`
  /// dengan `inactive_reason = BUSINESS_INACTIVE`. Akun yang sudah nonaktif `MANUAL` tidak diubah.
  Future<void> deactivateAccountsForBusiness(String businessId, DateTime now) =>
      (update(
        platformAccounts,
      )..where((a) => a.businessId.equals(businessId) & a.status.equalsValue(StaffStatus.active))).write(
        PlatformAccountsCompanion(
          status: const Value(StaffStatus.inactive),
          inactiveReason: const Value(InactiveReason.businessInactive),
          statusChangedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

  /// Cascade pengaktifan kembali bisnis (Aturan Bisnis 6): hanya akun yang dinonaktifkan karena
  /// `BUSINESS_INACTIVE` yang diaktifkan kembali; akun `MANUAL` tetap `INACTIVE`.
  Future<void> reactivateAccountsForBusiness(String businessId, DateTime now) =>
      (update(platformAccounts)..where(
            (a) =>
                a.businessId.equals(businessId) &
                a.status.equalsValue(StaffStatus.inactive) &
                a.inactiveReason.equalsValue(InactiveReason.businessInactive),
          ))
          .write(
            PlatformAccountsCompanion(
              status: const Value(StaffStatus.active),
              inactiveReason: const Value(null),
              statusChangedAt: Value(now),
              updatedAt: Value(now),
            ),
          );

  Stream<List<AuditLogRow>> watchPlatformLogs({AuditAction? action, String? businessId, int limit = 200}) {
    final query = select(auditLogs);
    if (action != null) {
      query.where((a) => a.action.equalsValue(action));
    }
    if (businessId != null && businessId.isNotEmpty) {
      query.where((a) => a.businessId.equals(businessId));
    }
    query
      ..orderBy([(a) => OrderingTerm.desc(a.createdAt)])
      ..limit(limit);
    return query.watch();
  }
}
