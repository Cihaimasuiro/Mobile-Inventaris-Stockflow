import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inventory_summary.dart';
import 'package:stokflow/domain/entities/product.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 18);

  Product make({
    required String id,
    required String name,
    String? category,
    required int cost,
    required int sell,
    required int stock,
    ProductStatus status = ProductStatus.active,
  }) => Product(
    id: id,
    businessId: 'biz-1',
    name: name,
    category: category,
    unit: 'pcs',
    costPrice: cost,
    sellingPrice: sell,
    currentStock: stock,
    status: status,
    syncStatus: SyncStatus.synced,
    createdAt: t0,
    updatedAt: t0,
  );

  test('menghitung SKU aktif, unit, nilai modal aset, potensi jual, margin, dan breakdown kategori', () {
    final summary = InventorySummary.fromProducts([
      make(id: '1', name: 'Kopi', category: 'Minuman', cost: 8000, sell: 15000, stock: 10),
      make(id: '2', name: 'Beras', category: 'Sembako', cost: 60000, sell: 70000, stock: 5),
      make(id: '3', name: 'Garam', category: null, cost: 0, sell: 4000, stock: 2),
      make(id: '4', name: 'Teh Habis', category: 'Minuman', cost: 3000, sell: 5000, stock: 0),
      // Produk arsip tidak boleh masuk hitungan aset aktif.
      make(
        id: '5',
        name: 'Arsip',
        category: 'Minuman',
        cost: 10000,
        sell: 20000,
        stock: 99,
        status: ProductStatus.archived,
      ),
    ]);

    expect(summary.activeSkuCount, 4);
    expect(summary.archivedSkuCount, 1);
    expect(summary.inStockSkuCount, 3);
    expect(summary.outOfStockSkuCount, 1);
    expect(summary.totalUnits, 17);
    // 10*8000 + 5*60000 + 2*0 + 0*3000 = 80_000 + 300_000 = 380_000
    expect(summary.totalCostValue, 380000);
    // 10*15000 + 5*70000 + 2*4000 + 0 = 150_000 + 350_000 + 8_000 = 508_000
    expect(summary.totalSellingValue, 508000);
    expect(summary.potentialMargin, 128000);
    expect(summary.productsMissingCostCount, 1);

    // Kategori terurut nilai modal terbesar dulu: Sembako (300k), Minuman (80k), Tanpa Kategori (0).
    expect(summary.categories.map((c) => c.categoryName), ['Sembako', 'Minuman', InventorySummary.uncategorizedLabel]);
    expect(summary.categories[0].totalCostValue, 300000);
    expect(summary.categories[1].skuCount, 2);
    expect(summary.categories[1].totalUnits, 10);
  });
}
