import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/drift_sync_repository.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';

import 'fake_sync_server.dart';

class _BlockingPullServer extends FakeSyncServer {
  Completer<void>? pullStarted;
  Completer<void>? allowPullFinish;
  bool blockNextPull = false;

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    if (blockNextPull) {
      blockNextPull = false;
      pullStarted?.complete();
      await allowPullFinish?.future;
    }
    return super.pull(since: since, cursor: cursor);
  }
}

void main() {
  group('backoffDelay', () {
    test('2 dtk, 4, 8, ... dan dibatasi 5 menit', () {
      expect(backoffDelay(1), const Duration(seconds: 2));
      expect(backoffDelay(2), const Duration(seconds: 4));
      expect(backoffDelay(3), const Duration(seconds: 8));
      expect(backoffDelay(20), const Duration(minutes: 5));
    });

    test('jitter menggeser jeda secara proporsional; kegagalan 0 diperlakukan seperti 1', () {
      expect(backoffDelay(1, jitter: 0.5), const Duration(seconds: 3));
      expect(backoffDelay(2, jitter: -0.25), const Duration(seconds: 3));
      expect(backoffDelay(0), const Duration(seconds: 2));
    });
  });

  group('DriftSyncRepository', () {
    late FakeSyncServer server;
    late TestDevice d;
    late DriftSyncRepository repo;

    Future<void> setUpRepo() async {
      server = FakeSyncServer();
      d = await TestDevice.create(server);
      addTearDown(d.dispose);
      repo = DriftSyncRepository(db: d.db, session: d.session, engine: d.engine);
    }

    test('ringkasan: PENDING terlihat, initial pull belum selesai, lalu selesai setelah sync', () {
      return withFixedClock(() async {
        await setUpRepo();
        await d.newProduct();

        final before = await repo.watchSummary().first;
        expect(before.pendingCount, 1);
        expect(before.initialPullDone, isFalse);
        expect(before.hasUnsynced, isTrue);

        final done = expectLater(
          repo.watchSummary(),
          emitsThrough(predicate<SyncSummary>((s) => s.initialPullDone && s.pendingCount == 0 && !s.isSyncing)),
        );
        await repo.syncNow();
        await done;

        final after = await repo.watchSummary().first;
        expect(after.lastSyncedAt, isNotNull);
        expect(after.isOffline, isFalse);
      });
    });

    test('syncNow bersifat single-flight: panggilan bersamaan berbagi satu siklus', () {
      return withFixedClock(() async {
        await setUpRepo();
        await d.newProduct();

        final first = repo.syncNow();
        final second = repo.syncNow();
        await Future.wait([first, second]);

        expect(identical(first, second), isTrue);
        expect(server.pullCalls, 1);
      });
    });

    test('offline dan issue tercermin di ringkasan; pulih setelah sukses', () {
      return withFixedClock(() async {
        await setUpRepo();
        await d.newProduct();

        server.failWith = const NetworkException();
        await repo.syncNow();
        expect((await repo.watchSummary().first).isOffline, isTrue);

        await repo.syncNow();
        expect((await repo.watchSummary().first).isOffline, isFalse);

        server.failWith = const UnauthorizedException();
        await repo.syncNow();
        expect((await repo.watchSummary().first).issue, SyncIssue.authRequired);
      });
    });

    test('retryFailed mengubah FAILED menjadi PENDING lalu mengirim ulang', () {
      return withFixedClock(() async {
        await setUpRepo();
        final p = await d.newProduct(stock: 5);
        await repo.syncNow();
        await d.move(p, TransactionType.stockOut, 3);
        server.setStock(p, 1);
        await repo.syncNow();
        expect((await repo.watchSummary().first).failedCount, 1);

        server.setStock(p, 10);
        await repo.retryFailed();

        final summary = await repo.watchSummary().first;
        expect(summary.failedCount, 0);
        expect(summary.pendingCount, 0);
        expect(server.stockOf(p), 7);
      });
    });

    test('dispose saat sync sedang berjalan dan panggilan setelah dispose tidak melempar StateError', () async {
      final blocking = _BlockingPullServer()
        ..blockNextPull = true
        ..pullStarted = Completer<void>()
        ..allowPullFinish = Completer<void>();
      final device = await TestDevice.create(blocking);
      addTearDown(device.dispose);
      final syncRepo = DriftSyncRepository(db: device.db, session: device.session, engine: device.engine);

      final inFlight = syncRepo.syncNow();
      await blocking.pullStarted!.future;

      final disposing = syncRepo.dispose();
      blocking.allowPullFinish!.complete();
      await Future.wait([inFlight, disposing]);

      // Panggilan lanjutan setelah dispose harus aman (no-op, tidak melempar StateError).
      await syncRepo.syncNow();
      await syncRepo.retryFailed();
      await syncRepo.dispose();
    });

    test('retryFailed saat siklus sedang berjalan langsung menjalankan satu pass lanjutan', () async {
      final blocking = _BlockingPullServer();
      final device = await TestDevice.create(blocking);
      addTearDown(device.dispose);
      final syncRepo = DriftSyncRepository(
        db: device.db,
        session: device.session,
        engine: device.engine,
        tickInterval: const Duration(minutes: 10),
      );
      addTearDown(syncRepo.dispose);

      // Buat 1 transaksi FAILED terlebih dulu.
      final p = await device.newProduct(stock: 5);
      await syncRepo.syncNow();
      final failedTx = await device.move(p, TransactionType.stockOut, 3);
      blocking.setStock(p, 1);
      await syncRepo.syncNow();
      expect(await device.trxStatus(failedTx), SyncStatus.failed);

      // Mulai siklus baru yang sedang tertahan di fase pull (sudah lewat push).
      blocking
        ..setStock(p, 10)
        ..blockNextPull = true
        ..pullStarted = Completer<void>()
        ..allowPullFinish = Completer<void>();
      final firstRun = syncRepo.syncNow();
      await blocking.pullStarted!.future;

      // retryFailed dipanggil saat siklus pertama masih di fase pull.
      final retryRun = syncRepo.retryFailed();
      blocking.allowPullFinish!.complete();
      await Future.wait([firstRun, retryRun]);

      expect(await device.trxStatus(failedTx), SyncStatus.synced);
      expect(blocking.stockOf(p), 7);
    });

    test('debounce mutasi baru saat siklus sedang berjalan langsung memicu pass lanjutan tanpa tunggu tick', () async {
      final blocking = _BlockingPullServer()
        ..blockNextPull = true
        ..pullStarted = Completer<void>()
        ..allowPullFinish = Completer<void>();
      final device = await TestDevice.create(blocking);
      addTearDown(device.dispose);
      final syncRepo = DriftSyncRepository(
        db: device.db,
        session: device.session,
        engine: device.engine,
        tickInterval: const Duration(minutes: 10),
        debounce: const Duration(milliseconds: 20),
      );
      addTearDown(syncRepo.dispose);

      syncRepo.start();
      await blocking.pullStarted!.future;

      // Produk baru dibuat saat siklus awal sedang berada di fase pull.
      final newProd = await device.newProduct(name: 'Baru Saat Pull');
      // Biarkan timer debounce (20ms) sempat menembak saat _running masih aktif.
      await Future<void>.delayed(const Duration(milliseconds: 60));

      blocking.allowPullFinish!.complete();

      // Harus segera terkirim oleh pass lanjutan, jauh sebelum tickInterval 10 menit.
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!blocking.products.containsKey(newProd)) {
        if (DateTime.now().isAfter(deadline)) {
          fail('Produk baru tidak terkirim oleh pass lanjutan setelah siklus yang sedang berjalan selesai');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(blocking.products[newProd]!.name, 'Baru Saat Pull');
    });

    test('error tak terduga di engine tidak menjatuhkan syncNow dan dapat pulih', () async {
      final device = await TestDevice.create(FakeSyncServer());
      addTearDown(device.dispose);
      var shouldThrow = true;
      final flakyRemote = _FlakyUnexpectedRemote(
        onPull: () {
          if (shouldThrow) {
            shouldThrow = false;
            throw StateError('boom with Bearer secret-token');
          }
        },
      );
      final engine = SyncEngine(db: device.db, remote: flakyRemote, session: device.session);
      final syncRepo = DriftSyncRepository(db: device.db, session: device.session, engine: engine);
      addTearDown(syncRepo.dispose);

      await syncRepo.syncNow();
      expect((await syncRepo.watchSummary().first).isSyncing, isFalse);

      await syncRepo.syncNow();
      expect((await syncRepo.watchSummary().first).initialPullDone, isTrue);
    });
  });
}

class _FlakyUnexpectedRemote implements SyncRemote {
  _FlakyUnexpectedRemote({required this.onPull});

  final void Function() onPull;

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) async => const [];

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) async => const [];

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    onPull();
    return PullPage(serverTime: DateTime.utc(2026, 11, 19, 3));
  }
}
