import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';

import '../tables/categories.dart';
import '../tables/products.dart';

part 'category_dao.g.dart';

/// Semua method WAJIB menerima `businessId` sebagai parameter pertama (isolasi multi-bisnis).
@DriftAccessor(tables: [Categories, Products])
class CategoryDao extends DatabaseAccessor<AppDatabase> with _$CategoryDaoMixin {
  CategoryDao(super.attachedDatabase);

  Stream<List<CategoryRow>> watchList(String businessId) =>
      (select(categories)
            ..where((c) => c.businessId.equals(businessId))
            ..orderBy([(c) => OrderingTerm(expression: c.name.collate(Collate.noCase))]))
          .watch();

  Future<CategoryRow?> getById(String businessId, String id) =>
      (select(categories)..where((c) => c.businessId.equals(businessId) & c.id.equals(id))).getSingleOrNull();

  Future<CategoryRow?> findByName(String businessId, String name, {String? exceptId}) {
    final q = select(categories)
      ..where((c) => c.businessId.equals(businessId) & c.name.lower().equals(name.trim().toLowerCase()));
    if (exceptId != null) q.where((c) => c.id.equals(exceptId).not());
    return (q..limit(1)).getSingleOrNull();
  }

  Future<void> insertRow(CategoriesCompanion row) => into(categories).insert(row);

  Future<void> renameRow(String businessId, String id, String newName, DateTime updatedAt) =>
      (update(categories)..where((c) => c.businessId.equals(businessId) & c.id.equals(id))).write(
        CategoriesCompanion(name: Value(newName), updatedAt: Value(updatedAt)),
      );

  Future<void> deleteRow(String businessId, String id) =>
      (delete(categories)..where((c) => c.businessId.equals(businessId) & c.id.equals(id))).go();

  /// Perbarui nama kategori pada seluruh produk bisnis ini saat kategori diganti namanya.
  Future<void> updateProductsForRenamedCategory(
    String businessId, {
    required String categoryId,
    required String oldName,
    required String newName,
  }) =>
      (update(products)..where(
            (p) =>
                p.businessId.equals(businessId) &
                (p.categoryId.equals(categoryId) | p.category.lower().equals(oldName.toLowerCase())),
          ))
          .write(ProductsCompanion(category: Value(newName), categoryId: Value(categoryId)));

  /// Kosongkan referensi kategori pada seluruh produk bisnis ini saat kategori dihapus.
  Future<void> clearProductsForDeletedCategory(
    String businessId, {
    required String categoryId,
    required String oldName,
  }) =>
      (update(products)..where(
            (p) =>
                p.businessId.equals(businessId) &
                (p.categoryId.equals(categoryId) | p.category.lower().equals(oldName.toLowerCase())),
          ))
          .write(const ProductsCompanion(category: Value(null), categoryId: Value(null)));
}
