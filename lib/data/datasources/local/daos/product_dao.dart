import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/products.dart';

part 'product_dao.g.dart';

/// Semua method WAJIB menerima `businessId` sebagai parameter pertama (isolasi multi-bisnis).
@DriftAccessor(tables: [Products])
class ProductDao extends DatabaseAccessor<AppDatabase> with _$ProductDaoMixin {
  ProductDao(super.attachedDatabase);

  /// Pencarian case-insensitive di nama ATAU barcode, filter kategori & stok, urut nama A-Z (NOCASE).
  Stream<List<ProductRow>> watchList(
    String businessId, {
    String query = '',
    bool includeArchived = false,
    String? category,
    ProductStockFilter stockFilter = ProductStockFilter.all,
  }) {
    final q = select(products)..where((p) => p.businessId.equals(businessId));
    if (!includeArchived) q.where((p) => p.status.equalsValue(ProductStatus.active));
    final trimmedCategory = category?.trim();
    if (trimmedCategory != null && trimmedCategory.isNotEmpty) {
      q.where((p) => p.category.lower().equals(trimmedCategory.toLowerCase()));
    }
    switch (stockFilter) {
      case ProductStockFilter.all:
        break;
      case ProductStockFilter.inStock:
        q.where((p) => p.currentStock.isBiggerThanValue(0));
      case ProductStockFilter.lowStock:
        q.where((p) => p.minStock.isBiggerThanValue(0) & p.currentStock.isSmallerOrEqual(p.minStock));
      case ProductStockFilter.outOfStock:
        q.where((p) => p.currentStock.equals(0));
    }
    final term = query.trim().toLowerCase();
    if (term.isNotEmpty) {
      final escaped = term.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
      final pattern = '%$escaped%';
      q.where(
        (p) => p.name.lower().like(pattern, escapeChar: r'\') | p.skuBarcode.lower().like(pattern, escapeChar: r'\'),
      );
    }
    q.orderBy([(p) => OrderingTerm(expression: p.name.collate(Collate.noCase))]);
    return q.watch();
  }

  /// Kategori unik produk aktif bisnis ini, urut A-Z (case-insensitive).
  Stream<List<String>> watchCategories(String businessId) {
    final q = selectOnly(products, distinct: true)
      ..addColumns([products.category])
      ..where(
        products.businessId.equals(businessId) &
            products.status.equalsValue(ProductStatus.active) &
            products.category.isNotNull() &
            products.category.equals('').not(),
      )
      ..orderBy([OrderingTerm(expression: products.category.collate(Collate.noCase))]);
    return q.watch().map((rows) => [for (final r in rows) ?r.read(products.category)]);
  }

  Stream<ProductRow?> watchById(String businessId, String id) =>
      (select(products)..where((p) => p.businessId.equals(businessId) & p.id.equals(id))).watchSingleOrNull();

  Future<ProductRow?> getById(String businessId, String id) =>
      (select(products)..where((p) => p.businessId.equals(businessId) & p.id.equals(id))).getSingleOrNull();

  Future<ProductRow?> findActiveByBarcode(String businessId, String barcode) {
    final normalized = barcode.toLowerCase();
    return (select(products)
          ..where(
            (p) =>
                p.businessId.equals(businessId) &
                p.skuBarcode.lower().equals(normalized) &
                p.status.equalsValue(ProductStatus.active),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  /// Barcode dipakai produk ACTIVE lain? ([exceptId] = abaikan produk yang sedang diedit.)
  Future<bool> isBarcodeTaken(String businessId, String barcode, {String? exceptId}) async {
    final q = select(products)
      ..where(
        (p) =>
            p.businessId.equals(businessId) & p.skuBarcode.equals(barcode) & p.status.equalsValue(ProductStatus.active),
      );
    if (exceptId != null) q.where((p) => p.id.equals(exceptId).not());
    return (await q.get()).isNotEmpty;
  }

  Future<void> insertRow(ProductsCompanion row) => into(products).insert(row);

  Future<void> updateRow(String businessId, String id, ProductsCompanion changes) =>
      (update(products)..where((p) => p.businessId.equals(businessId) & p.id.equals(id))).write(changes);

  /// Ubah stok relatif. Sengaja TIDAK menyentuh `sync_status` maupun `updated_at`:
  /// stok hanya berubah lewat transaksi dan tidak boleh membuat produk PENDING.
  Future<void> addStock(String businessId, String id, int delta) => customUpdate(
    'UPDATE products SET current_stock = current_stock + ? WHERE business_id = ? AND id = ?',
    variables: [Variable.withInt(delta), Variable.withString(businessId), Variable.withString(id)],
    updates: {products},
    updateKind: UpdateKind.update,
  );
}
