import 'package:drift/drift.dart';

import 'businesses.dart';
import 'products.dart';

/// Pelacakan Batch & Tanggal Kedaluwarsa produk (FEFO, PRD Fase 3).
@DataClassName('ProductBatchRow')
@TableIndex(name: 'ix_batches_business_expiry', columns: {#businessId, #expiryDate})
@TableIndex(name: 'ix_batches_product_expiry', columns: {#businessId, #productId, #expiryDate})
class ProductBatches extends Table {
  TextColumn get id => text()();
  TextColumn get businessId => text().references(Businesses, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchCode => text()();
  DateTimeColumn get expiryDate => dateTime()();
  // ignore: recursive_getters
  IntColumn get quantity => integer().withDefault(const Constant(0)).check(quantity.isBiggerOrEqualValue(0))();
  // ignore: recursive_getters
  IntColumn get unitCost => integer().withDefault(const Constant(0)).check(unitCost.isBiggerOrEqualValue(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
