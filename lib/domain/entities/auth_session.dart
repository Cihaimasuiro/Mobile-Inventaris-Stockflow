import 'enums.dart';

const Object _unset = Object();

/// Sesi pengguna aktif. Token JWT TIDAK diekspos ke UI (disimpan di secure storage oleh layer data).
class AuthSession {
  const AuthSession({
    required this.userId,
    required this.userName,
    required this.businessId,
    required this.businessCode,
    required this.businessName,
    this.role = UserRole.owner,
    this.businessType,
    this.address,
    this.logoPath,
  });

  final String userId;
  final String userName;
  final String businessId;

  /// Kode toko, mis. `TMJ01`. Dipakai sebagai prefix nomor transaksi.
  final String businessCode;
  final String businessName;

  /// Peran pengguna (`OWNER` / `STAFF` / `SUPER_ADMIN`). Default `OWNER` (kompatibel MVP Fase 1).
  final UserRole role;

  /// Jenis usaha UMKM opsional (mis. `ritel`, `fnb`, `grosir`).
  final String? businessType;

  /// Alamat toko opsional.
  final String? address;

  /// Path file lokal logo toko / foto profil yang terisolasi per `businessId`.
  final String? logoPath;

  bool get isStaff => role == UserRole.staff;

  /// STAFF tidak diperbolehkan melihat harga modal (HPP) maupun nilai modal aset (PRD Fase 2).
  bool get canViewCostPrice => role != UserRole.staff;

  /// STAFF hanya mencatat transaksi stok, tidak mengubah/mengarsipkan master produk.
  bool get canManageProducts => role != UserRole.staff;

  /// Laporan aset & ekspor CSV khusus Owner/Admin.
  bool get canExportReports => role != UserRole.staff;

  /// Jejak audit aktivitas bisnis khusus Owner/Admin.
  bool get canViewAuditLogs => role != UserRole.staff;

  /// Ubah profil toko & logo toko khusus Owner/Admin.
  bool get canEditProfile => role != UserRole.staff;

  /// Kelola akun staf toko khusus Owner/Admin (PRD Fase 2).
  bool get canManageStaff => role != UserRole.staff;

  /// Stock Opname terpandu khusus Owner/Admin (PRD Fase 3A).
  bool get canRunStockOpname => role != UserRole.staff;

  AuthSession copyWith({
    String? userName,
    String? businessName,
    UserRole? role,
    Object? businessType = _unset,
    Object? address = _unset,
    Object? logoPath = _unset,
  }) => AuthSession(
    userId: userId,
    userName: userName ?? this.userName,
    businessId: businessId,
    businessCode: businessCode,
    businessName: businessName ?? this.businessName,
    role: role ?? this.role,
    businessType: identical(businessType, _unset) ? this.businessType : businessType as String?,
    address: identical(address, _unset) ? this.address : address as String?,
    logoPath: identical(logoPath, _unset) ? this.logoPath : logoPath as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is AuthSession &&
      other.userId == userId &&
      other.userName == userName &&
      other.businessId == businessId &&
      other.businessCode == businessCode &&
      other.businessName == businessName &&
      other.role == role &&
      other.businessType == businessType &&
      other.address == address &&
      other.logoPath == logoPath;

  @override
  int get hashCode =>
      Object.hash(userId, userName, businessId, businessCode, businessName, role, businessType, address, logoPath);

  @override
  String toString() => 'AuthSession($userName [${role.wire}] @ $businessCode)';
}
