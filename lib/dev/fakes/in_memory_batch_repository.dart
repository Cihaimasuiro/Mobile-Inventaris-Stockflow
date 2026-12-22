import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/transaction_number.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/product_batch.dart';
import '../../domain/entities/stock_transaction.dart';
import '../../domain/repositories/batch_repository.dart';
import 'fake_backend.dart';

class InMemoryBatchRepository implements BatchRepository {
  InMemoryBatchRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  @override
  Stream<List<ProductBatch>> watchBatches({String? productId, bool onlyPositive = true}) => _backend.watch(() {
    final bizId = _session().businessId;
    final list =
        [
          for (final b in _backend.batches)
            if (b.businessId == bizId &&
                (productId == null || productId.isEmpty || b.productId == productId) &&
                (!onlyPositive || b.quantity > 0))
              b,
        ]..sort((a, b) {
          final byExp = a.expiryDate.compareTo(b.expiryDate);
          return byExp != 0 ? byExp : a.createdAt.compareTo(b.createdAt);
        });
    return list;
  });

  @override
  Future<ProductBatch> addBatch({
    required String productId,
    required String batchCode,
    required DateTime expiryDate,
    required int quantity,
    int? unitCost,
    bool recordStockIn = false,
  }) async {
    final s = _session();
    if (!s.canManageBatches) {
      throw const ForbiddenException('Hanya Owner yang dapat mencatat batch kedaluwarsa.');
    }
    if (_backend.statusOf(s.businessId) != BusinessStatus.active) {
      throw const BusinessInactiveException();
    }
    final cleanCode = batchCode.trim().toUpperCase();
    final errors = <String, String>{
      if (cleanCode.isEmpty) 'batchCode': 'Kode batch wajib diisi.',
      if (cleanCode.length > 40) 'batchCode': 'Kode batch maksimal 40 karakter.',
      if (quantity < 1) 'quantity': 'Jumlah batch minimal 1.',
      if (unitCost != null && unitCost < 0) 'unitCost': 'Harga modal tidak boleh negatif.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final prod =
        _backend.findProduct(s.businessId, productId) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
    if (!prod.isActive) throw ProductArchivedException(prod.id);

    final now = clock.now().toUtc();
    final resolvedCost = unitCost ?? prod.costPrice;
    final created = ProductBatch(
      id: _backend.ids.newId(),
      businessId: s.businessId,
      productId: prod.id,
      productName: prod.name,
      unit: prod.unit,
      batchCode: cleanCode,
      expiryDate: expiryDate.toUtc(),
      quantity: quantity,
      unitCost: resolvedCost,
      createdAt: now,
      updatedAt: now,
    );
    _backend.batches.add(created);

    if (recordStockIn) {
      final prefix = transactionNumberPrefix(s.businessCode, now.toLocal().year);
      final seq =
          maxSequence(prefix, _backend.transactions.where((t) => t.businessId == s.businessId).map((t) => t.number)) +
          1;
      _backend.replaceProduct(prod.copyWith(currentStock: prod.currentStock + quantity));
      _backend.transactions.add(
        StockTransaction(
          id: _backend.ids.newId(),
          businessId: s.businessId,
          number: formatTransactionNumber(s.businessCode, now.toLocal().year, seq),
          type: TransactionType.stockIn,
          notes: 'Batch $cleanCode',
          createdBy: s.userId,
          transactionAt: now,
          createdAt: now,
          syncStatus: SyncStatus.pending,
          items: [
            StockTransactionItem(
              id: _backend.ids.newId(),
              productId: prod.id,
              productName: prod.name,
              unit: prod.unit,
              quantity: quantity,
              unitCostSnapshot: resolvedCost,
            ),
          ],
        ),
      );
    }

    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.batchAdded,
        entityType: 'PRODUCT',
        entityId: prod.id,
        summary: 'Catat batch $cleanCode untuk ${prod.name} ($quantity ${prod.unit})',
        createdAt: now,
      ),
    );
    _backend.notify();
    return created;
  }
}
