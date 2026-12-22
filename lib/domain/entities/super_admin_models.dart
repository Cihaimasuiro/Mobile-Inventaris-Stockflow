import 'enums.dart';

/// Ringkasan statistik platform untuk Dashboard Super Admin (PRD FR-27).
class PlatformStats {
  const PlatformStats({
    required this.totalBusinesses,
    required this.activeBusinesses,
    required this.inactiveBusinesses,
    required this.totalAccounts,
    required this.activeAccounts,
    required this.inactiveAccounts,
  });

  final int totalBusinesses;
  final int activeBusinesses;
  final int inactiveBusinesses;
  final int totalAccounts;
  final int activeAccounts;
  final int inactiveAccounts;
}

/// Representasi bisnis terdaftar pada Konsol Super Admin (PRD Section 13.1 & FR-28..FR-30).
class PlatformBusiness {
  const PlatformBusiness({
    required this.id,
    required this.code,
    required this.name,
    required this.status,
    required this.accountCount,
    required this.updatedAt,
    this.businessType,
    this.address,
    this.deactivatedAt,
    this.deactivatedBy,
    this.deactivationReason,
  });

  final String id;
  final String code;
  final String name;
  final String? businessType;
  final String? address;
  final BusinessStatus status;
  final DateTime? deactivatedAt;
  final String? deactivatedBy;
  final String? deactivationReason;
  final int accountCount;
  final DateTime updatedAt;

  bool get isActive => status == BusinessStatus.active;
}

/// Representasi akun pengguna pada Konsol Super Admin (PRD Section 13.2 & FR-31..FR-34).
class PlatformAccount {
  const PlatformAccount({
    required this.id,
    required this.name,
    required this.role,
    required this.status,
    required this.statusChangedAt,
    this.businessId,
    this.businessCode,
    this.businessName,
    this.email,
    this.phone,
    this.inactiveReason,
  });

  final String id;
  final String? businessId;
  final String? businessCode;
  final String? businessName;
  final String name;
  final String? email;
  final String? phone;
  final UserRole role;
  final StaffStatus status;
  final InactiveReason? inactiveReason;
  final DateTime statusChangedAt;

  bool get isActive => status == StaffStatus.active;

  PlatformAccount copyWith({
    String? name,
    String? email,
    String? phone,
    StaffStatus? status,
    InactiveReason? inactiveReason,
    bool clearInactiveReason = false,
    DateTime? statusChangedAt,
  }) => PlatformAccount(
    id: id,
    businessId: businessId,
    businessCode: businessCode,
    businessName: businessName,
    name: name ?? this.name,
    email: email ?? this.email,
    phone: phone ?? this.phone,
    role: role,
    status: status ?? this.status,
    inactiveReason: clearInactiveReason ? null : (inactiveReason ?? this.inactiveReason),
    statusChangedAt: statusChangedAt ?? this.statusChangedAt,
  );
}
