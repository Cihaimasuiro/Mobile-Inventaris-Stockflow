import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/drift_sync_repository.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';

import 'fake_sync_server.dart';

/// HTTP 500 untuk batch yang berisi salah satu [poison], atau semua batch bila [rejectAll].
class _PoisonProductServer extends FakeSyncServer {
  final Set<String> poison = {};
  bool rejectAll = false;

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> items) async {
    if (rejectAll || items.any((p) => poison.contains(p.id))) {
      throw const NetworkException('Server error 500', true);
    }
    return super.pushProducts(items);
  }
}

/// Menolak produk [rejected] secara permanen (bukan HTTP 500), produk lain diterima.
class _RejectingProductServer extends FakeSyncServer {
  final Set<String> rejected = {};

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> items) async => [
    for (final p in items)
      if (rejected.contains(p.id))
        PushItemResult.failed(p.id, 'DUPLICATE_BARCODE')
      else
        ...await super.pushProducts([p]),
  ];
}

class _CountingEngine extends SyncEngine {
  _CountingEngine(TestDevice device, SyncRemote remote) : super(db: device.db, remote: remote, session: device.session);

  int runs = 0;

  @override
  Future<SyncOutcome> run() {
    runs++;
    return super.run();
  }
}

/// Menunggu sampai [condition] benar (jam nyata; pemicu memakai Timer).
Future<void> eventually(FutureOr<bool> Function() condition, {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Kondisi tidak terpenuhi dalam $timeout');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late FakeSyncServer server;
  late TestDevice d;

  setUp(() async {
    server = FakeSyncServer();
    d = await TestDevice.create(server);
    addTearDown(d.dispose);
  });

  test('start(): baris PENDING baru memicu sinkronisasi otomatis setelah debounce', () async {
    final repo = DriftSyncRepository(
      db: d.db,
      session: d.session,
      engine: d.engine,
      tickInterval: const Duration(minutes: 10),
      debounce: const Duration(milliseconds: 20),
    );
    addTearDown(repo.dispose);
    repo.start();

    final id = await d.newProduct();

    await eventually(() => server.products.containsKey(id));
  });

  test('koneksi kembali mengabaikan backoff dan langsung mencoba lagi', () async {
    final restored = StreamController<void>.broadcast();
    addTearDown(restored.close);
    final repo = DriftSyncRepository(
      db: d.db,
      session: d.session,
      engine: d.engine,
      tickInterval: const Duration(minutes: 10),
      debounce: const Duration(minutes: 10),
      connectivityRestored: restored.stream,
    );
    addTearDown(repo.dispose);
    final id = await d.newProduct();

    server.failWith = const NetworkException();
    repo.start();
    await eventually(() async => (await repo.watchSummary().first).isOffline);
    expect(server.products, isEmpty, reason: 'sedang offline dan menunggu backoff beberapa detik');

    restored.add(null);

    await eventually(() => server.products.containsKey(id));
    await eventually(() async => !(await repo.watchSummary().first).isOffline);
  });

  test('record yang selalu HTTP 500: tidak tampil offline dan data baru tidak menunggu backoff', () async {
    final poisonServer = _PoisonProductServer();
    final device = await TestDevice.create(poisonServer);
    addTearDown(device.dispose);
    final repo = DriftSyncRepository(
      db: device.db,
      session: device.session,
      engine: device.engine,
      tickInterval: const Duration(minutes: 10),
      debounce: const Duration(milliseconds: 20),
    );
    addTearDown(repo.dispose);
    poisonServer.poison.add(await device.newProduct(name: 'Rusak'));

    repo.start();
    // syncNow manual mengabaikan backoff; beberapa kegagalan membuat jeda otomatis >= 6 detik.
    for (var i = 0; i < 4; i++) {
      await repo.syncNow();
    }
    final summary = await repo.watchSummary().first;
    expect(summary.isOffline, isFalse);
    expect(summary.pendingCount, 1);

    final fresh = await device.newProduct(name: 'Baru');
    await eventually(() => poisonServer.products.containsKey(fresh), timeout: const Duration(seconds: 3));
  });

  test('summary menandai server yang menolak semua kiriman, lalu bersih setelah diterima', () async {
    final broken = _PoisonProductServer()..rejectAll = true;
    final device = await TestDevice.create(broken);
    addTearDown(device.dispose);
    final repo = DriftSyncRepository(db: device.db, session: device.session, engine: device.engine);
    addTearDown(repo.dispose);
    await device.newProduct(name: 'A');
    // Satu langganan yang sama sepanjang tes, seperti layar yang sedang terbuka.
    SyncSummary? shown;
    final sub = repo.watchSummary().listen((s) => shown = s);
    addTearDown(sub.cancel);
    await eventually(() => shown?.pendingCount == 1);
    expect(shown!.serverRejecting, isFalse, reason: 'belum pernah dicoba');

    await repo.syncNow();
    await eventually(() => shown!.serverRejecting && !shown!.isSyncing);

    broken.failWith = const NetworkException();
    broken.rejectAll = false;
    await repo.syncNow();
    await eventually(() => shown!.isOffline && !shown!.serverRejecting);

    broken.rejectAll = true;
    await repo.syncNow();
    await eventually(() => shown!.serverRejecting && !shown!.isOffline);

    broken.rejectAll = false;
    await repo.syncNow();
    await eventually(() => !shown!.serverRejecting && shown!.pendingCount == 0);
  });

  test('server menolak semua tulisan: data baru hanya sekali menembus backoff', () async {
    final broken = _PoisonProductServer()..rejectAll = true;
    final device = await TestDevice.create(broken);
    addTearDown(device.dispose);
    final engine = _CountingEngine(device, broken);
    final repo = DriftSyncRepository(
      db: device.db,
      session: device.session,
      engine: engine,
      tickInterval: const Duration(minutes: 10),
      debounce: const Duration(milliseconds: 20),
    );
    addTearDown(repo.dispose);
    await device.newProduct(name: 'A');

    repo.start();
    for (var i = 0; i < 4; i++) {
      await repo.syncNow();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100)); // pemicu awal habis
    final before = engine.runs;

    await device.newProduct(name: 'B');
    await eventually(() => engine.runs == before + 1);
    await eventually(() async => !(await repo.watchSummary().first).isSyncing);

    await device.newProduct(name: 'C');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(engine.runs, before + 1, reason: 'percobaan tadi tidak diterima, jadi backoff kini dipatuhi');
  });

  test('penjualan yang tertahan tidak membuat pull memicu sinkronisasi berulang', () async {
    final rejecting = _RejectingProductServer();
    final device = await TestDevice.create(rejecting);
    addTearDown(device.dispose);
    final engine = _CountingEngine(device, rejecting);
    final repo = DriftSyncRepository(
      db: device.db,
      session: device.session,
      engine: engine,
      tickInterval: const Duration(minutes: 10),
      debounce: const Duration(milliseconds: 20),
    );
    addTearDown(repo.dispose);
    // Produk sehat ini terus ikut di setiap pull selama jendela overlap.
    final healthy = await device.newProduct(name: 'Sehat');
    final rejected = await device.newProduct(name: 'Ditolak');
    rejecting.rejected.add(rejected);
    // Produknya tidak dikenal server, jadi penjualan ini tetap PENDING tanpa backoff.
    await device.move(rejected, TransactionType.stockOut, 1);

    repo.start();
    await eventually(() async {
      final summary = await repo.watchSummary().first;
      return rejecting.products.containsKey(healthy) && summary.failedCount == 1 && summary.pendingCount == 1;
    });
    await Future<void>.delayed(const Duration(milliseconds: 500)); // siklus susulan yang wajar habis
    final settled = engine.runs;
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(engine.runs, settled, reason: 'pull tanpa perubahan tidak boleh memicu siklus baru');
  });

  test('issue (mis. perlu login ulang) menghentikan pemicu otomatis', () async {
    final repo = DriftSyncRepository(
      db: d.db,
      session: d.session,
      engine: d.engine,
      tickInterval: const Duration(milliseconds: 30),
      debounce: const Duration(milliseconds: 10),
    );
    addTearDown(repo.dispose);
    await d.newProduct();
    server.failWith = const UnauthorizedException();

    repo.start();
    await eventually(() async => (await repo.watchSummary().first).issue != null);
    final pullsAtIssue = server.pullCalls;
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(server.pullCalls, pullsAtIssue, reason: 'ticker tidak boleh terus menembak saat butuh tindakan pengguna');
    expect(server.products, isEmpty);
  });
}
