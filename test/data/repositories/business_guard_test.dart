import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/repositories/drift_product_repository.dart';
import 'package:stokflow/data/repositories/drift_transaction_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';

import 'fake_sync_server.dart';

const _session = AuthSession(
  userId: 'user-a',
  userName: 'Budi',
  businessId: 'biz-a',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
);

ProductInput _input({String name = 'Kopi Susu'}) => ProductInput(name: name, unit: 'pcs', sellingPrice: 15000);

void main() {
  late AppDatabase db;
  late DriftProductRepository products;
  late DriftTransactionRepository transactions;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.businessDao.upsert(
      BusinessesCompanion.insert(
        id: _session.businessId,
        code: _session.businessCode,
        name: _session.businessName,
        status: BusinessStatus.active,
        updatedAt: DateTime.utc(2026, 11, 19, 3),
      ),
    );
    products = DriftProductRepository(db, _session);
    transactions = DriftTransactionRepository(db, _session);
  });

  tearDown(() => db.close());

  group('PRD Rule 5: bisnis INACTIVE/SUSPENDED ditolak pada semua mutasi', () {
    for (final status in [BusinessStatus.inactive, BusinessStatus.suspended]) {
      test('menolak create, update, archive, dan createTransaction saat status ${status.wire}', () async {
        final existing = await products.create(_input(), initialStock: 10);
        await db.businessDao.setStatus(_session.businessId, status);

        await expectLater(products.create(_input(name: 'Baru')), throwsA(isA<BusinessInactiveException>()));
        await expectLater(
          products.update(existing.id, _input(name: 'Diubah')),
          throwsA(isA<BusinessInactiveException>()),
        );
        await expectLater(products.archive(existing.id), throwsA(isA<BusinessInactiveException>()));
        await expectLater(
          transactions.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: existing.id, quantity: 2)],
            ),
          ),
          throwsA(isA<BusinessInactiveException>()),
        );

        // Pastikan data lokal tidak berubah sedikit pun.
        final reloaded = (await products.watchProduct(existing.id).first)!;
        expect(reloaded.name, 'Kopi Susu');
        expect(reloaded.status, ProductStatus.active);
        expect(reloaded.currentStock, 10);
      });
    }

    test('fail-closed jika baris bisnis tidak ada di cache lokal', () async {
      const ghost = AuthSession(
        userId: 'u-ghost',
        userName: 'Ghost',
        businessId: 'biz-missing',
        businessCode: 'GHS01',
        businessName: 'Tidak Ada',
      );
      final ghostProducts = DriftProductRepository(db, ghost);
      final ghostTrx = DriftTransactionRepository(db, ghost);

      await expectLater(ghostProducts.create(_input()), throwsA(isA<BusinessInactiveException>()));
      await expectLater(ghostProducts.update('p1', _input()), throwsA(isA<BusinessInactiveException>()));
      await expectLater(ghostProducts.archive('p1'), throwsA(isA<BusinessInactiveException>()));
      await expectLater(
        ghostTrx.createTransaction(
          const NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: 'p1', quantity: 1)],
          ),
        ),
        throwsA(isA<BusinessInactiveException>()),
      );
    });

    test('403 BusinessInactiveException saat sync menyimpan status INACTIVE dan bertahan setelah instance baru', () {
      return withFixedClock(() async {
        final server = FakeSyncServer();
        final device = await TestDevice.create(server);
        addTearDown(device.dispose);

        final p = await device.newProduct(stock: 5);
        server.failWith = const BusinessInactiveException();

        final outcome = await device.engine.run();
        expect(outcome.issue, SyncIssue.businessInactive);

        // Simulasi restart aplikasi dengan repository instance baru di atas DB yang sama.
        final freshProducts = DriftProductRepository(device.db, device.session);
        final freshTrx = DriftTransactionRepository(device.db, device.session);

        await expectLater(freshProducts.create(_input(name: 'Baru')), throwsA(isA<BusinessInactiveException>()));
        await expectLater(freshProducts.update(p, _input(name: 'Edit')), throwsA(isA<BusinessInactiveException>()));
        await expectLater(freshProducts.archive(p), throwsA(isA<BusinessInactiveException>()));
        await expectLater(
          freshTrx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: p, quantity: 1)],
            ),
          ),
          throwsA(isA<BusinessInactiveException>()),
        );
      });
    });
  });

  group('SQLite schema constraints & indeks', () {
    test('Products menolak current_stock, cost_price, dan selling_price negatif via CHECK constraint', () async {
      const now = '2026-11-19T03:00:00.000Z';
      Future<void> rawInsert(String id, {int stock = 0, int cost = 0, int sell = 0}) => db.customStatement(
        'INSERT INTO products '
        '(id, business_id, name, unit, cost_price, selling_price, current_stock, status, sync_status, created_at, updated_at) '
        "VALUES ('$id', 'biz-a', 'X', 'pcs', $cost, $sell, $stock, 'ACTIVE', 'PENDING', '$now', '$now')",
      );

      await expectLater(
        rawInsert('neg-stock', stock: -1),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('CHECK constraint failed'))),
      );
      await expectLater(
        rawInsert('neg-cost', cost: -1),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('CHECK constraint failed'))),
      );
      await expectLater(
        rawInsert('neg-sell', sell: -1),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('CHECK constraint failed'))),
      );
    });

    test('ix_items_trx adalah indeks komposit (business_id, transaction_id)', () async {
      final rows = await db.customSelect("PRAGMA index_info('ix_items_trx')").get();
      expect(rows.map((r) => r.read<String>('name')).toList(), ['business_id', 'transaction_id']);
    });

    test('TransactionDao.nextSequence memakai indeks ix_trx_number dan akurat untuk urutan > 6 digit', () async {
      final now = DateTime.utc(2026, 11, 19, 3);
      for (final num in ['TMJ01-2026-000009', 'TMJ01-2026-999999', 'TMJ01-2026-1000000', 'TMJ01-2027-000050']) {
        await db.transactionDao.insertHeader(
          StockTransactionsCompanion.insert(
            id: num,
            businessId: 'biz-a',
            transactionNumber: num,
            type: TransactionType.stockIn,
            createdBy: 'user-a',
            transactionAt: now,
            syncStatus: SyncStatus.synced,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }

      expect(await db.transactionDao.nextSequence('biz-a', 'TMJ01-2026-'), 1000001);
      expect(await db.transactionDao.nextSequence('biz-a', 'TMJ01-2027-'), 51);
      expect(await db.transactionDao.nextSequence('biz-a', 'TMJ01-2025-'), 1);

      final planRows = await db
          .customSelect(
            'EXPLAIN QUERY PLAN SELECT COALESCE(MAX(CAST(SUBSTR(transaction_number, 12) AS INTEGER)), 0) + 1 '
            "FROM stock_transactions WHERE business_id = 'biz-a' "
            "AND transaction_number >= 'TMJ01-2026-' AND transaction_number < 'TMJ01-2026.'",
          )
          .get();
      final details = planRows.map((r) => r.read<String>('detail')).join(' ');
      expect(details, contains('ix_trx_number'));
    });
  });
}
