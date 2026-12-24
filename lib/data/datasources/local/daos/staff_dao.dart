import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/staff_members.dart';

part 'staff_dao.g.dart';

/// Semua method WAJIB menerima `businessId` sebagai parameter pertama (isolasi multi-bisnis).
@DriftAccessor(tables: [StaffMembers])
class StaffDao extends DatabaseAccessor<AppDatabase> with _$StaffDaoMixin {
  StaffDao(super.attachedDatabase);

  Stream<List<StaffMemberRow>> watchList(String businessId, {bool includeInactive = true}) {
    final q = select(staffMembers)..where((s) => s.businessId.equals(businessId));
    if (!includeInactive) {
      q.where((s) => s.status.equalsValue(StaffStatus.active));
    }
    q.orderBy([
      (s) => OrderingTerm(expression: s.status),
      (s) => OrderingTerm(expression: s.name.collate(Collate.noCase)),
    ]);
    return q.watch();
  }

  Future<StaffMemberRow?> getById(String businessId, String id) =>
      (select(staffMembers)..where((s) => s.businessId.equals(businessId) & s.id.equals(id))).getSingleOrNull();

  Future<bool> isIdentifierTaken(String businessId, String normalizedIdentifier) async {
    final rows = await (select(
      staffMembers,
    )..where((s) => s.businessId.equals(businessId) & s.identifier.lower().equals(normalizedIdentifier))).get();
    return rows.isNotEmpty;
  }

  Future<void> insertRow(StaffMembersCompanion row) => into(staffMembers).insert(row);

  Future<void> updateStatus(String businessId, String id, StaffStatus status, DateTime updatedAt) =>
      (update(staffMembers)..where((s) => s.businessId.equals(businessId) & s.id.equals(id))).write(
        StaffMembersCompanion(status: Value(status), updatedAt: Value(updatedAt)),
      );

  Future<void> updateCanViewCostPrice(String businessId, String id, bool canViewCostPrice, DateTime updatedAt) =>
      (update(staffMembers)..where((s) => s.businessId.equals(businessId) & s.id.equals(id))).write(
        StaffMembersCompanion(canViewCostPrice: Value(canViewCostPrice), updatedAt: Value(updatedAt)),
      );
}
