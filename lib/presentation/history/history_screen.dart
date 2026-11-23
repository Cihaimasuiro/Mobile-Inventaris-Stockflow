import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/history/transaction_tile.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

/// Layar 06: Riwayat dan Sync (FR-19 sampai FR-22). Terbaru dulu, filter jenis, tombol Sync Now,
/// dan indikator PENDING/FAILED.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// `null` = ALL.
  TransactionType? _filter;
  int _limit = kHistoryPageSize;
  int _loadedLimit = kHistoryPageSize;
  List<StockTransaction>? _cachedRawItems;

  void _onFilterChanged(TransactionType? type) {
    if (type == _filter) return;
    setState(() {
      _filter = type;
      _limit = kHistoryPageSize;
      _loadedLimit = kHistoryPageSize;
      _cachedRawItems = null;
    });
  }

  void _loadMore() => setState(() => _limit += kHistoryPageSize);

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(paginatedTransactionListProvider((type: _filter, limit: _limit + 1)));
    final latestItems = transactions.value;
    if (latestItems != null) {
      _cachedRawItems = latestItems;
      _loadedLimit = _limit;
    }
    final rawItems = latestItems ?? _cachedRawItems;
    final effectiveLimit = latestItems != null ? _limit : _loadedLimit;
    final isLoadingMore = transactions.isLoading && rawItems != null;

    Widget content;
    if (transactions.hasError) {
      content = Center(child: Text(messageOf(transactions.error!)));
    } else if (rawItems == null) {
      content = const Center(child: CircularProgressIndicator());
    } else if (rawItems.isEmpty) {
      content = _EmptyHistory(filter: _filter);
    } else {
      final hasMore = rawItems.length > effectiveLimit;
      final items = hasMore ? rawItems.sublist(0, effectiveLimit) : rawItems;
      content = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: items.length + (hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index == items.length) {
            return OutlinedButton(
              key: const Key('history-load-more'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouchTarget)),
              onPressed: isLoadingMore ? null : _loadMore,
              child: isLoadingMore
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Muat lebih banyak'),
            );
          }
          final transaction = items[index];
          return TransactionTile(
            key: ValueKey('tx-${transaction.id}'),
            transaction: transaction,
            onTap: () => context.push(AppRoutes.transaction(transaction.id)),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat Stok'), actions: const [_SyncNowButton(), SizedBox(width: 12)]),
      body: Column(
        children: [
          const SyncStatusLine(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _FilterBar(selected: _filter, onChanged: _onFilterChanged),
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onChanged});

  final TransactionType? selected;
  final ValueChanged<TransactionType?> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget pill(Key key, String label, TransactionType? value) {
      final isSelected = selected == value;
      return ChoiceChip(
        key: key,
        label: Text(label),
        selected: isSelected,
        showCheckmark: false,
        onSelected: (_) => onChanged(value),
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.white,
        side: BorderSide(color: isSelected ? AppColors.primary : AppColors.line),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: isSelected ? AppColors.white : AppColors.inkSoft,
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        pill(const Key('filter-all'), 'Semua', null),
        pill(const Key('filter-in'), 'Masuk (IN)', TransactionType.stockIn),
        pill(const Key('filter-out'), 'Keluar (OUT)', TransactionType.stockOut),
      ],
    );
  }
}

class _SyncNowButton extends ConsumerWidget {
  const _SyncNowButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing = ref.watch(syncSummaryProvider).value?.isSyncing ?? false;
    return Center(
      child: OutlinedButton(
        key: const Key('sync-now'),
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.primarySoft,
          foregroundColor: AppColors.primaryText,
          disabledBackgroundColor: AppColors.primarySoft,
          disabledForegroundColor: AppColors.primaryText,
          side: const BorderSide(color: AppColors.primaryLine),
          shape: const StadiumBorder(),
          minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        onPressed: syncing
            ? null
            : () async {
                try {
                  await ref.read(syncRepositoryProvider).syncNow();
                } on Object catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
                }
              },
        child: syncing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryText),
              )
            : const Text('Sync Now'),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.filter});

  final TransactionType? filter;

  String get _message => switch (filter) {
    TransactionType.stockIn => 'Belum ada transaksi masuk.',
    TransactionType.stockOut => 'Belum ada transaksi keluar.',
    null => 'Belum ada transaksi.',
  };

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.receipt_long_outlined, size: 36, color: AppColors.subtle),
            const SizedBox(height: 10),
            Text(
              _message,
              key: const Key('history-empty'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
