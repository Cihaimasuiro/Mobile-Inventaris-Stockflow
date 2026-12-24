import 'package:drift/drift.dart';

import 'businesses.dart';
import 'products.dart';
import 'purchase_orders.dart';

/// Baris produk dalam sebuah Purchase Order (PRD Fase 3).
@DataClassName('PurchaseOrderItemRow')
@TableIndex(name: 'ix_po_items_order', columns: {#businessId, #orderId})
class PurchaseOrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get orderId => text().references(PurchaseOrders, #id)();
  TextColumn get productId => text().references(Products, #id)();
  // ignore: recursive_getters
  IntColumn get quantity => integer().check(quantity.isBiggerOrEqualValue(1))();
  // ignore: recursive_getters
  IntColumn get unitCost => integer().withDefault(const Constant(0)).check(unitCost.isBiggerOrEqualValue(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
