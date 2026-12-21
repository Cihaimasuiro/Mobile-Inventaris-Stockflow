import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/enums.dart';

import 'fake_sync_server.dart';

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
