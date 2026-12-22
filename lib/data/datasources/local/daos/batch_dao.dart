import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';

import '../tables/product_batches.dart';
import '../tables/products.dart';

part 'batch_dao.g.dart';

class BatchView {
  const BatchView({required this.batch, required this.product});

  final ProductBatchRow batch;
  final ProductRow product;
}

@DriftAccessor(tables: [ProductBatches, Products])
class BatchDao extends DatabaseAccessor<AppDatabase> with _$BatchDaoMixin {
  BatchDao(super.attachedDatabase);

  /// Daftar batch urut FEFO (`expiry_date ASC`, lalu `created_at ASC`).
  Stream<List<BatchView>> watchList(String businessId, {String? productId, bool onlyPositive = true}) {
    final query = select(productBatches).join([innerJoin(products, products.id.equalsExp(productBatches.productId))])
      ..where(productBatches.businessId.equals(businessId));

    if (productId != null && productId.isNotEmpty) {
      query.where(productBatches.productId.equals(productId));
    }
    if (onlyPositive) {
      query.where(productBatches.quantity.isBiggerThanValue(0));
    }
    query.orderBy([OrderingTerm.asc(productBatches.expiryDate), OrderingTerm.asc(productBatches.createdAt)]);

    return query.watch().map(
      (rows) => [for (final r in rows) BatchView(batch: r.readTable(productBatches), product: r.readTable(products))],
    );
  }

  Future<BatchView?> getView(String businessId, String id) async {
    final row = await (select(productBatches).join([
      innerJoin(products, products.id.equalsExp(productBatches.productId)),
    ])..where(productBatches.businessId.equals(businessId) & productBatches.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return BatchView(batch: row.readTable(productBatches), product: row.readTable(products));
  }

  Future<void> insertRow(ProductBatchesCompanion row) => into(productBatches).insert(row);

  /// Pengurangan FEFO otomatis: mengurangi batch dengan tanggal kedaluwarsa paling dekat terlebih dulu.
  Future<void> deductFefo(String businessId, String productId, int quantity, DateTime updatedAt) async {
    var remaining = quantity;
    if (remaining <= 0) return;
    final rows =
        await (select(productBatches)
              ..where(
                (b) =>
                    b.businessId.equals(businessId) & b.productId.equals(productId) & b.quantity.isBiggerThanValue(0),
              )
              ..orderBy([(b) => OrderingTerm.asc(b.expiryDate), (b) => OrderingTerm.asc(b.createdAt)]))
            .get();

    for (final row in rows) {
      if (remaining <= 0) break;
      final take = remaining < row.quantity ? remaining : row.quantity;
      final nextQty = row.quantity - take;
      await (update(productBatches)..where((b) => b.businessId.equals(businessId) & b.id.equals(row.id))).write(
        ProductBatchesCompanion(quantity: Value(nextQty), updatedAt: Value(updatedAt)),
      );
      remaining -= take;
    }
  }
}
