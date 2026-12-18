import 'enums.dart';

/// Sesi pengguna aktif. Token JWT TIDAK diekspos ke UI (disimpan di secure storage oleh layer data).
class AuthSession {
  const AuthSession({
    required this.userId,
    required this.userName,
    required this.businessId,
    required this.businessCode,
    required this.businessName,
    this.role = UserRole.owner,
  });

  final String userId;
  final String userName;
  final String businessId;

  /// Kode toko, mis. `TMJ01`. Dipakai sebagai prefix nomor transaksi.
  final String businessCode;
  final String businessName;

  /// Peran pengguna (`OWNER` / `STAFF` / `SUPER_ADMIN`). Default `OWNER` (kompatibel MVP Fase 1).
  final UserRole role;

  bool get isStaff => role == UserRole.staff;

  /// STAFF tidak diperbolehkan melihat harga modal (HPP) maupun nilai modal aset (PRD Fase 2).
  bool get canViewCostPrice => role != UserRole.staff;

  /// STAFF hanya mencatat transaksi stok, tidak mengubah/mengarsipkan master produk.
  bool get canManageProducts => role != UserRole.staff;

  /// Laporan aset & ekspor CSV khusus Owner/Admin.
  bool get canExportReports => role != UserRole.staff;

  /// Jejak audit aktivitas bisnis khusus Owner/Admin.
  bool get canViewAuditLogs => role != UserRole.staff;

  @override
  bool operator ==(Object other) =>
      other is AuthSession &&
      other.userId == userId &&
      other.userName == userName &&
      other.businessId == businessId &&
      other.businessCode == businessCode &&
      other.businessName == businessName &&
      other.role == role;

  @override
  int get hashCode => Object.hash(userId, userName, businessId, businessCode, businessName, role);

  @override
  String toString() => 'AuthSession($userName [${role.wire}] @ $businessCode)';
}
