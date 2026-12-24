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
    this.identifier,
    this.isVerified = true,
    this.emailVerifiedAt,
    this.phoneVerifiedAt,
    this.canViewCostPriceOverride,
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

  /// Email atau nomor HP akun (dipakai sebagai tujuan verifikasi OTP di Fase 2).
  final String? identifier;

  /// Status verifikasi OTP akun (PRD FR-25 & Aturan Bisnis 7).
  /// Default `true` agar kompatibel dengan backend MVP Fase 1 yang belum mengirim status OTP.
  final bool isVerified;
  final DateTime? emailVerifiedAt;
  final DateTime? phoneVerifiedAt;

  /// Izin per-staf dari kolom `users.can_view_cost_price` (PRD Section 13.2).
  final bool? canViewCostPriceOverride;

  /// Jenis usaha UMKM opsional (mis. `ritel`, `fnb`, `grosir`).
  final String? businessType;

  /// Alamat toko opsional.
  final String? address;

  /// Path file lokal logo toko / foto profil yang terisolasi per `businessId`.
  final String? logoPath;

  bool get isStaff => role == UserRole.staff;

  /// Super Admin platform (PRD Fase 3: FR-27..FR-34).
  bool get isSuperAdmin => role == UserRole.superAdmin;

  /// Owner/Admin selalu boleh melihat harga modal; STAFF mengikuti izin `can_view_cost_price` (default `false`).
  bool get canViewCostPrice => role != UserRole.staff || (canViewCostPriceOverride ?? false);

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

  /// Kelola Supplier & Purchase Order khusus Owner/Admin (PRD Fase 3B).
  bool get canManageSuppliers => role != UserRole.staff;

  /// Kelola pencatatan Batch & Kedaluwarsa khusus Owner/Admin (PRD Fase 3B).
  bool get canManageBatches => role != UserRole.staff;

  AuthSession copyWith({
    String? userName,
    String? businessName,
    UserRole? role,
    Object? identifier = _unset,
    bool? isVerified,
    Object? emailVerifiedAt = _unset,
    Object? phoneVerifiedAt = _unset,
    Object? canViewCostPriceOverride = _unset,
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
    identifier: identical(identifier, _unset) ? this.identifier : identifier as String?,
    isVerified: isVerified ?? this.isVerified,
    emailVerifiedAt: identical(emailVerifiedAt, _unset) ? this.emailVerifiedAt : emailVerifiedAt as DateTime?,
    phoneVerifiedAt: identical(phoneVerifiedAt, _unset) ? this.phoneVerifiedAt : phoneVerifiedAt as DateTime?,
    canViewCostPriceOverride: identical(canViewCostPriceOverride, _unset)
        ? this.canViewCostPriceOverride
        : canViewCostPriceOverride as bool?,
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
      other.identifier == identifier &&
      other.isVerified == isVerified &&
      other.emailVerifiedAt == emailVerifiedAt &&
      other.phoneVerifiedAt == phoneVerifiedAt &&
      other.canViewCostPriceOverride == canViewCostPriceOverride &&
      other.businessType == businessType &&
      other.address == address &&
      other.logoPath == logoPath;

  @override
  int get hashCode => Object.hash(
    userId,
    userName,
    businessId,
    businessCode,
    businessName,
    role,
    identifier,
    isVerified,
    emailVerifiedAt,
    phoneVerifiedAt,
    canViewCostPriceOverride,
    businessType,
    address,
    logoPath,
  );

  @override
  String toString() => 'AuthSession($userName [${role.wire}] @ $businessCode)';
}
