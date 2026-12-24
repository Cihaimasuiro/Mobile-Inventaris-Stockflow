import 'package:drift/drift.dart';

import 'businesses.dart';

/// Tabel kategori produk terkelola per bisnis (PRD Fase 2 Section 13.8, schema v5).
@DataClassName('CategoryRow')
@TableIndex(name: 'ix_categories_business_name', columns: {#businessId, #name})
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
