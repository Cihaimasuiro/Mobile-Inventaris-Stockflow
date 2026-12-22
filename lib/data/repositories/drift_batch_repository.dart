import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/transaction_number.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product_batch.dart';
import 'package:stokflow/domain/repositories/batch_repository.dart';

import 'business_guard.dart';

/// Implementasi [BatchRepository] berbasis Drift SQLite (pelacakan kedaluwarsa & FEFO).
class DriftBatchRepository implements BatchRepository {
  DriftBatchRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  @override
  Stream<List<ProductBatch>> watchBatches({String? productId, bool onlyPositive = true}) => _db.batchDao
      .watchList(_businessId, productId: productId, onlyPositive: onlyPositive)
      .map((views) => views.map(batchFromView).toList());

  @override
  Future<ProductBatch> addBatch({
    required String productId,
    required String batchCode,
    required DateTime expiryDate,
    required int quantity,
    int? unitCost,
    bool recordStockIn = false,
  }) {
    return _db.transaction(() async {
      if (!_session.canManageBatches) {
        throw const ForbiddenException('Hanya Owner yang dapat mencatat batch kedaluwarsa.');
      }
      await requireActiveBusiness(_db, _businessId);
      final cleanCode = batchCode.trim().toUpperCase();
      final errors = <String, String>{
        if (cleanCode.isEmpty) 'batchCode': 'Kode batch wajib diisi.',
        if (cleanCode.length > 40) 'batchCode': 'Kode batch maksimal 40 karakter.',
        if (quantity < 1) 'quantity': 'Jumlah batch minimal 1.',
        if (unitCost != null && unitCost < 0) 'unitCost': 'Harga modal tidak boleh negatif.',
      };
      if (errors.isNotEmpty) throw ValidationException(errors);

      final product =
          await _db.productDao.getById(_businessId, productId) ??
          (throw const NotFoundException('Produk tidak ditemukan.'));
      if (product.status != ProductStatus.active) {
        throw ProductArchivedException(product.id);
      }

      final now = clock.now().toUtc();
      final resolvedCost = unitCost ?? product.costPrice;
      final id = _ids.newId();
      await _db.batchDao.insertRow(
        ProductBatchesCompanion.insert(
          id: id,
          businessId: _businessId,
          productId: product.id,
          batchCode: cleanCode,
          expiryDate: expiryDate.toUtc(),
          quantity: Value(quantity),
          unitCost: Value(resolvedCost),
          createdAt: now,
          updatedAt: now,
        ),
      );

      if (recordStockIn) {
        final year = now.toLocal().year;
        final seq = await _db.transactionDao.nextSequence(
          _businessId,
          transactionNumberPrefix(_session.businessCode, year),
        );
        final txId = _ids.newId();
        final txNumber = formatTransactionNumber(_session.businessCode, year, seq);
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
            notes: Value('Batch $cleanCode'),
          ),
        );
        await _db.transactionDao.insertItem(
          StockTransactionItemsCompanion.insert(
            id: _ids.newId(),
            businessId: _businessId,
            transactionId: txId,
            productId: product.id,
            quantity: quantity,
            createdAt: now,
            unitCostSnapshot: Value(resolvedCost),
          ),
        );
        await _db.productDao.addStock(_businessId, product.id, quantity);
      }

      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.batchAdded,
          entityType: 'PRODUCT',
          entityId: product.id,
          summary: 'Catat batch $cleanCode untuk ${product.name} ($quantity ${product.unit})',
          createdAt: now,
        ),
      );

      return batchFromView((await _db.batchDao.getView(_businessId, id))!);
    });
  }
}
