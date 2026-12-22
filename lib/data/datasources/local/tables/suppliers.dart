import 'package:drift/drift.dart';

import '../enum_converters.dart';
import 'businesses.dart';

/// Master supplier per bisnis (PRD Fase 3).
@DataClassName('SupplierRow')
@TableIndex(name: 'ix_suppliers_business_status', columns: {#businessId, #status, #name})
class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get status => text().map(const SupplierStatusConverter())();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
