import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/transaction_number.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/purchase_order.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/domain/repositories/purchase_order_repository.dart';

import 'business_guard.dart';

/// Implementasi [PurchaseOrderRepository] berbasis Drift SQLite.
/// `receiveOrder` mengeksekusi pembaruan status PO + transaksi `STOCK_IN` resmi dalam SATU transaksi atomik.
class DriftPurchaseOrderRepository implements PurchaseOrderRepository {
  DriftPurchaseOrderRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  void _requireOwner() {
    if (!_session.canManageSuppliers) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola Purchase Order.');
    }
  }

  @override
  Stream<List<PurchaseOrder>> watchOrders({PurchaseOrderStatus? status}) => _db.purchaseOrderDao
      .watchList(_businessId, status: status)
      .map((views) => views.map(purchaseOrderFromView).toList());

  @override
  Future<PurchaseOrder> createOrder({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  }) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final supplier =
          await _db.supplierDao.getById(_businessId, supplierId) ??
          (throw const NotFoundException('Supplier tidak ditemukan.'));
      if (supplier.status != SupplierStatus.active) {
        throw ValidationException({'supplier': 'Supplier berstatus arsip tidak dapat dipakai untuk PO baru.'});
      }
      if (items.isEmpty) {
        throw ValidationException({'items': 'Tambahkan minimal 1 produk ke Purchase Order.'});
      }

      // Gabungkan item dengan productId sama.
      final merged = <String, PurchaseOrderItemInput>{};
      for (final item in items) {
        if (item.quantity < 1) {
          throw ValidationException({'items': 'Jumlah setiap produk minimal 1.'});
        }
        if (item.unitCost < 0) {
          throw ValidationException({'items': 'Harga beli tidak boleh negatif.'});
        }
        final prev = merged[item.productId];
        merged[item.productId] = prev == null
            ? item
            : PurchaseOrderItemInput(
                productId: item.productId,
                quantity: prev.quantity + item.quantity,
                unitCost: item.unitCost,
              );
      }

      for (final productId in merged.keys) {
        final prod =
            await _db.productDao.getById(_businessId, productId) ??
            (throw const NotFoundException('Produk tidak ditemukan.'));
        if (prod.status != ProductStatus.active) {
          throw ProductArchivedException(prod.id);
        }
      }

      final now = clock.now().toUtc();
      final year = now.toLocal().year;
      final prefix = 'PO-${_session.businessCode}-$year-';
      final seq = await _db.purchaseOrderDao.countOrdersForPrefix(_businessId, prefix);
      final orderNumber = '$prefix${seq.toString().padLeft(4, '0')}';
      final orderId = _ids.newId();
      final cleanNotes = notes?.trim();

      await _db.purchaseOrderDao.insertHeader(
        PurchaseOrdersCompanion.insert(
          id: orderId,
          businessId: _businessId,
          orderNumber: orderNumber,
          supplierId: supplier.id,
          status: PurchaseOrderStatus.draft,
          notes: Value(cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes),
          createdBy: _session.userId,
          createdAt: now,
          updatedAt: now,
        ),
      );

      for (final item in merged.values) {
        await _db.purchaseOrderDao.insertItem(
          PurchaseOrderItemsCompanion.insert(
            id: _ids.newId(),
            businessId: _businessId,
            orderId: orderId,
            productId: item.productId,
            quantity: item.quantity,
            unitCost: Value(item.unitCost),
            createdAt: now,
          ),
        );
      }

      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.purchaseOrderCreated,
          entityType: 'PURCHASE_ORDER',
          entityId: orderId,
          summary: 'Buat $orderNumber ke ${supplier.name} (${merged.length} produk)',
          createdAt: now,
        ),
      );

      return purchaseOrderFromView((await _db.purchaseOrderDao.getView(_businessId, orderId))!);
    });
  }

  @override
  Future<PurchaseOrder> markOrdered(String orderId) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final view =
          await _db.purchaseOrderDao.getView(_businessId, orderId) ??
          (throw const NotFoundException('Purchase Order tidak ditemukan.'));
      if (view.header.status != PurchaseOrderStatus.draft) {
        throw ValidationException({'status': 'Hanya PO berstatus Draft yang dapat ditandai Dipesan.'});
      }
      final now = clock.now().toUtc();
      await _db.purchaseOrderDao.updateHeader(
        _businessId,
        orderId,
        PurchaseOrdersCompanion(status: const Value(PurchaseOrderStatus.ordered), updatedAt: Value(now)),
      );
      return purchaseOrderFromView((await _db.purchaseOrderDao.getView(_businessId, orderId))!);
    });
  }

  @override
  Future<({PurchaseOrder order, StockTransaction transaction})> receiveOrder(String orderId, {String? notes}) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final view =
          await _db.purchaseOrderDao.getView(_businessId, orderId) ??
          (throw const NotFoundException('Purchase Order tidak ditemukan.'));
      if (view.header.status == PurchaseOrderStatus.received) {
        throw ValidationException({'status': 'Purchase Order ini sudah diterima sebelumnya.'});
      }
      if (view.header.status == PurchaseOrderStatus.cancelled) {
        throw ValidationException({'status': 'Purchase Order yang dibatalkan tidak dapat diterima.'});
      }

      final now = clock.now().toUtc();
      final year = now.toLocal().year;
      final seq = await _db.transactionDao.nextSequence(
        _businessId,
        transactionNumberPrefix(_session.businessCode, year),
      );
      final txNumber = formatTransactionNumber(_session.businessCode, year, seq);
      final txId = _ids.newId();
      final cleanNotes = notes?.trim();
      final txNotes = (cleanNotes == null || cleanNotes.isEmpty)
          ? 'Penerimaan ${view.header.orderNumber} (${view.supplier.name})'
          : 'Penerimaan ${view.header.orderNumber} (${view.supplier.name}) · $cleanNotes';

      await _db.transactionDao.insertHeader(
        StockTransactionsCompanion.insert(
          id: txId,
          businessId: _businessId,
          transactionNumber: txNumber,
          type: TransactionType.stockIn,
          createdBy: _session.userId,
          transactionAt: now,
          syncStatus: SyncStatus.pending,
          createdAt: now,
          updatedAt: now,
          notes: Value(txNotes),
        ),
      );

      var totalQty = 0;
      for (final line in view.items) {
        final prod = await _db.productDao.getById(_businessId, line.item.productId);
        if (prod == null) throw const NotFoundException('Produk pada PO tidak ditemukan.');
        if (prod.status != ProductStatus.active) throw ProductArchivedException(prod.id);
        final snapshotCost = line.item.unitCost > 0 ? line.item.unitCost : prod.costPrice;
        totalQty += line.item.quantity;
        await _db.transactionDao.insertItem(
          StockTransactionItemsCompanion.insert(
            id: _ids.newId(),
            businessId: _businessId,
            transactionId: txId,
            productId: prod.id,
            quantity: line.item.quantity,
            createdAt: now,
            unitCostSnapshot: Value(snapshotCost),
          ),
        );
        await _db.productDao.addStock(_businessId, prod.id, line.item.quantity);
      }

      await _db.purchaseOrderDao.updateHeader(
        _businessId,
        orderId,
        PurchaseOrdersCompanion(
          status: const Value(PurchaseOrderStatus.received),
          receivedAt: Value(now),
          receivedTransactionId: Value(txId),
          updatedAt: Value(now),
        ),
      );

      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.purchaseOrderReceived,
          entityType: 'PURCHASE_ORDER',
          entityId: orderId,
          summary: 'Terima ${view.header.orderNumber} (+$totalQty unit -> #$txNumber)',
          createdAt: now,
        ),
      );

      final updatedOrder = purchaseOrderFromView((await _db.purchaseOrderDao.getView(_businessId, orderId))!);
      final createdTx = transactionFromView((await _db.transactionDao.getView(_businessId, txId))!);
      return (order: updatedOrder, transaction: createdTx);
    });
  }

  @override
  Future<PurchaseOrder> cancelOrder(String orderId) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final view =
          await _db.purchaseOrderDao.getView(_businessId, orderId) ??
          (throw const NotFoundException('Purchase Order tidak ditemukan.'));
      if (view.header.status == PurchaseOrderStatus.received) {
        throw ValidationException({'status': 'PO yang sudah diterima tidak dapat dibatalkan.'});
      }
      if (view.header.status == PurchaseOrderStatus.cancelled) {
        return purchaseOrderFromView(view);
      }
      final now = clock.now().toUtc();
      await _db.purchaseOrderDao.updateHeader(
        _businessId,
        orderId,
        PurchaseOrdersCompanion(status: const Value(PurchaseOrderStatus.cancelled), updatedAt: Value(now)),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.purchaseOrderCancelled,
          entityType: 'PURCHASE_ORDER',
          entityId: orderId,
          summary: 'Batalkan ${view.header.orderNumber}',
          createdAt: now,
        ),
      );
      return purchaseOrderFromView((await _db.purchaseOrderDao.getView(_businessId, orderId))!);
    });
  }
}
