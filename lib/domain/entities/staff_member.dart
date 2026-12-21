import 'enums.dart';

/// Anggota tim / staf toko dalam satu bisnis (PRD Fase 2, terisolasi per `businessId`).
class StaffMember {
  const StaffMember({
    required this.id,
    required this.businessId,
    required this.name,
    required this.identifier,
    required this.role,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String name;

  /// Email atau nomor HP staf.
  final String identifier;
  final UserRole role;
  final StaffStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isActive => status == StaffStatus.active;

  StaffMember copyWith({StaffStatus? status, DateTime? updatedAt}) => StaffMember(
    id: id,
    businessId: businessId,
    name: name,
    identifier: identifier,
    role: role,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
