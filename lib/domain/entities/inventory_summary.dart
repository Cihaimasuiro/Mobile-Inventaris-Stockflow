import 'product.dart';

/// Ringkasan nilai aset dan stok untuk satu kategori produk.
class CategoryValuation {
  const CategoryValuation({
    required this.categoryName,
    required this.skuCount,
    required this.totalUnits,
    required this.totalCostValue,
    required this.totalSellingValue,
  });

  final String categoryName;
  final int skuCount;
  final int totalUnits;
  final int totalCostValue;
  final int totalSellingValue;
}

/// Ringkasan aset & stok toko (PRD Bagian 21 Fase 2):
/// Total SKU aktif, Total Unit, Total Nilai Modal Aset (`Σ stok × cost_price`),
/// Potensi Nilai Jual (`Σ stok × selling_price`), serta breakdown per kategori.
class InventorySummary {
  const InventorySummary({
    required this.activeSkuCount,
    required this.archivedSkuCount,
    required this.inStockSkuCount,
    required this.outOfStockSkuCount,
    required this.totalUnits,
    required this.totalCostValue,
    required this.totalSellingValue,
    required this.productsMissingCostCount,
    required this.categories,
    this.lowStockSkuCount = 0,
  });

  static const String uncategorizedLabel = 'Tanpa Kategori';

  final int activeSkuCount;
  final int archivedSkuCount;
  final int inStockSkuCount;
  final int lowStockSkuCount;
  final int outOfStockSkuCount;
  final int totalUnits;
  final int totalCostValue;
  final int totalSellingValue;
  final int productsMissingCostCount;
  final List<CategoryValuation> categories;

  int get potentialMargin => totalSellingValue - totalCostValue;

  /// Menghitung ringkasan aset dari daftar produk bisnis (produk ARCHIVED tidak dihitung
  /// dalam valuasi aset aktif).
  factory InventorySummary.fromProducts(Iterable<Product> products) {
    var activeSkuCount = 0;
    var archivedSkuCount = 0;
    var inStockSkuCount = 0;
    var lowStockSkuCount = 0;
    var outOfStockSkuCount = 0;
    var totalUnits = 0;
    var totalCostValue = 0;
    var totalSellingValue = 0;
    var productsMissingCostCount = 0;

    final byCategory = <String, _CategoryAcc>{};

    for (final p in products) {
      if (!p.isActive) {
        archivedSkuCount++;
        continue;
      }

      activeSkuCount++;
      if (p.currentStock > 0) {
        inStockSkuCount++;
      } else {
        outOfStockSkuCount++;
      }
      if (p.isLowStock) {
        lowStockSkuCount++;
      }

      final costVal = p.currentStock * p.costPrice;
      final sellVal = p.currentStock * p.sellingPrice;
      totalUnits += p.currentStock;
      totalCostValue += costVal;
      totalSellingValue += sellVal;
      if (p.costPrice == 0 && p.currentStock > 0) {
        productsMissingCostCount++;
      }

      final label = (p.category == null || p.category!.trim().isEmpty) ? uncategorizedLabel : p.category!.trim();
      final acc = byCategory.putIfAbsent(label, () => _CategoryAcc(label));
      acc.skuCount++;
      acc.totalUnits += p.currentStock;
      acc.totalCostValue += costVal;
      acc.totalSellingValue += sellVal;
    }

    final categories =
        byCategory.values
            .map(
              (a) => CategoryValuation(
                categoryName: a.name,
                skuCount: a.skuCount,
                totalUnits: a.totalUnits,
                totalCostValue: a.totalCostValue,
                totalSellingValue: a.totalSellingValue,
              ),
            )
            .toList()
          ..sort((a, b) {
            final byCost = b.totalCostValue.compareTo(a.totalCostValue);
            if (byCost != 0) return byCost;
            final byUnits = b.totalUnits.compareTo(a.totalUnits);
            if (byUnits != 0) return byUnits;
            return a.categoryName.toLowerCase().compareTo(b.categoryName.toLowerCase());
          });

    return InventorySummary(
      activeSkuCount: activeSkuCount,
      archivedSkuCount: archivedSkuCount,
      inStockSkuCount: inStockSkuCount,
      lowStockSkuCount: lowStockSkuCount,
      outOfStockSkuCount: outOfStockSkuCount,
      totalUnits: totalUnits,
      totalCostValue: totalCostValue,
      totalSellingValue: totalSellingValue,
      productsMissingCostCount: productsMissingCostCount,
      categories: List<CategoryValuation>.unmodifiable(categories),
    );
  }
}

class _CategoryAcc {
  _CategoryAcc(this.name);

  final String name;
  int skuCount = 0;
  int totalUnits = 0;
  int totalCostValue = 0;
  int totalSellingValue = 0;
}
