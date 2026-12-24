import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';

import 'fake_sync_server.dart';

/// HTTP 500 untuk permintaan push yang memuat salah satu id di [poison] (atau semua permintaan
/// bila [rejectAll]); pull tetap dilayani.
class _RejectingServer extends FakeSyncServer {
  final Set<String> poison = {};
  bool rejectAll = false;

  /// Bila diisi, menggantikan kode penolakan per item (server asli bisa mengirim kalimat).
  String? rejectionReason;

  /// Id dalam tiap permintaan push, termasuk yang ditolak.
  final List<List<String>> productRequests = [];
  final List<List<String>> transactionRequests = [];

  void _check(Iterable<String> ids) {
    if (rejectAll || ids.any(poison.contains)) throw const NetworkException('Server error 500', true);
  }

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> items) async {
    productRequests.add([for (final p in items) p.id]);
    _check(items.map((p) => p.id));
    return super.pushProducts(items);
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> items) async {
    transactionRequests.add([for (final t in items) t.id]);
    _check(items.map((t) => t.id));
    final results = await super.pushTransactions(items);
    final reason = rejectionReason;
    if (reason == null) return results;
    return [for (final r in results) r.isOk ? r : PushItemResult.failed(r.id, reason)];
  }
}

class _ScriptedRemote implements SyncRemote {
  _ScriptedRemote({this.onPushProducts, this.onPushTransactions, this.onPull});

  final Future<List<PushItemResult>> Function(List<ProductPush> products)? onPushProducts;
  final Future<List<PushItemResult>> Function(List<TransactionPush> transactions)? onPushTransactions;
  final Future<PullPage> Function(DateTime? since, String? cursor)? onPull;

  int pushTransactionsCalls = 0;

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) async {
    if (onPushProducts != null) return onPushProducts!(products);
    return [for (final p in products) PushItemResult.ok(p.id)];
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) async {
    pushTransactionsCalls++;
    if (onPushTransactions != null) return onPushTransactions!(transactions);
    return [for (final t in transactions) PushItemResult.ok(t.id, serverNumber: t.number)];
  }

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    if (onPull != null) return onPull!(since, cursor);
    return PullPage(serverTime: clock.now().toUtc());
  }
}

void main() {
  late FakeSyncServer server;
  late TestDevice d;

  Future<void> setUpDevice() async {
    server = FakeSyncServer();
    d = await TestDevice.create(server);
    addTearDown(d.dispose);
  }

  group('push', () {
    test('mengirim produk lalu transaksi; semua SYNCED dan stok server sama dengan stok lokal', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 10);
        final t = await d.move(p, TransactionType.stockOut, 3);

        final outcome = await d.engine.run();

        expect(outcome.ok, isTrue);
        expect(server.stockOf(p), 7);
        expect(await d.stock(p), 7);
        expect(await d.trxStatus(t), SyncStatus.synced);
        expect((await d.products.watchProduct(p).first)!.syncStatus, SyncStatus.synced);
        // Stok awal = stok lokal - efek transaksi yang belum sync (tidak terhitung dua kali).
        expect(server.pushedProducts.single.initialStock, 10);
      });
    });

    test('stok awal hanya dikirim untuk produk yang belum dikenal server', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 10);
        await d.engine.run();

        final current = (await d.products.watchProduct(p).first)!;
        await d.products.update(p, inputFrom(current, name: 'Kopi Baru'));
        await d.engine.run();

        expect(server.pushedProducts.last.initialStock, isNull);
        expect(server.products[p]!.name, 'Kopi Baru');
        expect(server.stockOf(p), 10);
      });
    });

    test('transaksi tidak dikirim jika produknya ditolak server', () {
      return withFixedClock(() async {
        await setUpDevice();
        server.addProduct(id: 'srv-p', name: 'Sudah ada', stock: 1, sku: '111');
        final p = await d.newProduct(barcode: '111');
        final t = await d.move(p, TransactionType.stockIn, 1);

        await d.engine.run();

        final row = (await d.db.productDao.getById('biz-a', p))!;
        expect(row.syncStatus, SyncStatus.failed);
        expect(row.syncErrorCode, 'DUPLICATE_BARCODE');
        expect(await d.trxStatus(t), SyncStatus.pending);
        expect(server.pushedTransactions, isEmpty);
      });
    });

    test('item ditolak menjadi FAILED, tidak dikirim ulang otomatis, dan sukses setelah retryFailed', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 5);
        await d.engine.run();
        final t = await d.move(p, TransactionType.stockOut, 3);
        server.setStock(p, 1);

        await d.engine.run();
        expect(await d.trxStatus(t), SyncStatus.failed);
        expect((await d.transactions.watchTransaction(t).first)!.syncErrorCode, 'INSUFFICIENT_STOCK');

        await d.engine.run();
        expect(server.pushedTransactions.length, 1, reason: 'FAILED tidak dikirim ulang otomatis');

        await d.db.syncQueueDao.retryFailed('biz-a');
        server.setStock(p, 10);
        await d.engine.run();
        expect(await d.trxStatus(t), SyncStatus.synced);
        expect(server.stockOf(p), 7);
      });
    });

    test('satu transaksi gagal tidak memblokir yang lain', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 5);
        await d.engine.run();
        final bad = await d.move(p, TransactionType.stockOut, 4);
        final good = await d.move(p, TransactionType.stockIn, 2);
        server.setStock(p, 2);

        await d.engine.run();

        expect(await d.trxStatus(bad), SyncStatus.failed);
        expect(await d.trxStatus(good), SyncStatus.synced);
      });
    });

    test('kirim ulang id yang sama tidak menggandakan di server (idempoten)', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 10);
        final t = await d.move(p, TransactionType.stockOut, 3);
        await d.engine.run();

        // Simulasi ack hilang: HP mengira transaksi belum terkirim.
        await d.db
            .update(d.db.stockTransactions)
            .write(const StockTransactionsCompanion(syncStatus: Value(SyncStatus.pending)));
        await d.engine.run();

        expect(server.transactions.length, 1);
        expect(server.stockOf(p), 7);
        expect(await d.trxStatus(t), SyncStatus.synced);
      });
    });

    test('server memberi nomor lain saat bentrok: nomor lokal diganti', () {
      return withFixedClock(() async {
        await setUpDevice();
        server
          ..addProduct(id: 'srv-p', name: 'Dari HP lain', stock: 0)
          ..addTransaction(id: 'other', number: 'TMJ01-2026-000001', productId: 'srv-p', qty: 5);
        final p = await d.newProduct(stock: 10);
        final t = await d.move(p, TransactionType.stockIn, 1);
        expect((await d.transactions.watchTransaction(t).first)!.number, 'TMJ01-2026-000001');

        await d.engine.run();

        expect((await d.transactions.watchTransaction(t).first)!.number, 'TMJ01-2026-000002');
        final numbers = (await d.transactions.watchTransactions().first).map((x) => x.number).toSet();
        expect(numbers, {'TMJ01-2026-000001', 'TMJ01-2026-000002'});
      });
    });

    test('edit produk saat push berlangsung tidak ikut dianggap SYNCED', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(stock: 1);
        final pushed = (await d.db.productDao.getById('biz-a', p))!;

        // Pengguna mengedit setelah baris dibaca engine (waktu berbeda).
        await withClock(Clock.fixed(DateTime.utc(2026, 11, 19, 4)), () async {
          final current = (await d.products.watchProduct(p).first)!;
          await d.products.update(p, inputFrom(current, name: 'Diedit'));
        });
        await d.db.syncQueueDao.markProductSynced(
          'biz-a',
          p,
          DateTime.utc(2026, 11, 19, 5),
          pushedUpdatedAt: pushed.updatedAt,
        );

        final row = (await d.db.productDao.getById('biz-a', p))!;
        expect(row.syncStatus, SyncStatus.pending, reason: 'perubahan baru belum terkirim');
        expect(row.lastSyncedAt, isNotNull, reason: 'server sudah mengenal produknya');
      });
    });
  });

  group('hasil siklus', () {
    test('jaringan putus: baris tetap PENDING, outcome offline, lalu sukses setelah pulih', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct();
        server.failWith = const NetworkException();

        final first = await d.engine.run();
        expect(first.offline, isTrue);
        expect((await d.products.watchProduct(p).first)!.syncStatus, SyncStatus.pending);
        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), isNull);

        expect((await d.engine.run()).ok, isTrue);
        expect((await d.products.watchProduct(p).first)!.syncStatus, SyncStatus.synced);
      });
    });

    test('401 -> authRequired dan 403 -> businessInactive, data lokal tidak berubah', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct();

        server.failWith = const UnauthorizedException();
        expect((await d.engine.run()).issue, SyncIssue.authRequired);
        server.failWith = const BusinessInactiveException();
        expect((await d.engine.run()).issue, SyncIssue.businessInactive);

        expect((await d.products.watchProduct(p).first)!.syncStatus, SyncStatus.pending);
      });
    });
  });

  group('HTTP 500', () {
    late _RejectingServer remote;

    Future<void> setUpRejecting() async {
      remote = _RejectingServer();
      d = await TestDevice.create(remote);
      addTearDown(d.dispose);
    }

    /// Batch kecil supaya batas batch terjangkau tanpa ratusan baris.
    SyncEngine smallBatchEngine({int maxConsecutiveServerErrors = 3}) => SyncEngine(
      db: d.db,
      remote: remote,
      session: d.session,
      productBatchSize: 2,
      transactionBatchSize: 2,
      maxConsecutiveServerErrors: maxConsecutiveServerErrors,
    );

    test('STOCK_IN yang dijawab 500: STOCK_OUT produknya tetap PENDING, lalu keduanya terkirim', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final p = await d.newProduct(stock: 0);
        await d.engine.run();
        final restock = await d.move(p, TransactionType.stockIn, 10);
        final sale = await d.move(p, TransactionType.stockOut, 3);
        remote.poison.add(restock);

        await d.engine.run();

        expect(await d.trxStatus(restock), SyncStatus.pending);
        expect(await d.trxStatus(sale), SyncStatus.pending);

        remote.poison.clear();
        expect((await d.engine.run()).ok, isTrue);
        expect(await d.trxStatus(sale), SyncStatus.synced);
        expect(remote.stockOf(p), 7);
        expect(await d.stock(p), 7);
      });
    });

    test('penjualan yang menunggu tidak memenuhi antrean dan tetap PENDING setelah stok masuknya dikarantina', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final a = await d.newProduct(name: 'A', stock: 0);
        final b = await d.newProduct(name: 'B', stock: 10);
        await d.engine.run();
        final restock = await d.move(a, TransactionType.stockIn, 10);
        final sale = await d.move(a, TransactionType.stockOut, 1);
        final mixedSale = (await d.transactions.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            items: [
              NewTransactionItem(productId: b, quantity: 1),
              NewTransactionItem(productId: a, quantity: 1),
            ],
          ),
        )).id;
        remote.poison.add(restock);
        final engine = smallBatchEngine();

        // Tiap siklus satu penjualan produk lain: satu hitungan untuk stok masuk yang rusak.
        for (var cycle = 1; cycle <= 3; cycle++) {
          final other = await d.move(b, TransactionType.stockOut, 1);
          await engine.run();
          expect(await d.trxStatus(other), SyncStatus.synced, reason: 'siklus $cycle');
          expect(await d.trxStatus(sale), SyncStatus.pending, reason: 'siklus $cycle');
          expect(await d.trxStatus(mixedSale), SyncStatus.pending, reason: 'siklus $cycle');
        }
        expect(await d.trxStatus(restock), SyncStatus.failed);

        await engine.run();
        expect(await d.trxStatus(sale), SyncStatus.pending);
        expect(await d.trxStatus(mixedSale), SyncStatus.pending);

        // "Coba lagi" setelah server pulih: semuanya terkirim menurut urutan aslinya.
        remote.poison.clear();
        await d.db.syncQueueDao.retryFailed('biz-a');
        await engine.run();
        for (final id in [restock, sale, mixedSale]) {
          expect(await d.trxStatus(id), SyncStatus.synced);
        }
        expect(remote.stockOf(a), 8);
      });
    });

    test('penjualan yang tercukupi stok server tetap dikirim dan membuktikan stok masuk yang rusak', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final p = await d.newProduct(stock: 100);
        await d.engine.run();
        final restock = await d.move(p, TransactionType.stockIn, 10);
        remote.poison.add(restock);
        final engine = smallBatchEngine();

        for (var cycle = 1; cycle <= 3; cycle++) {
          final sale = await d.move(p, TransactionType.stockOut, 1);
          await engine.run();
          expect(await d.trxStatus(sale), SyncStatus.synced, reason: 'siklus $cycle');
        }
        expect(await d.trxStatus(restock), SyncStatus.failed);
      });
    });

    test('STOCK_IN yang belum layak kirim karena produk lain dijawab 500 membuat penjualan tetap PENDING', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final a = await d.newProduct(name: 'A', stock: 0);
        await d.engine.run();
        final b = await d.newProduct(name: 'B', stock: 0);
        remote.poison.add(b);
        final restock = (await d.transactions.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [
              NewTransactionItem(productId: a, quantity: 10),
              NewTransactionItem(productId: b, quantity: 5),
            ],
          ),
        )).id;
        final sale = await d.move(a, TransactionType.stockOut, 3);

        await d.engine.run();

        expect(await d.trxStatus(restock), SyncStatus.pending);
        expect(await d.trxStatus(sale), SyncStatus.pending);

        remote.poison.clear();
        await d.engine.run();
        expect(await d.trxStatus(sale), SyncStatus.synced);
        expect(remote.stockOf(a), 7);
      });
    });

    test('penolakan stok berupa kalimat dari server juga belum final', () {
      return withFixedClock(() async {
        await setUpRejecting();
        remote.rejectionReason = 'Stok tidak mencukupi';
        final p = await d.newProduct(stock: 0);
        await d.engine.run();
        final restock = await d.move(p, TransactionType.stockIn, 10);
        final sale = await d.move(p, TransactionType.stockOut, 3);
        remote.poison.add(restock);

        await d.engine.run();

        expect(await d.trxStatus(sale), SyncStatus.pending);
      });
    });

    test('penolakan tetap final bila tidak ada STOCK_IN lebih dulu yang masih ditunggu', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final other = await d.newProduct(name: 'Lain', stock: 0);
        final a = await d.newProduct(name: 'A', stock: 10);
        final b = await d.newProduct(name: 'B', stock: 10);
        final c = await d.newProduct(name: 'C', stock: 0);
        final e = await d.newProduct(name: 'E', stock: 10);
        await d.engine.run();
        remote
          ..setStock(a, 1) // terjual dari perangkat lain
          ..setStock(b, 1)
          ..setStock(e, 1)
          ..products.remove(c);
        final otherRestock = await d.move(other, TransactionType.stockIn, 5);
        final saleA = await d.move(a, TransactionType.stockOut, 3);
        final rejectedRestock = await d.move(b, TransactionType.stockIn, 5);
        await d.db.syncQueueDao.markTransactionFailed('biz-a', rejectedRestock, 'VALIDATION_ERROR');
        final saleB = await d.move(b, TransactionType.stockOut, 3);
        final stuckRestockC = await d.move(c, TransactionType.stockIn, 1);
        final restockC = await d.move(c, TransactionType.stockIn, 5);
        final restockE = await d.move(e, TransactionType.stockIn, 1);
        final saleE = await d.move(e, TransactionType.stockOut, 3);
        remote.poison.addAll([otherRestock, stuckRestockC, restockE]);

        await d.engine.run();

        expect(await d.trxStatus(saleA), SyncStatus.failed, reason: 'stok masuk tertunda itu produk lain');
        expect(await d.trxStatus(saleB), SyncStatus.failed, reason: 'stok masuknya sudah ditolak permanen');
        expect(await d.trxStatus(restockC), SyncStatus.failed, reason: 'hanya penjualan yang boleh menunggu');
        expect(await d.trxStatus(saleE), SyncStatus.pending);

        // Setelah stok masuknya diterima dan stok tetap kurang, penolakannya final.
        remote.poison.clear();
        await d.engine.run();
        expect(await d.trxStatus(saleE), SyncStatus.failed);
      });
    });

    test('satu batch transaksi penuh dijawab 500: item berikutnya tetap dicoba dan menjadi bukti', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final p = await d.newProduct(stock: 10);
        await d.engine.run();
        final bad = [await d.move(p, TransactionType.stockOut, 1), await d.move(p, TransactionType.stockOut, 1)];
        final good = await d.move(p, TransactionType.stockOut, 1);
        remote.poison.addAll(bad);

        await smallBatchEngine(maxConsecutiveServerErrors: 1).run();

        expect(await d.trxStatus(good), SyncStatus.synced);
        for (final id in bad) {
          expect(await d.trxStatus(id), SyncStatus.failed);
        }
      });
    });

    test('satu batch produk penuh dijawab 500 tidak menahan produk di belakangnya', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final bad = [await d.newProduct(name: 'Rusak 1'), await d.newProduct(name: 'Rusak 2')];
        final good = await d.newProduct(name: 'Sehat');
        remote.poison.addAll(bad);

        await smallBatchEngine(maxConsecutiveServerErrors: 1).run();

        expect(remote.products.keys, [good]);
        for (final id in bad) {
          expect((await d.products.watchProduct(id).first)!.syncStatus, SyncStatus.failed);
        }
      });
    });

    test('semua tulisan ditolak: per siklus hanya satu batch dan satu percobaan, semua tetap PENDING', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final p = await d.newProduct(stock: 10);
        await d.engine.run();
        final sales = [for (var i = 0; i < 6; i++) await d.move(p, TransactionType.stockOut, 1)];
        remote
          ..rejectAll = true
          ..transactionRequests.clear();

        final outcome = await smallBatchEngine(maxConsecutiveServerErrors: 1).run();

        expect(outcome.retryLater, isTrue);
        // Batch pertama, dua kiriman satuan, lalu satu percobaan: bukan seluruh antrean.
        expect(remote.transactionRequests.map((r) => r.length), [2, 1, 1, 1]);
        for (final id in sales) {
          expect(await d.trxStatus(id), SyncStatus.pending);
        }
      });
    });

    test('semua tulisan produk ditolak: per siklus hanya satu batch dan satu percobaan', () {
      return withFixedClock(() async {
        await setUpRejecting();
        for (var i = 0; i < 6; i++) {
          await d.newProduct(name: 'Produk $i');
        }
        remote.rejectAll = true;

        await smallBatchEngine(maxConsecutiveServerErrors: 1).run();

        expect(remote.productRequests.map((r) => r.length), [2, 1, 1, 1]);
      });
    });

    test('produk yang dijawab 500 tidak membuat fase transaksi berhenti lebih awal', () {
      return withFixedClock(() async {
        await setUpRejecting();
        final a = await d.newProduct(name: 'A', stock: 0);
        final c = await d.newProduct(name: 'C', stock: 10);
        await d.engine.run();
        final badProduct = await d.newProduct(name: 'Rusak');
        final restock = await d.move(a, TransactionType.stockIn, 10);
        await d.move(a, TransactionType.stockOut, 1);
        final badSale = await d.move(c, TransactionType.stockOut, 1);
        final good = await d.move(c, TransactionType.stockOut, 1);
        remote.poison.addAll([badProduct, restock, badSale]);

        await smallBatchEngine().run();

        expect(await d.trxStatus(good), SyncStatus.synced);
      });
    });
  });

  group('pull', () {
    test('kursor hanya disimpan setelah semua halaman; halaman gagal tidak memajukan kursor', () {
      return withFixedClock(() async {
        await setUpDevice();
        server.pageSize = 1;
        for (final n in ['a', 'b', 'c']) {
          server.addProduct(id: n, name: n, stock: 1);
        }
        server.failOnPullPage = 1;

        final failed = await d.engine.run();
        expect(failed.offline, isTrue);
        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), isNull);

        server.failOnPullPage = null;
        expect((await d.engine.run()).ok, isTrue);
        expect((await d.products.watchProducts().first).length, 3);
        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), DateTime.utc(2026, 11, 19, 3));
      });
    });

    test('dua HP: perubahan satu HP sampai ke HP lain dan stok konsisten', () {
      return withFixedClock(() async {
        await setUpDevice();
        final a = d;
        final b = await TestDevice.create(server);
        addTearDown(b.dispose);

        final p = await a.newProduct(stock: 10);
        await a.move(p, TransactionType.stockOut, 3);
        await a.engine.run();

        await b.engine.run();
        expect(await b.stock(p), 7);
        expect((await b.transactions.watchTransactions().first).single.syncStatus, SyncStatus.synced);

        await b.move(p, TransactionType.stockOut, 2);
        await b.engine.run();
        expect(server.stockOf(p), 5);

        await a.engine.run();
        expect(await a.stock(p), 5);
      });
    });

    test('multi-page pull: transaksi di halaman 1 yang merujuk produk di halaman 2 tidak hilang', () {
      return withFixedClock(() async {
        await setUpDevice();
        final t = clock.now().toUtc();
        final remote = _ScriptedRemote(
          onPull: (since, cursor) async {
            if (cursor == null) {
              return PullPage(
                serverTime: t,
                hasMore: true,
                nextCursor: 'page-2',
                products: [
                  PulledProduct(
                    id: 'p1',
                    businessId: 'biz-a',
                    name: 'Produk 1',
                    unit: 'pcs',
                    costPrice: 100,
                    sellingPrice: 200,
                    currentStock: 5,
                    status: ProductStatus.active,
                    createdAt: t,
                    updatedAt: t,
                  ),
                ],
                transactions: [
                  PulledTransaction(
                    id: 'tx-for-p2',
                    businessId: 'biz-a',
                    number: 'TMJ01-2026-000001',
                    type: TransactionType.stockIn,
                    createdBy: 'srv',
                    transactionAt: t,
                    createdAt: t,
                    items: const [PulledItem(id: 'i1', productId: 'p2', quantity: 4, unitCostSnapshot: 300)],
                  ),
                ],
              );
            }
            return PullPage(
              serverTime: t,
              hasMore: false,
              products: [
                PulledProduct(
                  id: 'p2',
                  businessId: 'biz-a',
                  name: 'Produk 2',
                  unit: 'pcs',
                  costPrice: 300,
                  sellingPrice: 500,
                  currentStock: 14,
                  status: ProductStatus.active,
                  createdAt: t,
                  updatedAt: t,
                ),
              ],
            );
          },
        );
        final engine = SyncEngine(db: d.db, remote: remote, session: d.session);

        final outcome = await engine.run();

        expect(outcome.ok, isTrue);
        expect(await d.db.productDao.getById('biz-a', 'p1'), isNotNull);
        expect((await d.db.productDao.getById('biz-a', 'p2'))!.currentStock, 14);
        final pulledTx = await d.transactions.watchTransaction('tx-for-p2').first;
        expect(pulledTx, isNotNull, reason: 'transaksi halaman 1 yang merujuk produk halaman 2 tidak boleh dilewati');
        expect(pulledTx!.syncStatus, SyncStatus.synced);
        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), t);
      });
    });

    test('pull tidak menggandakan delta stok untuk transaksi PENDING yang sudah dikonfirmasi server', () {
      return withFixedClock(() async {
        await setUpDevice();
        final t = clock.now().toUtc();
        final p = await d.newProduct(stock: 10);
        await d.engine.run(); // server & local stock = 10

        // Lokal mencatat 2 transaksi keluar: tConfirmed (-3) sudah diterima server (ack hilang),
        // tLocalOnly (-2) belum diterima server. Stok lokal sekarang 5.
        final tConfirmed = await d.move(p, TransactionType.stockOut, 3);
        final tLocalOnly = await d.move(p, TransactionType.stockOut, 2);
        expect(await d.stock(p), 5);

        final remote = _ScriptedRemote(
          // Simulasi ack hilang untuk semua push transaksi pada siklus ini
          onPushTransactions: (_) async => const [],
          onPull: (since, cursor) async => PullPage(
            serverTime: t,
            products: [
              PulledProduct(
                id: p,
                businessId: 'biz-a',
                name: 'Kopi',
                unit: 'pcs',
                costPrice: 500,
                sellingPrice: 1000,
                currentStock: 7, // 10 - 3 (sudah mencakup tConfirmed)
                status: ProductStatus.active,
                createdAt: t,
                updatedAt: t,
              ),
            ],
            transactions: [
              PulledTransaction(
                id: tConfirmed,
                businessId: 'biz-a',
                number: 'TMJ01-2026-000001',
                type: TransactionType.stockOut,
                createdBy: 'user-a',
                transactionAt: t,
                createdAt: t,
                items: [PulledItem(id: 'i-srv', productId: p, quantity: 3, unitCostSnapshot: 500)],
              ),
            ],
          ),
        );
        final engine = SyncEngine(db: d.db, remote: remote, session: d.session);

        await engine.run();

        expect(await d.trxStatus(tConfirmed), SyncStatus.synced);
        expect(await d.trxStatus(tLocalOnly), SyncStatus.pending);
        // Harus 7 (server) + (-2) (hanya tLocalOnly yang masih PENDING) = 5, BUKAN 7 + (-5) = 2!
        expect(await d.stock(p), 5);
      });
    });

    test('kursor pull tidak maju jika maxPullPages tercapai saat hasMore masih true', () {
      return withFixedClock(() async {
        await setUpDevice();
        server.pageSize = 1;
        server
          ..addProduct(id: 'p1', name: 'A', stock: 1)
          ..addProduct(id: 'p2', name: 'B', stock: 1);

        final limited = SyncEngine(db: d.db, remote: server, session: d.session, maxPullPages: 1);
        final outcome = await limited.run();

        expect(outcome.ok, isTrue);
        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), isNull);
      });
    });

    test('kursor pull tidak maju jika ada transaksi yang dilewati (produk tak dikenal)', () {
      return withFixedClock(() async {
        await setUpDevice();
        final t = clock.now().toUtc();
        final remote = _ScriptedRemote(
          onPull: (since, cursor) async => PullPage(
            serverTime: t,
            transactions: [
              PulledTransaction(
                id: 'tx-orphan',
                businessId: 'biz-a',
                number: 'TMJ01-2026-000001',
                type: TransactionType.stockIn,
                createdBy: 'srv',
                transactionAt: t,
                createdAt: t,
                items: const [PulledItem(productId: 'missing-product', quantity: 1, unitCostSnapshot: 0)],
              ),
            ],
          ),
        );
        final engine = SyncEngine(db: d.db, remote: remote, session: d.session);

        await engine.run();

        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), isNull);
      });
    });

    test('penolakan push produk yang basi tidak menimpa edit baru pengguna menjadi FAILED', () {
      return withFixedClock(() async {
        await setUpDevice();
        final p = await d.newProduct(name: 'Awal', barcode: 'DUP-1', stock: 5);

        final remote = _ScriptedRemote(
          onPushProducts: (items) async {
            // Pengguna memperbaiki barcode saat request push masih in-flight (waktu lebih baru).
            await withClock(Clock.fixed(DateTime.utc(2026, 11, 19, 4)), () async {
              final current = (await d.products.watchProduct(p).first)!;
              await d.products.update(p, inputFrom(current, name: 'Diperbaiki'));
            });
            return [PushItemResult.failed(p, 'DUPLICATE_BARCODE')];
          },
        );
        final engine = SyncEngine(db: d.db, remote: remote, session: d.session);

        await engine.run();

        final row = (await d.db.productDao.getById('biz-a', p))!;
        expect(row.name, 'Diperbaiki');
        expect(row.syncStatus, SyncStatus.pending, reason: 'edit baru tidak boleh ditimpa menjadi FAILED');
        expect(row.syncErrorCode, isNull);
      });
    });

    test('403 businessInactive menyimpan status bisnis INACTIVE ke DB lokal', () {
      return withFixedClock(() async {
        await setUpDevice();
        await d.newProduct();
        server.failWith = const BusinessInactiveException();

        final outcome = await d.engine.run();

        expect(outcome.issue, SyncIssue.businessInactive);
        expect((await d.db.businessDao.getById('biz-a'))!.status, BusinessStatus.inactive);
        await expectLater(d.newProduct(name: 'Ditolak'), throwsA(isA<BusinessInactiveException>()));
      });
    });

    test('kursor pull tidak maju jika hasMore true tetapi nextCursor null', () {
      return withFixedClock(() async {
        await setUpDevice();
        final t = clock.now().toUtc();
        final remote = _ScriptedRemote(onPull: (since, cursor) async => PullPage(serverTime: t, hasMore: true));
        final engine = SyncEngine(db: d.db, remote: remote, session: d.session);

        await engine.run();

        expect(await d.db.syncQueueDao.lastPullServerTime('biz-a'), isNull);
      });
    });
  });
}
