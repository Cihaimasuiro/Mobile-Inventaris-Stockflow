/// Suite contract test BERSAMA. Dijalankan terhadap fake (B) DAN implementasi Drift (A)
/// sehingga keduanya terbukti berperilaku sama. Lihat KONTRAK BERSAMA v1, bagian 9.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/repositories/product_repository.dart';
import 'package:stokflow/domain/repositories/transaction_repository.dart';

const sessionA = AuthSession(
  userId: 'user-a',
  userName: 'Budi',
  businessId: 'biz-a',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
);

const sessionB = AuthSession(
  userId: 'user-b',
  userName: 'Sari',
  businessId: 'biz-b',
  businessCode: 'XYZ99',
  businessName: 'Warung Sari',
);

/// Jembatan ke implementasi yang diuji. Bisnis dibuat otomatis (ACTIVE) saat pertama dipakai.
abstract class ContractHarness {
  ProductRepository products(AuthSession session);
  TransactionRepository transactions(AuthSession session);
  Future<void> setBusinessStatus(AuthSession session, BusinessStatus status);

  /// Tandai semua produk dan transaksi bisnis ini SYNCED (simulasi setelah push sukses).
  Future<void> markAllSynced(AuthSession session);
  Future<void> dispose();
}

typedef HarnessFactory = Future<ContractHarness> Function();

ProductInput _input({
  String name = 'Kopi Susu',
  String unit = 'pcs',
  int sell = 15000,
  int cost = 8500,
  String? barcode,
}) => ProductInput(name: name, unit: unit, sellingPrice: sell, costPrice: cost, skuBarcode: barcode);

Future<T> _at<T>(DateTime utc, Future<T> Function() body) => withClock(Clock.fixed(utc), body);

final DateTime _t0 = DateTime.utc(2026, 11, 19, 3);

void runRepositoryContract(String name, HarnessFactory create) {
  group('Repository contract: $name', () {
    late ContractHarness h;
    late ProductRepository products;
    late TransactionRepository trx;

    setUp(() async {
      h = await create();
      products = h.products(sessionA);
      trx = h.transactions(sessionA);
    });

    tearDown(() => h.dispose());

    Future<int> stockOf(String id, [ProductRepository? repo]) async =>
        (await (repo ?? products).watchProduct(id).first)!.currentStock;

    Future<String> newProduct({int stock = 10, String? barcode, int cost = 8500, String name = 'Kopi Susu'}) async =>
        (await products.create(
          _input(barcode: barcode, cost: cost, name: name),
          initialStock: stock,
        )).id;

    group('produk', () {
      test('create menyimpan PENDING dengan stok awal dan barcode ter-trim', () async {
        final p = await _at(_t0, () => products.create(_input(barcode: '  8992753123456 '), initialStock: 7));

        expect(p.id, isNotEmpty);
        expect(p.businessId, 'biz-a');
        expect(p.currentStock, 7);
        expect(p.skuBarcode, '8992753123456');
        expect(p.status, ProductStatus.active);
        expect(p.syncStatus, SyncStatus.pending);
        expect(p.createdAt.isUtc, isTrue);
        expect(await products.findByBarcode('8992753123456'), isNotNull);
      });

      test('create dengan input tidak valid melempar ValidationException', () async {
        await expectLater(
          products.create(_input(name: '  ')),
          throwsA(isA<ValidationException>().having((e) => e.fieldErrors.keys, 'keys', contains('name'))),
        );
        await expectLater(products.create(_input(), initialStock: -1), throwsA(isA<ValidationException>()));
      });

      test('barcode ACTIVE kembar ditolak, barcode produk ARCHIVED boleh dipakai ulang', () async {
        final id = await newProduct(barcode: '111');
        await expectLater(
          products.create(_input(name: 'Lain', barcode: '111')),
          throwsA(isA<DuplicateBarcodeException>()),
        );

        await products.archive(id);
        final reuse = await products.create(_input(name: 'Pengganti', barcode: '111'));
        expect(reuse.skuBarcode, '111');
      });

      test('update mengubah master, tidak pernah mengubah stok, dan menandai PENDING', () async {
        final id = await newProduct(stock: 10);
        await h.markAllSynced(sessionA);

        final updated = await products.update(id, _input(name: 'Kopi Baru', sell: 20000, cost: 9000));

        expect(updated.name, 'Kopi Baru');
        expect(updated.sellingPrice, 20000);
        expect(updated.currentStock, 10);
        expect(updated.syncStatus, SyncStatus.pending);
      });

      test('update produk tidak ada -> NotFoundException; barcode bentrok -> DuplicateBarcodeException', () async {
        await expectLater(products.update('tidak-ada', _input()), throwsA(isA<NotFoundException>()));

        await newProduct(barcode: 'AAA');
        final other = await newProduct(name: 'Lain', barcode: 'BBB');
        await expectLater(
          products.update(other, _input(name: 'Lain', barcode: 'AAA')),
          throwsA(isA<DuplicateBarcodeException>()),
        );
        // Barcode sendiri tidak dianggap bentrok.
        await products.update(other, _input(name: 'Lain', barcode: 'BBB'));
      });

      test('archive: hilang dari daftar aktif dan findByBarcode, tetap ada jika includeArchived', () async {
        final id = await newProduct(barcode: '222');
        await h.markAllSynced(sessionA);

        await products.archive(id);

        expect(await products.watchProducts().first, isEmpty);
        expect(await products.findByBarcode('222'), isNull);
        final all = await products.watchProducts(includeArchived: true).first;
        expect(all.single.status, ProductStatus.archived);
        expect(all.single.syncStatus, SyncStatus.pending);
        await expectLater(products.archive('tidak-ada'), throwsA(isA<NotFoundException>()));
      });

      test(
        'update produk ARCHIVED melempar ProductArchivedException; archive ulang bersifat idempoten no-op',
        () async {
          final id = await _at(_t0, () => newProduct(name: 'Lama', barcode: 'ARC-1'));
          await _at(_t0, () => products.archive(id));
          await h.markAllSynced(sessionA);

          final archivedBefore = (await products.watchProduct(id).first)!;
          expect(archivedBefore.syncStatus, SyncStatus.synced);

          await expectLater(products.update(id, _input(name: 'Baru')), throwsA(isA<ProductArchivedException>()));

          await _at(DateTime.utc(2026, 11, 20, 5), () => products.archive(id));
          final archivedAfter = (await products.watchProduct(id).first)!;
          expect(archivedAfter.syncStatus, SyncStatus.synced, reason: 'archive ulang tidak boleh membuat PENDING lagi');
          expect(
            archivedAfter.updatedAt,
            archivedBefore.updatedAt,
            reason: 'archive ulang tidak boleh mengubah updatedAt',
          );
        },
      );

      test('pencarian case-insensitive di nama dan barcode, urut nama A-Z', () async {
        await newProduct(name: 'Minyak Goreng', barcode: 'ABC123');
        await newProduct(name: 'kopi susu');
        await newProduct(name: 'Beras');

        expect((await products.watchProducts(query: 'MINYAK').first).map((p) => p.name), ['Minyak Goreng']);
        expect((await products.watchProducts(query: 'abc1').first).map((p) => p.name), ['Minyak Goreng']);
        expect((await products.watchProducts(query: 'zzz').first), isEmpty);
        expect((await products.watchProducts().first).map((p) => p.name), ['Beras', 'kopi susu', 'Minyak Goreng']);
      });

      test('pencarian memperlakukan karakter wildcard SQL LIKE (%, _, \\) secara literal', () async {
        await newProduct(name: 'Diskon 50% Kopi', barcode: 'SKU_01');
        await newProduct(name: 'Kopi 500ml', barcode: 'SKU901');
        await newProduct(name: r'Kabel A\B');
        await newProduct(name: 'Kabel AB');

        expect((await products.watchProducts(query: '50%').first).map((p) => p.name), ['Diskon 50% Kopi']);
        expect((await products.watchProducts(query: 'SKU_01').first).map((p) => p.name), ['Diskon 50% Kopi']);
        expect((await products.watchProducts(query: r'A\B').first).map((p) => p.name), [r'Kabel A\B']);
      });

      test('findByBarcode bersifat case-insensitive untuk SKU alfanumerik', () async {
        final id = await newProduct(name: 'Gula Aren', barcode: 'SKU-AbC-99');

        expect((await products.findByBarcode('sku-abc-99'))?.id, id);
        expect((await products.findByBarcode('SKU-ABC-99'))?.id, id);
        expect((await products.findByBarcode('  sKu-aBc-99  '))?.id, id);
      });

      test('stream watchProducts memancarkan data baru setelah tulis', () async {
        final seen = expectLater(products.watchProducts().map((l) => l.length), emitsThrough(1));
        await newProduct();
        await seen;
      });
    });

    group('createTransaction', () {
      test('STOCK_IN menambah stok dan STOCK_OUT mengurangi; transaksi PENDING dengan item lengkap', () async {
        final id = await newProduct(stock: 10, cost: 8500);

        final tIn = await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: id, quantity: 5)],
            notes: 'Restock',
          ),
        );
        expect(await stockOf(id), 15);
        expect(tIn.syncStatus, SyncStatus.pending);
        expect(tIn.notes, 'Restock');
        expect(tIn.createdBy, 'user-a');
        expect(tIn.items.single.productName, 'Kopi Susu');
        expect(tIn.items.single.unit, 'pcs');
        expect(tIn.items.single.unitCostSnapshot, 8500);

        await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: id, quantity: 4)],
          ),
        );
        expect(await stockOf(id), 11);
      });

      test('STOCK_OUT melebihi stok -> InsufficientStockException dan tidak ada yang berubah', () async {
        final id = await newProduct(stock: 3);

        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockOut,
              items: [NewTransactionItem(productId: id, quantity: 4)],
            ),
          ),
          throwsA(
            isA<InsufficientStockException>()
                .having((e) => e.available, 'available', 3)
                .having((e) => e.requested, 'requested', 4),
          ),
        );

        expect(await stockOf(id), 3);
        expect(await trx.watchTransactions().first, isEmpty);
      });

      test('multi-item bersifat all-or-nothing', () async {
        final a = await newProduct(stock: 10, name: 'A');
        final b = await newProduct(stock: 1, name: 'B');

        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockOut,
              items: [
                NewTransactionItem(productId: a, quantity: 2),
                NewTransactionItem(productId: b, quantity: 5),
              ],
            ),
          ),
          throwsA(isA<InsufficientStockException>()),
        );

        expect(await stockOf(a), 10);
        expect(await stockOf(b), 1);
        expect(await trx.watchTransactions().first, isEmpty);
      });

      test('produk kembar dalam satu transaksi digabung sebelum validasi stok', () async {
        final id = await newProduct(stock: 5);

        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockOut,
              items: [
                NewTransactionItem(productId: id, quantity: 3),
                NewTransactionItem(productId: id, quantity: 3),
              ],
            ),
          ),
          throwsA(isA<InsufficientStockException>()),
        );

        final ok = await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [
              NewTransactionItem(productId: id, quantity: 2),
              NewTransactionItem(productId: id, quantity: 3),
            ],
          ),
        );
        expect(ok.items.single.quantity, 5);
        expect(await stockOf(id), 0);
      });

      test('validasi: item kosong atau qty < 1; produk tidak ada; produk ARCHIVED', () async {
        await expectLater(
          trx.createTransaction(const NewTransaction(type: TransactionType.stockIn, items: [])),
          throwsA(isA<ValidationException>()),
        );

        final id = await newProduct();
        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 0)],
            ),
          ),
          throwsA(isA<ValidationException>()),
        );
        await expectLater(
          trx.createTransaction(
            const NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: 'tidak-ada', quantity: 1)],
            ),
          ),
          throwsA(isA<NotFoundException>()),
        );

        await products.archive(id);
        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
          throwsA(isA<ProductArchivedException>()),
        );
      });

      test('unitCostSnapshot tidak berubah walau harga modal master diubah', () async {
        final id = await newProduct(stock: 10, cost: 8500);
        final t = await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: id, quantity: 1)],
          ),
        );

        await products.update(id, _input(cost: 12000));

        final reloaded = (await trx.watchTransaction(t.id).first)!;
        expect(reloaded.items.single.unitCostSnapshot, 8500);
      });

      test('transaksi tidak mengubah sync_status produk', () async {
        final id = await newProduct(stock: 10);
        await h.markAllSynced(sessionA);

        await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: id, quantity: 2)],
          ),
        );

        final p = (await products.watchProduct(id).first)!;
        expect(p.syncStatus, SyncStatus.synced);
        expect(p.currentStock, 8);
      });

      test('bisnis INACTIVE/SUSPENDED tidak bisa create, update, archive produk maupun transaksi', () async {
        final id = await newProduct();
        await h.setBusinessStatus(sessionA, BusinessStatus.suspended);

        await expectLater(products.create(_input(name: 'Baru')), throwsA(isA<BusinessInactiveException>()));
        await expectLater(products.update(id, _input(name: 'Edit')), throwsA(isA<BusinessInactiveException>()));
        await expectLater(products.archive(id), throwsA(isA<BusinessInactiveException>()));
        await expectLater(
          trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
          throwsA(isA<BusinessInactiveException>()),
        );
      });
    });

    group('nomor transaksi', () {
      Future<String> numberOf(TransactionRepository repo, String productId, {TransactionType? type}) async {
        final t = await repo.createTransaction(
          NewTransaction(
            type: type ?? TransactionType.stockIn,
            items: [NewTransactionItem(productId: productId, quantity: 1)],
          ),
        );
        return t.number;
      }

      test('berurutan, zero-pad 6 digit, format [KODE]-[TAHUN]-[URUT6]', () async {
        final id = await newProduct();

        final n1 = await _at(_t0, () => numberOf(trx, id));
        final n2 = await _at(_t0, () => numberOf(trx, id));

        expect(n1, 'TMJ01-2026-000001');
        expect(n2, 'TMJ01-2026-000002');
        expect(RegExp(r'^[A-Z0-9]{2,10}-\d{4}-\d{6}$').hasMatch(n2), isTrue);
      });

      test('ganti tahun mereset urutan', () async {
        final id = await newProduct();

        await _at(DateTime.utc(2026, 6, 1, 3), () => numberOf(trx, id));
        final next = await _at(DateTime.utc(2027, 6, 1, 3), () => numberOf(trx, id));

        expect(next, 'TMJ01-2027-000001');
      });

      test('tiap bisnis punya urutan sendiri', () async {
        final idA = await newProduct();
        final productsB = h.products(sessionB);
        final idB = (await productsB.create(_input(name: 'Barang B'), initialStock: 5)).id;

        await _at(_t0, () => numberOf(trx, idA));
        final nB = await _at(_t0, () => numberOf(h.transactions(sessionB), idB));

        expect(nB, 'XYZ99-2026-000001');
      });

      test('watchNextTransactionNumber memancarkan pratinjau nomor berikutnya secara reaktif & terisolasi', () async {
        final idA = await newProduct();
        final productsB = h.products(sessionB);
        final idB = (await productsB.create(_input(name: 'Barang B'), initialStock: 5)).id;

        await _at(_t0, () async {
          expect(await trx.watchNextTransactionNumber().first, 'TMJ01-2026-000001');

          final nextSeen = expectLater(
            trx.watchNextTransactionNumber(),
            emitsInOrder(['TMJ01-2026-000001', 'TMJ01-2026-000002']),
          );
          await numberOf(trx, idA);
          await nextSeen;

          // Transaksi bisnis lain tidak memengaruhi urutan bisnis A.
          await numberOf(h.transactions(sessionB), idB);
          expect(await trx.watchNextTransactionNumber().first, 'TMJ01-2026-000002');
          expect(await h.transactions(sessionB).watchNextTransactionNumber().first, 'XYZ99-2026-000002');
        });

        // Tahun baru langsung memancarkan urutan 000001 untuk tahun tersebut.
        await _at(DateTime.utc(2027, 6, 1, 3), () async {
          expect(await trx.watchNextTransactionNumber().first, 'TMJ01-2027-000001');
        });
      });
    });

    group('riwayat dan isolasi', () {
      test('urut terbaru dulu, filter jenis, dan limit', () async {
        final id = await newProduct(stock: 100);
        await _at(
          DateTime.utc(2026, 11, 1, 3),
          () => trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
        );
        await _at(
          DateTime.utc(2026, 11, 3, 3),
          () => trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockOut,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
        );
        await _at(
          DateTime.utc(2026, 11, 2, 3),
          () => trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
        );

        final all = await trx.watchTransactions().first;
        expect(all.map((t) => t.transactionAt.day), [3, 2, 1]);

        final onlyOut = await trx.watchTransactions(type: TransactionType.stockOut).first;
        expect(onlyOut.single.type, TransactionType.stockOut);

        expect((await trx.watchTransactions(limit: 2).first).length, 2);
      });

      test('unarchive mengaktifkan produk ARCHIVED ke ACTIVE (PENDING) dan menolak konflik barcode aktif', () async {
        final id = await newProduct(barcode: '777', name: 'Gula Pasir');
        await products.archive(id);
        await h.markAllSynced(sessionA);

        final restored = await products.unarchive(id);
        expect(restored.status, ProductStatus.active);
        expect(restored.syncStatus, SyncStatus.pending);
        expect((await products.watchProducts().first).any((p) => p.id == id), isTrue);

        // Jika barcode dipakai produk aktif lain saat diarsipkan, unarchive ditolak.
        await products.archive(id);
        await newProduct(barcode: '777', name: 'Gula Baru');
        await expectLater(products.unarchive(id), throwsA(isA<DuplicateBarcodeException>()));
      });

      test('watchTransactions mendukung pencarian lokal (nomor/produk/catatan) dan filter rentang tanggal', () async {
        final kopiId = await newProduct(stock: 20, barcode: '899111', name: 'Kopi Tubruk');
        final tehId = await newProduct(stock: 20, barcode: '899222', name: 'Teh Melati');

        final day1 = DateTime(2026, 11, 10, 9).toUtc();
        final day2 = DateTime(2026, 11, 15, 14).toUtc();

        final tx1 = await _at(
          day1,
          () => trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              notes: 'Restock pagi',
              transactionAt: day1,
              items: [NewTransactionItem(productId: kopiId, quantity: 5)],
            ),
          ),
        );
        final tx2 = await _at(
          day2,
          () => trx.createTransaction(
            NewTransaction(
              type: TransactionType.stockOut,
              notes: 'Order warung',
              transactionAt: day2,
              items: [NewTransactionItem(productId: tehId, quantity: 3)],
            ),
          ),
        );

        expect((await trx.watchTransactions(query: 'kopi').first).map((t) => t.id), [tx1.id]);
        expect((await trx.watchTransactions(query: '899222').first).map((t) => t.id), [tx2.id]);
        expect((await trx.watchTransactions(query: 'order warung').first).map((t) => t.id), [tx2.id]);
        expect((await trx.watchTransactions(query: tx1.number.toLowerCase()).first).map((t) => t.id), [tx1.id]);

        expect(
          (await trx.watchTransactions(startDate: DateTime(2026, 11, 10), endDate: DateTime(2026, 11, 12)).first).map(
            (t) => t.id,
          ),
          [tx1.id],
        );
        expect((await trx.watchTransactions(startDate: DateTime(2026, 11, 15)).first).map((t) => t.id), [tx2.id]);
      });

      test('data bisnis A tidak terlihat dari bisnis B', () async {
        final id = await newProduct(stock: 5, barcode: '999');
        await trx.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: id, quantity: 1)],
          ),
        );

        final productsB = h.products(sessionB);
        final trxB = h.transactions(sessionB);

        expect(await productsB.watchProducts().first, isEmpty);
        expect(await productsB.findByBarcode('999'), isNull);
        expect(await productsB.watchProduct(id).first, isNull);
        expect(await trxB.watchTransactions().first, isEmpty);
        await expectLater(
          trxB.createTransaction(
            NewTransaction(
              type: TransactionType.stockIn,
              items: [NewTransactionItem(productId: id, quantity: 1)],
            ),
          ),
          throwsA(isA<NotFoundException>()),
        );
        // Barcode yang sama boleh dipakai di bisnis lain.
        await productsB.create(_input(name: 'Barang B', barcode: '999'));
      });

      test('kategori produk & filter status stok bekerja identik di Drift dan InMemory', () async {
        await products.create(
          const ProductInput(name: 'Air Mineral', unit: 'pcs', sellingPrice: 4000, category: '  Minuman  '),
          initialStock: 12,
        );
        await products.create(
          const ProductInput(name: 'Teh Habis', unit: 'pcs', sellingPrice: 5000, category: 'Minuman'),
          initialStock: 0,
        );
        await products.create(
          const ProductInput(name: 'Beras 5kg', unit: 'pack', sellingPrice: 70000, category: 'Sembako'),
          initialStock: 5,
        );

        expect(await products.watchCategories().first, ['Minuman', 'Sembako']);
        expect((await products.watchProducts(category: 'minuman').first).map((p) => p.name), [
          'Air Mineral',
          'Teh Habis',
        ]);
        expect((await products.watchProducts(stockFilter: ProductStockFilter.inStock).first).map((p) => p.name), [
          'Air Mineral',
          'Beras 5kg',
        ]);
        expect((await products.watchProducts(stockFilter: ProductStockFilter.outOfStock).first).map((p) => p.name), [
          'Teh Habis',
        ]);
        expect(
          (await products.watchProducts(category: 'Minuman', stockFilter: ProductStockFilter.inStock).first).map(
            (p) => p.name,
          ),
          ['Air Mineral'],
        );
      });

      test('RBAC: peran STAFF ditolak mengelola master produk namun boleh mencatat transaksi stok', () async {
        final prodId = await newProduct(stock: 10, barcode: 'STF-1');
        const staffSession = AuthSession(
          userId: 'staff-a',
          userName: 'Rina Staf',
          businessId: 'biz-a',
          businessCode: 'TMJ01',
          businessName: 'Toko Maju Jaya',
          role: UserRole.staff,
        );
        final staffProducts = h.products(staffSession);
        final staffTrx = h.transactions(staffSession);

        // STAFF tidak boleh create, update, archive, maupun unarchive produk.
        await expectLater(staffProducts.create(_input(name: 'Ilegal')), throwsA(isA<ForbiddenException>()));
        await expectLater(
          staffProducts.update(prodId, _input(name: 'Edit Ilegal')),
          throwsA(isA<ForbiddenException>()),
        );
        await expectLater(staffProducts.archive(prodId), throwsA(isA<ForbiddenException>()));
        await expectLater(staffProducts.unarchive(prodId), throwsA(isA<ForbiddenException>()));

        // STAFF tetap boleh membaca katalog, scan barcode, dan mencatat transaksi stok.
        expect((await staffProducts.findByBarcode('STF-1'))?.id, prodId);
        final tx = await staffTrx.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [NewTransactionItem(productId: prodId, quantity: 3)],
          ),
        );
        expect(tx.createdBy, 'staff-a');
        expect(await stockOf(prodId), 7);
      });
    });
  });
}
