import '../entities/audit_log.dart';
import '../entities/enums.dart';
import '../entities/super_admin_models.dart';

/// Kontrak Konsol Super Admin (PRD Fase 3: FR-27..FR-34, Aturan Bisnis 6 & 8).
/// Seluruh operasi wajib menegakkan `role == UserRole.superAdmin`.
abstract interface class SuperAdminRepository {
  Stream<PlatformStats> watchDashboardStats();

  Stream<List<PlatformBusiness>> watchBusinesses();

  /// ATOMIK (Aturan Bisnis 6): nonaktifkan bisnis -> akun aktif ikut `INACTIVE` dengan
  /// `inactive_reason = BUSINESS_INACTIVE`. Aktifkan kembali -> hanya akun ber-alasan
  /// `BUSINESS_INACTIVE` yang kembali `ACTIVE`; akun `MANUAL` tetap `INACTIVE`.
  Future<PlatformBusiness> setBusinessStatus(String businessId, BusinessStatus status, {String? reason});

  Stream<List<PlatformAccount>> watchAccounts({String? businessId});

  /// Edit data akun (FR-32): nama, email, HP, status (penonaktifan manual mencatat `MANUAL`).
  Future<PlatformAccount> updateAccount(
    String accountId, {
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  });

  /// Log aktivitas lintas bisnis (FR-33).
  Stream<List<AuditLog>> watchPlatformAuditLogs({AuditAction? action, String? businessId, int limit = 200});
}
