import 'package:drift/drift.dart';

import '../enum_converters.dart';
import 'businesses.dart';
import 'suppliers.dart';

/// Header Purchase Order (PO) ke supplier (PRD Fase 3).
@DataClassName('PurchaseOrderRow')
@TableIndex(name: 'ix_po_business_created', columns: {#businessId, #createdAt})
class PurchaseOrders extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get orderNumber => text()();
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get status => text().map(const PurchaseOrderStatusConverter())();
  TextColumn get notes => text().nullable()();
  TextColumn get createdBy => text()();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  TextColumn get receivedTransactionId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
