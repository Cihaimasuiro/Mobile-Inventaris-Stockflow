import 'package:clock/clock.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/observability/error_reporter.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/datasources/local/daos/transaction_dao.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';

/// Hasil satu siklus. `offline` = jaringan gagal (baris tetap PENDING, coba lagi dengan backoff);
/// `retryLater` = pull dijawab, tetapi tidak ada unggahan yang diterima karena HTTP 500 (bukan
/// offline; coba lagi dengan backoff); `issue` = butuh tindakan pengguna (login ulang / bisnis nonaktif).
class SyncOutcome {
  const SyncOutcome({this.issue, this.offline = false, this.retryLater = false});

  final SyncIssue? issue;
  final bool offline;
  final bool retryLater;

  bool get ok => issue == null && !offline && !retryLater;
}

/// Satu siklus sinkronisasi untuk satu bisnis: push produk, push transaksi, lalu pull.
/// Aturan: KONTRAK BERSAMA v1, bagian 7.
///
/// - Produk dikirim dulu; transaksi hanya jika semua produknya sudah dikenal server.
/// - Penolakan STOCK_OUT belum final selama STOCK_IN yang lebih dulu belum diterima server: tetap PENDING.
/// - Penolakan server menjadi FAILED (tidak dikirim ulang otomatis); jaringan putus membiarkan PENDING.
/// - Kursor pull disimpan hanya setelah SEMUA halaman berhasil diproses.
class SyncEngine {
  SyncEngine({
    required this._db,
    required this._remote,
    required this._session,
    this.productBatchSize = 100,
    this.transactionBatchSize = 50,
    this.pullOverlap = const Duration(seconds: 60),
    this.maxPullPages = 1000,
    this.maxConsecutiveServerErrors = 3,
    this._ids = const UuidV4Generator(),
    this._errorReporter,
  });

  final AppDatabase _db;
  final SyncRemote _remote;
  final AuthSession _session;
  final IdGenerator _ids;
  final ErrorReporter? _errorReporter;
  final int productBatchSize;
  final int transactionBatchSize;
  final Duration pullOverlap;
  final int maxPullPages;

  /// Jumlah hitungan HTTP 500 sebelum item dikarantina ke `FAILED` (`SERVER_ERROR`). Satu hitungan =
  /// satu siklus yang membuktikan itemnya bermasalah (lihat [_settleServerErrors]).
  final int maxConsecutiveServerErrors;
  final Map<String, int> _serverErrorCounts = {};

  String get _businessId => _session.businessId;

  Future<SyncOutcome> run() async {
    try {
      final cycle = _PushCycle();
      await _pushProducts(cycle);
      await _pushTransactions(cycle);
      final stuck = await _settleServerErrors(cycle);
      await _pullAll();
      return SyncOutcome(retryLater: stuck && !cycle.accepted);
    } on UnauthorizedException catch (e, st) {
      _errorReporter?.record(source: ErrorSource.sync, error: e, stackTrace: st, context: 'sync_auth_required');
      return const SyncOutcome(issue: SyncIssue.authRequired);
    } on BusinessInactiveException catch (e, st) {
      _errorReporter?.record(source: ErrorSource.sync, error: e, stackTrace: st, context: 'sync_business_inactive');
      await _db.businessDao.setStatus(_businessId, BusinessStatus.inactive);
      return const SyncOutcome(issue: SyncIssue.businessInactive);
    } on NetworkException {
      return const SyncOutcome(offline: true);
    } on Object catch (e, st) {
      _errorReporter?.record(source: ErrorSource.sync, error: e, stackTrace: st, context: 'sync_unexpected');
      rethrow;
    }
  }

  Future<void> _pushProducts(_PushCycle cycle) async {
    final queue = _db.syncQueueDao;
    final attempted = <String>{};
    var probing = false;
    while (true) {
      // Baca pendingProducts dan hitung pendingDelta dalam satu transaksi DB atomik agar
      // transaksi stok lokal yang terjadi bersamaan tidak mengkorupsi initialStock.
      final batch = await _db.transaction(() async {
        // Jendela diperlebar sebanyak yang sudah dicoba: yang ditolak tetap PENDING.
        final rows = (await queue.pendingProducts(
          _businessId,
          limit: attempted.length + productBatchSize,
        )).where((r) => !attempted.contains(r.id)).take(probing ? 1 : productBatchSize).toList();
        final items = <(ProductRow, ProductPush)>[];
        for (final r in rows) {
          final initialStock = r.lastSyncedAt == null
              ? r.currentStock - await _db.syncDao.pendingDelta(_businessId, r.id)
              : null;
          items.add((
            r,
            ProductPush(
              id: r.id,
              skuBarcode: r.skuBarcode,
              name: r.name,
              category: r.category,
              unit: r.unit,
              costPrice: r.costPrice,
              sellingPrice: r.sellingPrice,
              status: r.status,
              createdAt: r.createdAt.toUtc(),
              updatedAt: r.updatedAt.toUtc(),
              initialStock: initialStock,
            ),
          ));
        }
        return items;
      });
      if (batch.isEmpty) return;
      attempted.addAll(batch.map((e) => e.$1.id));

      final results = await _send(
        batch,
        idOf: (e) => e.$1.id,
        push: (items) => _remote.pushProducts([for (final e in items) e.$2]),
      );

      final now = clock.now().toUtc();
      final rowsById = {for (final (row, _) in batch) row.id: row};
      // Diproses menurut urutan permintaan (lihat [_PushCycle]); yang tidak di-ack tetap PENDING.
      for (final result in results.values) {
        final row = rowsById[result.id];
        if (row == null) continue;
        final key = 'product:${row.id}';
        if (result.isServerError) {
          cycle.reject(
            key,
            () => queue.markProductFailed(_businessId, row.id, result.errorCode!, pushedUpdatedAt: row.updatedAt),
          );
          continue;
        }
        _serverErrorCounts.remove(key);
        if (result.isOk) {
          cycle.accept();
          await queue.markProductSynced(_businessId, row.id, now, pushedUpdatedAt: row.updatedAt);
        } else {
          await queue.markProductFailed(_businessId, row.id, result.errorCode!, pushedUpdatedAt: row.updatedAt);
        }
      }
      // Satu batch ditolak seluruhnya: coba satu item berikutnya saja, agar record rusak di depan
      // antrean tidak menahan yang di belakangnya. Percobaan itu ditolak juga: servernya yang
      // bermasalah, jangan banjiri.
      final rejected = _allServerErrors(results);
      if (rejected && probing) return;
      probing = rejected;
    }
  }

  /// Server masih melayani pull? Dicek sebelum mengirim ulang satu per satu, agar saat outage total
  /// tidak ada permintaan tambahan. Error 401/403 tetap diteruskan agar ditangani [run].
  Future<bool> _isServerHealthy() async {
    try {
      await _remote.pull(since: clock.now().toUtc());
      return true;
    } on NetworkException {
      return false;
    }
  }

  /// Kirim satu batch. Jika dibalas HTTP 500 padahal pull masih dilayani, kirim satu per satu;
  /// item yang tetap 500 dikembalikan sebagai [PushItemResult.serverError].
  Future<Map<String, PushItemResult>> _send<T>(
    List<T> batch, {
    required String Function(T) idOf,
    required Future<List<PushItemResult>> Function(List<T>) push,
  }) async {
    try {
      return {for (final r in await push(batch)) r.id: r};
    } on NetworkException catch (e) {
      if (!e.isServerError || !await _isServerHealthy()) rethrow;
    }

    // Permintaan yang gagal tadi hanya berisi item ini: tidak perlu dikirim ulang.
    if (batch.length == 1) {
      final id = idOf(batch.single);
      return {id: PushItemResult.serverError(id)};
    }
    final results = <String, PushItemResult>{};
    for (final item in batch) {
      try {
        for (final r in await push([item])) {
          results[r.id] = r;
        }
      } on NetworkException catch (e) {
        if (!e.isServerError) rethrow;
        results[idOf(item)] = PushItemResult.serverError(idOf(item));
      }
    }
    return results;
  }

  bool _allServerErrors(Map<String, PushItemResult> results) =>
      results.isNotEmpty && results.values.every((r) => r.isServerError);

  /// Hitung item yang dijawab 500. Hanya item yang pada siklus yang sama DISUSUL unggahan yang
  /// diterima yang dihitung: tanpa bukti itu, item rusak tidak bisa dibedakan dari server yang
  /// menolak semua tulisan (pull bisa tetap jalan). Mengembalikan `true` jika masih ada item PENDING.
  Future<bool> _settleServerErrors(_PushCycle cycle) async {
    var stuck = cycle.unproven.isNotEmpty;
    for (final MapEntry(:key, value: markFailed) in cycle.proven.entries) {
      final count = (_serverErrorCounts[key] ?? 0) + 1;
      if (count < maxConsecutiveServerErrors) {
        _serverErrorCounts[key] = count;
        stuck = true;
        continue;
      }
      _serverErrorCounts.remove(key);
      _errorReporter?.record(
        source: ErrorSource.sync,
        error: const NetworkException('Server sedang bermasalah. Coba lagi nanti.', true),
        stackTrace: StackTrace.current,
        context: 'sync_5xx_$key',
      );
      await markFailed();
    }
    return stuck;
  }

  Future<void> _pushTransactions(_PushCycle cycle) async {
    final queue = _db.syncQueueDao;
    final attempted = <String>{};
    var probing = false;
    while (true) {
      // Jendela diperlebar sebanyak yang sudah dicoba: yang ditolak tetap PENDING.
      final ids = (await queue.eligibleTransactionIds(
        _businessId,
        limit: attempted.length + transactionBatchSize,
      )).where((id) => !attempted.contains(id)).take(probing ? 1 : transactionBatchSize).toList();
      if (ids.isEmpty) return;
      attempted.addAll(ids);

      final views = <TransactionView>[];
      for (final id in ids) {
        final view = await _db.transactionDao.getView(_businessId, id);
        if (view != null) views.add(view);
      }
      if (views.isEmpty) break;
      final payload = [
        for (final v in views)
          TransactionPush(
            id: v.header.id,
            number: v.header.transactionNumber,
            type: v.header.type,
            notes: v.header.notes,
            transactionAt: v.header.transactionAt.toUtc(),
            items: [
              for (final i in v.items)
                TransactionItemPush(
                  id: i.item.id,
                  productId: i.item.productId,
                  quantity: i.item.quantity,
                  unitCostSnapshot: i.item.unitCostSnapshot,
                ),
            ],
          ),
      ];
      final results = await _send(payload, idOf: (t) => t.id, push: _remote.pushTransactions);

      final viewsById = {for (final v in views) v.header.id: v};
      for (final result in results.values) {
        final v = viewsById[result.id];
        if (v == null) continue;
        final key = 'tx:${v.header.id}';
        if (result.isServerError) {
          cycle.reject(key, () => queue.markTransactionFailed(_businessId, v.header.id, result.errorCode!));
          continue;
        }
        _serverErrorCounts.remove(key);
        // Stok server belum memuat STOCK_IN yang lebih dulu tetapi belum diterima, jadi penolakan
        // penjualan ini belum final: biarkan PENDING. Kodenya tidak diperiksa (bisa berupa kalimat).
        if (!result.isOk &&
            v.header.type == TransactionType.stockOut &&
            await queue.hasEarlierUnsentStockIn(_businessId, v.header.id)) {
          continue;
        }
        if (result.isOk) {
          cycle.accept();
          final changed = result.serverNumber != null && result.serverNumber != v.header.transactionNumber;
          await queue.markTransactionSynced(_businessId, v.header.id, number: changed ? result.serverNumber : null);
        } else {
          await queue.markTransactionFailed(_businessId, v.header.id, result.errorCode!);
        }
      }
      final rejected = _allServerErrors(results);
      if (rejected && probing) return;
      probing = rejected;
    }
  }

  Future<void> _pullAll() async {
    final queue = _db.syncQueueDao;
    final since = await queue.lastPullServerTime(_businessId);
    final sinceParam = since?.subtract(pullOverlap);

    String? cursor;
    DateTime? firstServerTime;
    final allProducts = <PulledProduct>[];
    final allTransactions = <PulledTransaction>[];
    var completedAllPages = false;

    for (var page = 0; page < maxPullPages; page++) {
      final result = await _remote.pull(since: sinceParam, cursor: cursor);
      firstServerTime ??= result.serverTime.toUtc();
      allProducts.addAll(result.products);
      allTransactions.addAll(result.transactions);
      if (!result.hasMore) {
        completedAllPages = true;
        break;
      }
      final next = result.nextCursor;
      if (next == null || next == cursor) break;
      cursor = next;
    }

    final merged = await _db.pullMergeDao.applyPull(
      _businessId,
      products: allProducts,
      transactions: allTransactions,
      at: clock.now().toUtc(),
      newId: _ids.newId,
    );

    if (completedAllPages && merged.skippedTransactions == 0 && firstServerTime != null) {
      await queue.saveLastPull(_businessId, firstServerTime, clock.now().toUtc());
    }
  }
}

/// Catatan satu siklus push, untuk memutuskan apakah HTTP 500 memang salah itemnya. Nilai map
/// adalah aksi untuk menandai item itu FAILED.
class _PushCycle {
  /// Server menerima minimal satu item pada siklus ini.
  bool accepted = false;

  /// Dijawab 500 dan belum disusul unggahan yang diterima.
  final Map<String, Future<void> Function()> unproven = {};

  /// Dijawab 500 lalu disusul unggahan yang diterima.
  final Map<String, Future<void> Function()> proven = {};

  void reject(String key, Future<void> Function() markFailed) => unproven[key] = markFailed;

  void accept() {
    accepted = true;
    proven.addAll(unproven);
    unproven.clear();
  }
}
