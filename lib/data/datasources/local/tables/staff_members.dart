import 'package:drift/drift.dart';

import '../enum_converters.dart';
import 'businesses.dart';

/// Daftar anggota staf toko offline-first per `businessId` (PRD Fase 2, schema v4).
@DataClassName('StaffMemberRow')
@TableIndex(name: 'ix_staff_business', columns: {#businessId, #status, #name})
class StaffMembers extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get name => text()();
  TextColumn get identifier => text()();
  TextColumn get role => text().map(const UserRoleConverter())();
  TextColumn get status => text().map(const StaffStatusConverter())();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
