import '../entities/product_batch.dart';

/// Kontrak pelacakan Batch & Tanggal Kedaluwarsa (FEFO, PRD Fase 3).
abstract interface class BatchRepository {
  /// Daftar batch urut FEFO (`expiryDate ASC`), opsional filter per produk / hanya qty > 0.
  Stream<List<ProductBatch>> watchBatches({String? productId, bool onlyPositive = true});

  /// Menambah catatan batch baru untuk produk aktif (opsional membuat transaksi `STOCK_IN` atomik).
  Future<ProductBatch> addBatch({
    required String productId,
    required String batchCode,
    required DateTime expiryDate,
    required int quantity,
    int? unitCost,
    bool recordStockIn = false,
  });
}
