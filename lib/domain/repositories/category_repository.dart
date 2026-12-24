import '../entities/category.dart';

/// Kontrak manajemen kategori produk per bisnis (PRD Fase 2, Section 13.8).
abstract interface class CategoryRepository {
  /// Daftar kategori unik bisnis ini, urut A-Z (case-insensitive).
  Stream<List<ProductCategory>> watchCategories();

  /// Tambah kategori baru; tolak duplikat (case-insensitive) dengan [ConflictException].
  Future<ProductCategory> createCategory(String name);

  /// Ubah nama kategori dan perbarui referensi produk terkait secara atomik.
  Future<ProductCategory> renameCategory(String id, String newName);

  /// Hapus kategori dan kosongkan kategori pada produk yang merujuknya secara atomik.
  Future<void> deleteCategory(String id);
}
