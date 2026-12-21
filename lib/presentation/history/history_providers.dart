import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

/// Jumlah transaksi per halaman pada Layar 06 (FR-21).
const int kHistoryPageSize = 50;

typedef HistoryFilterArgs = ({TransactionType? type, String query, DateTime? startDate, DateTime? endDate, int limit});

/// Riwayat terbaru dulu. Argumen `null` = semua jenis (filter ALL).
final transactionListProvider = StreamProvider.autoDispose.family<List<StockTransaction>, TransactionType?>(
  (ref, type) => ref.watch(transactionRepositoryProvider).watchTransactions(type: type),
);

/// Riwayat terbaru dulu dengan batas halaman, pencarian lokal, dan rentang tanggal (FR-21).
final paginatedTransactionListProvider = StreamProvider.autoDispose.family<List<StockTransaction>, HistoryFilterArgs>(
  (ref, args) => ref
      .watch(transactionRepositoryProvider)
      .watchTransactions(
        type: args.type,
        query: args.query,
        startDate: args.startDate,
        endDate: args.endDate,
        limit: args.limit,
      ),
);

final transactionDetailProvider = StreamProvider.autoDispose.family<StockTransaction?, String>(
  (ref, id) => ref.watch(transactionRepositoryProvider).watchTransaction(id),
);
