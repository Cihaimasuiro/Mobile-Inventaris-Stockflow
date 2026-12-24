import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/transaction_number.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/purchase_order.dart';
import '../../domain/entities/stock_transaction.dart';
import '../../domain/repositories/purchase_order_repository.dart';
import 'fake_backend.dart';

class InMemoryPurchaseOrderRepository implements PurchaseOrderRepository {
  InMemoryPurchaseOrderRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  AuthSession _requireOwner() {
    final s = _session();
    if (!s.canManageSuppliers) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola Purchase Order.');
    }
    if (_backend.statusOf(s.businessId) != BusinessStatus.active) {
      throw const BusinessInactiveException();
    }
    return s;
  }

  @override
  Stream<List<PurchaseOrder>> watchOrders({PurchaseOrderStatus? status}) => _backend.watch(() {
    final bizId = _session().businessId;
    final list = [
      for (final po in _backend.purchaseOrders)
        if (po.businessId == bizId && (status == null || po.status == status)) po,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });

  @override
  Future<PurchaseOrder> createOrder({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  }) async {
    final s = _requireOwner();
    final supIndex = _backend.suppliers.indexWhere((x) => x.businessId == s.businessId && x.id == supplierId);
    if (supIndex == -1) throw const NotFoundException('Supplier tidak ditemukan.');
    final supplier = _backend.suppliers[supIndex];
    if (!supplier.isActive) {
      throw ValidationException({'supplier': 'Supplier berstatus arsip tidak dapat dipakai untuk PO baru.'});
    }
    if (items.isEmpty) {
      throw ValidationException({'items': 'Tambahkan minimal 1 produk ke Purchase Order.'});
    }

    final merged = <String, PurchaseOrderItemInput>{};
    for (final item in items) {
      if (item.quantity < 1) throw ValidationException({'items': 'Jumlah setiap produk minimal 1.'});
      if (item.unitCost < 0) throw ValidationException({'items': 'Harga beli tidak boleh negatif.'});
      final prev = merged[item.productId];
      merged[item.productId] = prev == null
          ? item
          : PurchaseOrderItemInput(
              productId: item.productId,
              quantity: prev.quantity + item.quantity,
              unitCost: item.unitCost,
            );
    }

    final resolvedItems = <PurchaseOrderItem>[];
    for (final item in merged.values) {
      final prod =
          _backend.findProduct(s.businessId, item.productId) ??
          (throw const NotFoundException('Produk tidak ditemukan.'));
      if (!prod.isActive) throw ProductArchivedException(prod.id);
      resolvedItems.add(
        PurchaseOrderItem(
          id: _backend.ids.newId(),
          productId: prod.id,
          productName: prod.name,
          unit: prod.unit,
          quantity: item.quantity,
          unitCost: item.unitCost,
        ),
      );
    }

    final now = clock.now().toUtc();
    final prefix = 'PO-${s.businessCode}-${now.toLocal().year}-';
    var maxSeq = 0;
    for (final existing in _backend.purchaseOrders.where(
      (po) => po.businessId == s.businessId && po.orderNumber.startsWith(prefix),
    )) {
      final n = int.tryParse(existing.orderNumber.substring(prefix.length)) ?? 0;
      if (n > maxSeq) maxSeq = n;
    }
    final orderNumber = '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
    final cleanNotes = notes?.trim();
    final order = PurchaseOrder(
      id: _backend.ids.newId(),
      businessId: s.businessId,
      orderNumber: orderNumber,
      supplierId: supplier.id,
      supplierName: supplier.name,
      status: PurchaseOrderStatus.draft,
      items: resolvedItems,
      notes: (cleanNotes == null || cleanNotes.isEmpty) ? null : cleanNotes,
      createdBy: s.userId,
      createdAt: now,
      updatedAt: now,
    );
    _backend.purchaseOrders.add(order);
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.purchaseOrderCreated,
        entityType: 'PURCHASE_ORDER',
        entityId: order.id,
        summary: 'Buat $orderNumber ke ${supplier.name} (${resolvedItems.length} produk)',
        createdAt: now,
      ),
    );
    _backend.notify();
    return order;
  }

  @override
  Future<PurchaseOrder> markOrdered(String orderId) async {
    final s = _requireOwner();
    final idx = _backend.purchaseOrders.indexWhere((x) => x.businessId == s.businessId && x.id == orderId);
    if (idx == -1) throw const NotFoundException('Purchase Order tidak ditemukan.');
    final current = _backend.purchaseOrders[idx];
    if (current.status != PurchaseOrderStatus.draft) {
      throw ValidationException({'status': 'Hanya PO berstatus Draft yang dapat ditandai Dipesan.'});
    }
    final now = clock.now().toUtc();
    final updated = PurchaseOrder(
      id: current.id,
      businessId: current.businessId,
      orderNumber: current.orderNumber,
      supplierId: current.supplierId,
      supplierName: current.supplierName,
      status: PurchaseOrderStatus.ordered,
      items: current.items,
      notes: current.notes,
      createdBy: current.createdBy,
      createdAt: current.createdAt,
      updatedAt: now,
    );
    _backend.purchaseOrders[idx] = updated;
    _backend.notify();
    return updated;
  }

  @override
  Future<({PurchaseOrder order, StockTransaction transaction})> receiveOrder(String orderId, {String? notes}) async {
    final s = _requireOwner();
    final idx = _backend.purchaseOrders.indexWhere((x) => x.businessId == s.businessId && x.id == orderId);
    if (idx == -1) throw const NotFoundException('Purchase Order tidak ditemukan.');
    final current = _backend.purchaseOrders[idx];
    if (current.status == PurchaseOrderStatus.received) {
      throw ValidationException({'status': 'Purchase Order ini sudah diterima sebelumnya.'});
    }
    if (current.status == PurchaseOrderStatus.cancelled) {
      throw ValidationException({'status': 'Purchase Order yang dibatalkan tidak dapat diterima.'});
    }

    final now = clock.now().toUtc();
    final txItems = <StockTransactionItem>[];
    for (final line in current.items) {
      final prod =
          _backend.findProduct(s.businessId, line.productId) ??
          (throw const NotFoundException('Produk pada PO tidak ditemukan.'));
      if (!prod.isActive) throw ProductArchivedException(prod.id);
      txItems.add(
        StockTransactionItem(
          id: _backend.ids.newId(),
          productId: prod.id,
          productName: prod.name,
          unit: prod.unit,
          quantity: line.quantity,
          unitCostSnapshot: line.unitCost > 0 ? line.unitCost : prod.costPrice,
        ),
      );
    }

    final prefix = transactionNumberPrefix(s.businessCode, now.toLocal().year);
    final seq =
        maxSequence(prefix, _backend.transactions.where((t) => t.businessId == s.businessId).map((t) => t.number)) + 1;
    final txNumber = formatTransactionNumber(s.businessCode, now.toLocal().year, seq);
    final cleanNotes = notes?.trim();
    final txNotes = (cleanNotes == null || cleanNotes.isEmpty)
        ? 'Penerimaan ${current.orderNumber} (${current.supplierName})'
        : 'Penerimaan ${current.orderNumber} (${current.supplierName}) · $cleanNotes';

    for (final item in txItems) {
      final prod = _backend.findProduct(s.businessId, item.productId)!;
      _backend.replaceProduct(prod.copyWith(currentStock: prod.currentStock + item.quantity));
    }

    final tx = StockTransaction(
      id: _backend.ids.newId(),
      businessId: s.businessId,
      number: txNumber,
      type: TransactionType.stockIn,
      notes: txNotes,
      createdBy: s.userId,
      transactionAt: now,
      createdAt: now,
      syncStatus: SyncStatus.pending,
      items: txItems,
    );
    _backend.transactions.add(tx);

    final updatedOrder = PurchaseOrder(
      id: current.id,
      businessId: current.businessId,
      orderNumber: current.orderNumber,
      supplierId: current.supplierId,
      supplierName: current.supplierName,
      status: PurchaseOrderStatus.received,
      items: current.items,
      notes: current.notes,
      createdBy: current.createdBy,
      createdAt: current.createdAt,
      updatedAt: now,
      receivedAt: now,
      receivedTransactionId: tx.id,
    );
    _backend.purchaseOrders[idx] = updatedOrder;

    final totalQty = txItems.fold<int>(0, (sum, i) => sum + i.quantity);
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.purchaseOrderReceived,
        entityType: 'PURCHASE_ORDER',
        entityId: orderId,
        summary: 'Terima ${current.orderNumber} (+$totalQty unit -> #$txNumber)',
        createdAt: now,
      ),
    );
    _backend.notify();
    return (order: updatedOrder, transaction: tx);
  }

  @override
  Future<PurchaseOrder> cancelOrder(String orderId) async {
    final s = _requireOwner();
    final idx = _backend.purchaseOrders.indexWhere((x) => x.businessId == s.businessId && x.id == orderId);
    if (idx == -1) throw const NotFoundException('Purchase Order tidak ditemukan.');
    final current = _backend.purchaseOrders[idx];
    if (current.status == PurchaseOrderStatus.received) {
      throw ValidationException({'status': 'PO yang sudah diterima tidak dapat dibatalkan.'});
    }
    if (current.status == PurchaseOrderStatus.cancelled) return current;
    final now = clock.now().toUtc();
    final updated = PurchaseOrder(
      id: current.id,
      businessId: current.businessId,
      orderNumber: current.orderNumber,
      supplierId: current.supplierId,
      supplierName: current.supplierName,
      status: PurchaseOrderStatus.cancelled,
      items: current.items,
      notes: current.notes,
      createdBy: current.createdBy,
      createdAt: current.createdAt,
      updatedAt: now,
    );
    _backend.purchaseOrders[idx] = updated;
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.purchaseOrderCancelled,
        entityType: 'PURCHASE_ORDER',
        entityId: orderId,
        summary: 'Batalkan ${current.orderNumber}',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }
}
