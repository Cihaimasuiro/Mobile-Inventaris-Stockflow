import 'package:drift/drift.dart';

import '../enum_converters.dart';
import 'businesses.dart';

/// Cache akun pengguna lintas bisnis untuk Konsol Super Admin (PRD Fase 3 Section 13.2 & FR-30..FR-34).
@DataClassName('PlatformAccountRow')
@TableIndex(name: 'ix_platform_accounts_business', columns: {#businessId, #status})
class PlatformAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().nullable().references(Businesses, #id)();
  TextColumn get name => text()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get role => text().map(const UserRoleConverter())();
  TextColumn get status => text().map(const StaffStatusConverter())();
  TextColumn get inactiveReason => text().nullable().map(const InactiveReasonConverter())();
  DateTimeColumn get statusChangedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
