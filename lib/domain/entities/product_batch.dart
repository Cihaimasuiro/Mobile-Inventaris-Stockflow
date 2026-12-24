/// Batch produk dengan pelacakan tanggal kedaluwarsa (FEFO — First-Expired, First-Out, PRD Fase 3).
class ProductBatch {
  const ProductBatch({
    required this.id,
    required this.businessId,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.batchCode,
    required this.expiryDate,
    required this.quantity,
    required this.unitCost,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String productId;
  final String productName;
  final String unit;
  final String batchCode;
  final DateTime expiryDate;
  final int quantity;
  final int unitCost;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Jumlah hari kalender dari `now` hingga tanggal kedaluwarsa (negatif jika sudah lewat).
  int daysUntilExpiry(DateTime now) {
    final today = DateTime(now.toLocal().year, now.toLocal().month, now.toLocal().day);
    final exp = DateTime(expiryDate.toLocal().year, expiryDate.toLocal().month, expiryDate.toLocal().day);
    return exp.difference(today).inDays;
  }

  bool isExpired(DateTime now) => daysUntilExpiry(now) < 0;

  bool isExpiringSoon(DateTime now, {int withinDays = 30}) {
    final days = daysUntilExpiry(now);
    return days >= 0 && days <= withinDays;
  }

  ProductBatch copyWith({int? quantity, DateTime? updatedAt}) => ProductBatch(
    id: id,
    businessId: businessId,
    productId: productId,
    productName: productName,
    unit: unit,
    batchCode: batchCode,
    expiryDate: expiryDate,
    quantity: quantity ?? this.quantity,
    unitCost: unitCost,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
