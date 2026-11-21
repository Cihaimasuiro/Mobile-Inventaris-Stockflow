import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/domain/entities/product.dart';

/// Daftar produk aktif lokal dengan pencarian case-insensitive di nama atau SKU/barcode.
final productListProvider = StreamProvider.autoDispose.family<List<Product>, String>(
  (ref, query) => ref.watch(productRepositoryProvider).watchProducts(query: query),
);

/// Detail satu produk lokal berdasarkan ID.
final productDetailProvider = StreamProvider.autoDispose.family<Product?, String>(
  (ref, id) => ref.watch(productRepositoryProvider).watchProduct(id),
);
