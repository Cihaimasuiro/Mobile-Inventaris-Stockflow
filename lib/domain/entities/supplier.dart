import 'enums.dart';

/// Master data Supplier per bisnis (PRD Fase 3).
class Supplier {
  const Supplier({
    required this.id,
    required this.businessId,
    required this.name,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.phone,
    this.address,
    this.notes,
  });

  final String id;
  final String businessId;
  final String name;
  final String? phone;
  final String? address;
  final String? notes;
  final SupplierStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isActive => status == SupplierStatus.active;

  Supplier copyWith({
    String? name,
    String? phone,
    String? address,
    String? notes,
    SupplierStatus? status,
    DateTime? updatedAt,
  }) => Supplier(
    id: id,
    businessId: businessId,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    address: address ?? this.address,
    notes: notes ?? this.notes,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
