import '../entities/enums.dart';
import '../entities/supplier.dart';

/// Kontrak manajemen Supplier per bisnis (PRD Fase 3, khusus Owner).
abstract interface class SupplierRepository {
  Stream<List<Supplier>> watchSuppliers({bool includeArchived = false});

  Future<Supplier> createSupplier({required String name, String? phone, String? address, String? notes});

  Future<Supplier> updateSupplier(String id, {required String name, String? phone, String? address, String? notes});

  Future<Supplier> setStatus(String id, SupplierStatus status);
}
