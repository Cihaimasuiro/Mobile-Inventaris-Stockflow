import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/domain/entities/product.dart';

/// Daftar produk aktif lokal dengan pencarian case-insensitive di nama atau SKU/barcode.
final productListProvider = StreamProvider.autoDispose.family<List<Product>, String>(
  (ref, query) => ref.watch(productRepositoryProvider).watchProducts(query: query),
);

/// Daftar produk lokal dengan opsi menyertakan produk ARCHIVED (FR-08).
final productCatalogProvider = StreamProvider.autoDispose.family<List<Product>, ({String query, bool includeArchived})>(
  (ref, args) =>
      ref.watch(productRepositoryProvider).watchProducts(query: args.query, includeArchived: args.includeArchived),
);

/// Detail satu produk lokal berdasarkan ID.
final productDetailProvider = StreamProvider.autoDispose.family<Product?, String>(
  (ref, id) => ref.watch(productRepositoryProvider).watchProduct(id),
);
