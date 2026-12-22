import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/products.dart';
import '../tables/stock_transaction_items.dart';
import '../tables/stock_transactions.dart';

part 'pull_merge_dao.g.dart';

typedef PullApplyResult = ({int skippedProducts, int skippedTransactions});

/// Aturan merge hasil pull (KONTRAK BERSAMA v1, bagian 7.2). Server adalah otoritas untuk data
/// yang sudah SYNCED; perubahan lokal yang belum terkirim tidak pernah ditimpa.
///
/// Baris yang tidak berubah tidak ditulis. Pull selalu mengulang jendela overlap, dan setiap tulisan
/// membangunkan pemantau antrean (`SyncDao.watchUnsynced`) yang lalu memicu siklus sync berikutnya.
@DriftAccessor(tables: [Products, StockTransactions, StockTransactionItems])
class PullMergeDao extends DatabaseAccessor<AppDatabase> with _$PullMergeDaoMixin {
  PullMergeDao(super.attachedDatabase);

  /// Merge atomik untuk hasil pull lengkap (semua halaman):
  /// 1. Sisipkan/perbarui field master produk (tanpa memfinalisasi stok dulu) agar semua produk
  ///    dikenal oleh transaksi lintas halaman.
  /// 2. Terapkan semua transaksi (mengubah transaksi lokal PENDING/FAILED yang sudah diterima
  ///    server menjadi SYNCED).
  /// 3. Hitung ulang `current_stock = max(0, serverStock + remainingPendingDelta)` agar transaksi
  ///    yang baru dikonfirmasi server tidak pernah dihitung dua kali.
  Future<PullApplyResult> applyPull(
    String businessId, {
    required List<PulledProduct> products,
    required List<PulledTransaction> transactions,
    required DateTime at,
    required String Function() newId,
  }) => transaction(() async {
    final (:skipped, :serverStocks) = await _upsertProductMasters(businessId, products, at.toUtc());
    final skippedTransactions = await _applyTransactionsInTx(businessId, transactions, newId: newId);
    await _reconcileProductStocks(businessId, serverStocks);
    return (skippedProducts: skipped, skippedTransactions: skippedTransactions);
  });

  /// Mengembalikan jumlah baris yang dilewati (bukan milik bisnis ini).
  ///
  /// - Belum ada lokal, atau lokal SYNCED: timpa semua field master dengan data server.
  /// - Lokal PENDING/FAILED: field master lokal menang sampai terkirim.
  /// - Stok SELALU `stok server + pendingDelta` (tidak kurang dari 0), sehingga stok tidak
  ///   melompat mundur akibat transaksi lokal yang belum terkirim.
  Future<int> applyProducts(String businessId, List<PulledProduct> pulled, DateTime at) => transaction(() async {
    final (:skipped, :serverStocks) = await _upsertProductMasters(businessId, pulled, at.toUtc());
    await _reconcileProductStocks(businessId, serverStocks);
    return skipped;
  });

  /// Transaksi immutable: yang belum ada disisipkan sebagai SYNCED beserta item; yang sudah ada
  /// hanya diperbarui nomor dan statusnya. Transaksi yang merujuk produk tak dikenal dilewati.
  Future<int> applyTransactions(
    String businessId,
    List<PulledTransaction> pulled, {
    required String Function() newId,
  }) => transaction(() => _applyTransactionsInTx(businessId, pulled, newId: newId));

  Future<({int skipped, Map<String, int> serverStocks})> _upsertProductMasters(
    String businessId,
    List<PulledProduct> pulled,
    DateTime atUtc,
  ) async {
    var skipped = 0;
    final serverStocks = <String, int>{};
    for (final p in pulled) {
      final existing = await (select(products)..where((r) => r.id.equals(p.id))).getSingleOrNull();
      if (p.businessId != businessId || (existing != null && existing.businessId != businessId)) {
        skipped++;
        continue;
      }
      serverStocks[p.id] = p.currentStock;
      final scope = update(products)..where((r) => r.businessId.equals(businessId) & r.id.equals(p.id));

      if (existing == null) {
        await into(products).insert(
          ProductsCompanion.insert(
            id: p.id,
            businessId: businessId,
            name: p.name,
            unit: p.unit,
            status: p.status,
            syncStatus: SyncStatus.synced,
            createdAt: p.createdAt.toUtc(),
            updatedAt: p.updatedAt.toUtc(),
            skuBarcode: Value(p.skuBarcode),
            category: Value(p.category),
            costPrice: Value(p.costPrice),
            sellingPrice: Value(p.sellingPrice),
            currentStock: Value(math.max(0, p.currentStock)),
            lastSyncedAt: Value(atUtc),
          ),
        );
      } else if (existing.syncStatus == SyncStatus.synced) {
        final master = ProductsCompanion(
          skuBarcode: Value(p.skuBarcode),
          name: Value(p.name),
          // Pertahankan kategori lokal bila backend belum mengirim kolom category.
          category: p.category != null ? Value(p.category) : const Value.absent(),
          unit: Value(p.unit),
          costPrice: Value(p.costPrice),
          sellingPrice: Value(p.sellingPrice),
          status: Value(p.status),
          updatedAt: Value(p.updatedAt.toUtc()),
          syncErrorCode: const Value(null),
        );
        if (existing.lastSyncedAt == null || existing.copyWithCompanion(master) != existing) {
          await scope.write(master.copyWith(lastSyncedAt: Value(atUtc)));
        }
      } else if (existing.lastSyncedAt == null) {
        // Server mengenal produk ini, tapi perubahan master lokal belum terkirim.
        await scope.write(ProductsCompanion(lastSyncedAt: Value(atUtc)));
      }
    }
    return (skipped: skipped, serverStocks: serverStocks);
  }

  Future<void> _reconcileProductStocks(String businessId, Map<String, int> serverStocks) async {
    for (final entry in serverStocks.entries) {
      final stock = math.max(0, entry.value + await db.syncDao.pendingDelta(businessId, entry.key));
      await (update(products)..where(
            (r) => r.businessId.equals(businessId) & r.id.equals(entry.key) & r.currentStock.equals(stock).not(),
          ))
          .write(ProductsCompanion(currentStock: Value(stock)));
    }
  }

  Future<int> _applyTransactionsInTx(
    String businessId,
    List<PulledTransaction> pulled, {
    required String Function() newId,
  }) async {
    var skipped = 0;
    for (final t in pulled) {
      final existing = await (select(stockTransactions)..where((r) => r.id.equals(t.id))).getSingleOrNull();
      if (t.businessId != businessId || (existing != null && existing.businessId != businessId)) {
        skipped++;
        continue;
      }
      if (existing != null) {
        final confirmed = StockTransactionsCompanion(
          transactionNumber: Value(t.number),
          syncStatus: const Value(SyncStatus.synced),
          syncErrorCode: const Value(null),
        );
        if (existing.copyWithCompanion(confirmed) != existing) {
          await (update(
            stockTransactions,
          )..where((r) => r.businessId.equals(businessId) & r.id.equals(t.id))).write(confirmed);
        }
        continue;
      }
      if (!await _allProductsKnown(businessId, t.items)) {
        skipped++;
        continue;
      }
      final createdAtUtc = t.createdAt.toUtc();
      await into(stockTransactions).insert(
        StockTransactionsCompanion.insert(
          id: t.id,
          businessId: businessId,
          transactionNumber: t.number,
          type: t.type,
          createdBy: t.createdBy,
          transactionAt: t.transactionAt.toUtc(),
          syncStatus: SyncStatus.synced,
          createdAt: createdAtUtc,
          updatedAt: createdAtUtc,
          notes: Value(t.notes),
        ),
      );
      for (final item in t.items) {
        await into(stockTransactionItems).insert(
          StockTransactionItemsCompanion.insert(
            id: item.id ?? newId(),
            businessId: businessId,
            transactionId: t.id,
            productId: item.productId,
            quantity: item.quantity,
            createdAt: createdAtUtc,
            unitCostSnapshot: Value(item.unitCostSnapshot),
          ),
        );
      }
    }
    return skipped;
  }

  Future<bool> _allProductsKnown(String businessId, List<PulledItem> items) async {
    for (final item in items) {
      final row = await (select(
        products,
      )..where((p) => p.id.equals(item.productId) & p.businessId.equals(businessId))).getSingleOrNull();
      if (row == null) return false;
    }
    return true;
  }
}
