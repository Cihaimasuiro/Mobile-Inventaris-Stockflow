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
/// `issue` = butuh tindakan pengguna (login ulang / bisnis nonaktif).
class SyncOutcome {
  const SyncOutcome({this.issue, this.offline = false});

  final SyncIssue? issue;
  final bool offline;

  bool get ok => issue == null && !offline;
}

/// Satu siklus sinkronisasi untuk satu bisnis: push produk, push transaksi, lalu pull.
/// Aturan: KONTRAK BERSAMA v1, bagian 7.
///
/// - Produk dikirim dulu; transaksi hanya jika semua produknya sudah dikenal server.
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

  /// Setelah [maxConsecutiveServerErrors] kali berturut-turut gagal HTTP 5xx pada item yang sama,
  /// item dikarantina ke status `FAILED` (`SERVER_ERROR`) agar tidak memblokir antrean di belakangnya.
  final int maxConsecutiveServerErrors;
  final Map<String, int> _serverErrorCounts = {};

  String get _businessId => _session.businessId;

  Future<SyncOutcome> run() async {
    try {
      await _pushProducts();
      await _pushTransactions();
      await _pullAll();
      return const SyncOutcome();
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

  Future<void> _pushProducts() async {
    final queue = _db.syncQueueDao;
    final attempted = <String>{};
    while (true) {
      // Baca pendingProducts dan hitung pendingDelta dalam satu transaksi DB atomik agar
      // transaksi stok lokal yang terjadi bersamaan tidak mengkorupsi initialStock.
      final batch = await _db.transaction(() async {
        final rows = (await queue.pendingProducts(
          _businessId,
          limit: productBatchSize,
        )).where((r) => !attempted.contains(r.id)).toList();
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

      Map<String, PushItemResult> results;
      try {
        results = {
          for (final r in await _remote.pushProducts([for (final e in batch) e.$2])) r.id: r,
        };
      } on NetworkException catch (e, st) {
        if (!e.isServerError) rethrow;
        results = await _isolateProductServerErrors(batch, e, st);
        if (results.isEmpty) rethrow;
      }

      final now = clock.now().toUtc();
      for (final (row, _) in batch) {
        final result = results[row.id];
        if (result == null) continue; // tidak di-ack server: tetap PENDING
        _serverErrorCounts.remove('product:${row.id}');
        if (result.isOk) {
          await queue.markProductSynced(_businessId, row.id, now, pushedUpdatedAt: row.updatedAt);
        } else {
          await queue.markProductFailed(_businessId, row.id, result.errorCode!, pushedUpdatedAt: row.updatedAt);
        }
      }
    }
  }

  /// Memverifikasi server & database sedang sehat sebelum mengisolasi atau mengkarantina item HTTP 500.
  /// Error 401/403 tetap diteruskan agar status sesi/bisnis ditangani [run].
  Future<bool> _isServerHealthy() async {
    try {
      await _remote.pull(since: clock.now().toUtc());
      return true;
    } on NetworkException {
      return false;
    }
  }

  void _recordIsolatedServerError({
    required String key,
    required String id,
    required NetworkException error,
    required StackTrace stackTrace,
    required Map<String, PushItemResult> resolved,
  }) {
    final count = (_serverErrorCounts[key] ?? 0) + 1;
    if (count >= maxConsecutiveServerErrors) {
      _serverErrorCounts.remove(key);
      _errorReporter?.record(source: ErrorSource.sync, error: error, stackTrace: stackTrace, context: 'sync_5xx_$key');
      resolved[id] = PushItemResult.failed(id, 'SERVER_ERROR');
    } else {
      _serverErrorCounts[key] = count;
    }
  }

  Future<Map<String, PushItemResult>> _isolateProductServerErrors(
    List<(ProductRow, ProductPush)> batch,
    NetworkException error,
    StackTrace stackTrace,
  ) async {
    if (!await _isServerHealthy()) return const {};

    final resolved = <String, PushItemResult>{};
    final failedIds = <String>[];
    if (batch.length > 1) {
      for (final (row, push) in batch) {
        try {
          for (final r in await _remote.pushProducts([push])) {
            resolved[r.id] = r;
          }
        } on NetworkException catch (inner) {
          if (!inner.isServerError) rethrow;
          failedIds.add(row.id);
        }
      }
      // Semua item dalam batch multi-item gagal HTTP 500 -> indikasi outage tulis di server,
      // jangan karantina data sehat; biarkan PENDING agar terunggah otomatis saat pulih.
      if (resolved.isEmpty) return const {};
    } else {
      failedIds.add(batch.single.$1.id);
    }

    for (final id in failedIds) {
      _recordIsolatedServerError(key: 'product:$id', id: id, error: error, stackTrace: stackTrace, resolved: resolved);
    }
    return resolved;
  }

  Future<void> _pushTransactions() async {
    final queue = _db.syncQueueDao;
    final attempted = <String>{};
    while (true) {
      final ids = (await queue.eligibleTransactionIds(
        _businessId,
        limit: transactionBatchSize,
      )).where((id) => !attempted.contains(id)).toList();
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
      Map<String, PushItemResult> results;
      try {
        results = {for (final r in await _remote.pushTransactions(payload)) r.id: r};
      } on NetworkException catch (e, st) {
        if (!e.isServerError) rethrow;
        results = await _isolateTransactionServerErrors(payload, e, st);
        if (results.isEmpty) rethrow;
      }

      for (final v in views) {
        final result = results[v.header.id];
        if (result == null) continue;
        _serverErrorCounts.remove('tx:${v.header.id}');
        if (result.isOk) {
          final changed = result.serverNumber != null && result.serverNumber != v.header.transactionNumber;
          await queue.markTransactionSynced(_businessId, v.header.id, number: changed ? result.serverNumber : null);
        } else {
          await queue.markTransactionFailed(_businessId, v.header.id, result.errorCode!);
        }
      }
    }
  }

  Future<Map<String, PushItemResult>> _isolateTransactionServerErrors(
    List<TransactionPush> payload,
    NetworkException error,
    StackTrace stackTrace,
  ) async {
    if (!await _isServerHealthy()) return const {};

    final resolved = <String, PushItemResult>{};
    final failedIds = <String>[];
    if (payload.length > 1) {
      for (final tx in payload) {
        try {
          for (final r in await _remote.pushTransactions([tx])) {
            resolved[r.id] = r;
          }
        } on NetworkException catch (inner) {
          if (!inner.isServerError) rethrow;
          failedIds.add(tx.id);
        }
      }
      // Semua transaksi dalam batch multi-item gagal HTTP 500 -> indikasi outage tulis di server,
      // biarkan seluruh transaksi tetap PENDING.
      if (resolved.isEmpty) return const {};
    } else {
      failedIds.add(payload.single.id);
    }

    for (final id in failedIds) {
      _recordIsolatedServerError(key: 'tx:$id', id: id, error: error, stackTrace: stackTrace, resolved: resolved);
    }
    return resolved;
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
