import 'enums.dart';

/// Item masukan saat membuat Purchase Order baru.
class PurchaseOrderItemInput {
  const PurchaseOrderItemInput({required this.productId, required this.quantity, required this.unitCost});

  final String productId;
  final int quantity;
  final int unitCost;
}

/// Rincian item produk dalam sebuah Purchase Order.
class PurchaseOrderItem {
  const PurchaseOrderItem({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unit,
    required this.quantity,
    required this.unitCost,
  });

  final String id;
  final String productId;
  final String productName;
  final String unit;
  final int quantity;
  final int unitCost;

  int get lineTotal => quantity * unitCost;
}

/// Purchase Order (PO) ke supplier; saat diterima (`receiveOrder`) otomatis membentuk `STOCK_IN`.
class PurchaseOrder {
  const PurchaseOrder({
    required this.id,
    required this.businessId,
    required this.orderNumber,
    required this.supplierId,
    required this.supplierName,
    required this.status,
    required this.items,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.notes,
    this.receivedAt,
    this.receivedTransactionId,
  });

  final String id;
  final String businessId;
  final String orderNumber;
  final String supplierId;
  final String supplierName;
  final PurchaseOrderStatus status;
  final List<PurchaseOrderItem> items;
  final String? notes;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? receivedAt;
  final String? receivedTransactionId;

  int get totalQuantity => items.fold(0, (sum, i) => sum + i.quantity);
  int get totalCost => items.fold(0, (sum, i) => sum + i.lineTotal);
}
