import 'package:drift/drift.dart';

import '../enum_converters.dart';
import 'businesses.dart';

/// Jejak audit aktivitas bisnis lokal (PRD Fase 2, schema v2).
/// Setiap baris wajib membawa `businessId` untuk isolasi multi-business.
@DataClassName('AuditLogRow')
@TableIndex(name: 'ix_audit_business_created', columns: {#businessId, #createdAt})
class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get actorId => text()();
  TextColumn get actorName => text()();
  TextColumn get actorRole => text().map(const UserRoleConverter())();
  TextColumn get action => text().map(const AuditActionConverter())();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get summary => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
