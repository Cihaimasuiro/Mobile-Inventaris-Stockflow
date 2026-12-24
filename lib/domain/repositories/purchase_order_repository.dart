import '../entities/enums.dart';
import '../entities/purchase_order.dart';
import '../entities/stock_transaction.dart';

/// Kontrak manajemen Purchase Order (PO) per bisnis (PRD Fase 3, khusus Owner).
abstract interface class PurchaseOrderRepository {
  Stream<List<PurchaseOrder>> watchOrders({PurchaseOrderStatus? status});

  Future<PurchaseOrder> createOrder({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  });

  /// Mengubah status DRAFT -> ORDERED.
  Future<PurchaseOrder> markOrdered(String orderId);

  /// ATOMIK: mengubah status DRAFT/ORDERED -> RECEIVED dan membuat transaksi resmi `STOCK_IN`
  /// agar stok bertambah + masuk antrean sync + menjaga `unit_cost_snapshot`.
  Future<({PurchaseOrder order, StockTransaction transaction})> receiveOrder(String orderId, {String? notes});

  /// Membatalkan PO yang belum diterima (`DRAFT` atau `ORDERED`).
  Future<PurchaseOrder> cancelOrder(String orderId);
}
