import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/suppliers.dart';

part 'supplier_dao.g.dart';

@DriftAccessor(tables: [Suppliers])
class SupplierDao extends DatabaseAccessor<AppDatabase> with _$SupplierDaoMixin {
  SupplierDao(super.attachedDatabase);

  Stream<List<SupplierRow>> watchList(String businessId, {bool includeArchived = false}) {
    final query = select(suppliers)..where((s) => s.businessId.equals(businessId));
    if (!includeArchived) {
      query.where((s) => s.status.equalsValue(SupplierStatus.active));
    }
    query.orderBy([(s) => OrderingTerm.asc(s.status), (s) => OrderingTerm(expression: s.name.lower())]);
    return query.watch();
  }

  Future<SupplierRow?> getById(String businessId, String id) =>
      (select(suppliers)..where((s) => s.businessId.equals(businessId) & s.id.equals(id))).getSingleOrNull();

  Future<SupplierRow?> findByName(String businessId, String name, {String? exceptId}) {
    final lower = name.trim().toLowerCase();
    final query = select(suppliers)..where((s) => s.businessId.equals(businessId) & s.name.lower().equals(lower));
    if (exceptId != null) {
      query.where((s) => s.id.equals(exceptId).not());
    }
    return query.getSingleOrNull();
  }

  Future<void> insertRow(SuppliersCompanion row) => into(suppliers).insert(row);

  Future<void> updateRow(String businessId, String id, SuppliersCompanion patch) =>
      (update(suppliers)..where((s) => s.businessId.equals(businessId) & s.id.equals(id))).write(patch);
}
