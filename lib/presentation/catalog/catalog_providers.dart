import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inventory_summary.dart';
import 'package:stokflow/domain/entities/product.dart';

typedef ProductCatalogFilterArgs = ({
  String query,
  bool includeArchived,
  String? category,
  ProductStockFilter stockFilter,
});

/// Daftar produk aktif lokal dengan pencarian case-insensitive di nama atau SKU/barcode.
final productListProvider = StreamProvider.autoDispose.family<List<Product>, String>(
  (ref, query) => ref.watch(productRepositoryProvider).watchProducts(query: query),
);

/// Daftar produk lokal dengan opsi menyertakan produk ARCHIVED (FR-08).
final productCatalogProvider = StreamProvider.autoDispose.family<List<Product>, ({String query, bool includeArchived})>(
  (ref, args) =>
      ref.watch(productRepositoryProvider).watchProducts(query: args.query, includeArchived: args.includeArchived),
);

/// Daftar produk lokal dengan filter lanjutan: pencarian, arsip, kategori, dan status stok (Fase 2).
final filteredProductCatalogProvider = StreamProvider.autoDispose.family<List<Product>, ProductCatalogFilterArgs>(
  (ref, args) => ref
      .watch(productRepositoryProvider)
      .watchProducts(
        query: args.query,
        includeArchived: args.includeArchived,
        category: args.category,
        stockFilter: args.stockFilter,
      ),
);

/// Daftar kategori unik produk aktif bisnis ini (urut A-Z).
final productCategoriesProvider = StreamProvider.autoDispose<List<String>>(
  (ref) => ref.watch(productRepositoryProvider).watchCategories(),
);

/// Ringkasan aset & stok toko secara reaktif dari database lokal (PRD Fase 2).
final inventorySummaryProvider = StreamProvider.autoDispose<InventorySummary>(
  (ref) => ref.watch(productRepositoryProvider).watchProducts(includeArchived: true).map(InventorySummary.fromProducts),
);

/// Detail satu produk lokal berdasarkan ID.
final productDetailProvider = StreamProvider.autoDispose.family<Product?, String>(
  (ref, id) => ref.watch(productRepositoryProvider).watchProduct(id),
);
