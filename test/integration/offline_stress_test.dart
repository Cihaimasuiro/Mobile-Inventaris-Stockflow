import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/observability/error_reporter.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/repositories/drift_audit_log_repository.dart';
import 'package:stokflow/data/repositories/drift_product_repository.dart';
import 'package:stokflow/data/repositories/drift_transaction_repository.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';

import '../data/repositories/fake_sync_server.dart';

/// Stress-test Offline-First (`v0.1.0-rc.1` Exit Criteria & PRD §18):
/// 60 transaksi offline beruntun, penolakan stok minus atomik, imutabilitas snapshot modal,
/// persistensi lintas restart SQLite file, pemulihan jaringan putus-nyambung, dan idempotensi UUID.
void main() {
  test(
    '60 transaksi offline beruntun + restart DB + jaringan putus-nyambung -> 0% kehilangan data & stok akurat',
    () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final tempDir = await Directory.systemTemp.createTemp('stokflow_stress_');
      addTearDown(() => tempDir.delete(recursive: true));
      final dbFile = File('${tempDir.path}${Platform.pathSeparator}stress.sqlite');

      const session = AuthSession(
        userId: 'owner-1',
        userName: 'Budi Santoso',
        businessId: 'biz-stress',
        businessCode: 'STR01',
        businessName: 'Toko Stress Test',
      );

      final server = FakeSyncServer(businessId: session.businessId, pageSize: 25);
      final reporter = ErrorReporter(logToDeveloper: false);

      // Fase 1: Mode Offline Penuh — buat 5 produk & 60 transaksi beruntun.
      var db = AppDatabase(NativeDatabase(dbFile));
      await db.businessDao.upsert(
        BusinessesCompanion.insert(
          id: session.businessId,
          code: session.businessCode,
          name: session.businessName,
          status: BusinessStatus.active,
          updatedAt: DateTime.utc(2026, 12, 18),
        ),
      );

      var products = DriftProductRepository(db, session);
      var transactions = DriftTransactionRepository(db, session);

      final productIds = <String>[];
      final expectedStock = <String, int>{};

      await withClock(Clock.fixed(DateTime.utc(2026, 12, 18, 1)), () async {
        final specs = [
          (name: 'Kopi Susu', category: 'Minuman', cost: 8000, sell: 15000, stock: 50, barcode: '8990001'),
          (name: 'Minyak Goreng', category: 'Sembako', cost: 14000, sell: 18000, stock: 40, barcode: '8990002'),
          (name: 'Beras 5kg', category: 'Sembako', cost: 60000, sell: 70000, stock: 30, barcode: '8990003'),
          (name: 'Gula 1kg', category: 'Sembako', cost: 15000, sell: 18500, stock: 25, barcode: '8990004'),
          (name: 'Sabun Cair', category: 'Kebersihan', cost: 12000, sell: 16000, stock: 20, barcode: '8990005'),
        ];
        for (final s in specs) {
          final created = await products.create(
            ProductInput(
              name: s.name,
              unit: 'pcs',
              costPrice: s.cost,
              sellingPrice: s.sell,
              skuBarcode: s.barcode,
              category: s.category,
            ),
            initialStock: s.stock,
          );
          productIds.add(created.id);
          expectedStock[created.id] = s.stock;
        }
      });

      // Jalankan 60 transaksi offline (bergantian STOCK_IN & STOCK_OUT, single & multi-item).
      String? earlyTxId;
      for (var i = 0; i < 60; i++) {
        final at = DateTime.utc(2026, 12, 18, 2).add(Duration(minutes: i));
        await withClock(Clock.fixed(at), () async {
          final p1 = productIds[i % productIds.length];
          final p2 = productIds[(i + 1) % productIds.length];
          final isStockIn = i % 3 != 0; // 40 STOCK_IN, 20 STOCK_OUT
          final qty1 = isStockIn ? 3 : 2;
          final qty2 = isStockIn ? 2 : 1;

          final tx = await transactions.createTransaction(
            NewTransaction(
              type: isStockIn ? TransactionType.stockIn : TransactionType.stockOut,
              notes: 'Offline batch #$i',
              transactionAt: at,
              items: i.isEven
                  ? [
                      NewTransactionItem(productId: p1, quantity: qty1),
                      NewTransactionItem(productId: p2, quantity: qty2),
                    ]
                  : [NewTransactionItem(productId: p1, quantity: qty1)],
            ),
          );

          earlyTxId ??= tx.id;
          final sign = isStockIn ? 1 : -1;
          expectedStock[p1] = expectedStock[p1]! + sign * qty1;
          if (i.isEven) {
            expectedStock[p2] = expectedStock[p2]! + sign * qty2;
          }
        });

        // Di tengah batch: uji penolakan stok minus (harus atomik, tidak merusak stok) dan ubah harga modal.
        if (i == 29) {
          await expectLater(
            transactions.createTransaction(
              NewTransaction(
                type: TransactionType.stockOut,
                items: [NewTransactionItem(productId: productIds.first, quantity: 9999)],
              ),
            ),
            throwsA(isA<InsufficientStockException>()),
          );
          await products.update(
            productIds.first,
            const ProductInput(
              name: 'Kopi Susu',
              unit: 'pcs',
              costPrice: 11000, // naik dari 8000 -> transaksi lama HARUS tetap 8000!
              sellingPrice: 16000,
              skuBarcode: '8990001',
              category: 'Minuman',
            ),
          );
        }
      }

      // Cek audit log sebelum tutup DB (5 create + 1 update + 60 transaksi = 66 catatan).
      final auditBeforeRestart = await DriftAuditLogRepository(db, session).watchLogs(limit: 200).first;
      expect(auditBeforeRestart.length, 66);

      // Fase 2: Simulasi Restart HP / Kill App -> tutup SQLite lalu buka kembali file yang sama.
      await db.close();
      db = AppDatabase(NativeDatabase(dbFile));
      addTearDown(db.close);
      products = DriftProductRepository(db, session);
      transactions = DriftTransactionRepository(db, session);

      final allAfterRestart = await transactions.watchTransactions(limit: 200).first;
      expect(allAfterRestart.length, 60);
      for (final entry in expectedStock.entries) {
        final p = (await products.watchProduct(entry.key).first)!;
        expect(p.currentStock, entry.value, reason: 'Stok ${p.name} harus utuh setelah restart');
      }
      // Snapshot harga modal transaksi pertama tetap 8000 (bukan 11000).
      final earlyTx = (await transactions.watchTransaction(earlyTxId!).first)!;
      expect(earlyTx.items.first.unitCostSnapshot, 8000);

      // Fase 3: Simulasi jaringan putus-nyambung saat sinkronisasi.
      final engine = SyncEngine(
        db: db,
        remote: server,
        session: session,
        transactionBatchSize: 20, // 60 transaksi -> 3 batch push
        errorReporter: reporter,
      );

      // Percobaan 1: jaringan putus di awal.
      server.failWith = const NetworkException();
      final out1 = await engine.run();
      expect(out1.offline, isTrue);

      // Percobaan 2: pull halaman ke-2 gagal -> data push tetap aman, pull belum menyimpan kursor.
      server.failOnPullPage = 1;
      final out2 = await engine.run();
      expect(out2.offline, isTrue);

      // Percobaan 3: jaringan stabil penuh -> semua 5 produk & 60 transaksi SYNCED, 0 duplikasi.
      server.failOnPullPage = null;
      final out3 = await engine.run();
      expect(out3.ok, isTrue);

      // Jalankan sync ulang (idempotensi): jumlah transaksi di server tetap persis 60 dan stok cocok 100%.
      final out4 = await engine.run();
      expect(out4.ok, isTrue);

      final counts = await db.syncDao.countUnsynced(session.businessId);
      expect(counts.pending, 0);
      expect(counts.failed, 0);
      expect(server.transactions.length, 60);
      expect(server.products.length, 5);
      for (final entry in expectedStock.entries) {
        expect(server.stockOf(entry.key), entry.value, reason: 'Stok server harus 100% cocok dengan stok lokal');
        final local = (await products.watchProduct(entry.key).first)!;
        expect(local.currentStock, entry.value);
        // Kategori lokal tetap bertahan meski server simulasi belum mengembalikan category.
        expect(local.category, isNotNull);
      }
    },
  );
}
