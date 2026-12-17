import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/history/transaction_tile.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

typedef _DateGroup = ({String label, List<StockTransaction> items});

List<_DateGroup> _groupTransactionsByDate(List<StockTransaction> transactions) {
  final groups = <_DateGroup>[];
  for (final tx in transactions) {
    final label = formatDateGroupHeader(tx.transactionAt);
    if (groups.isNotEmpty && groups.last.label == label) {
      groups.last.items.add(tx);
    } else {
      groups.add((label: label, items: [tx]));
    }
  }
  return groups;
}

/// Layar 06: Riwayat dan Sync (FR-19 sampai FR-22). Dikelompokkan per tanggal, filter jenis,
/// tombol Sinkronkan, dan titik status sinkronisasi.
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
      final groups = _groupTransactionsByDate(items);

      content = ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        itemCount: groups.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == groups.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: OutlinedButton(
                key: const Key('history-load-more'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouchTarget)),
                onPressed: isLoadingMore ? null : _loadMore,
                child: isLoadingMore
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Muat lebih banyak'),
              ),
            );
          }

          final group = groups[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    group.label,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: AppColors.muted,
                    ),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(kCardRadius),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < group.items.length; i++) ...[
                        if (i > 0)
                          const Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: AppColors.line),
                        TransactionTile(
                          key: ValueKey('tx-${group.items[i].id}'),
                          transaction: group.items[i],
                          grouped: true,
                          borderRadius: BorderRadius.vertical(
                            top: i == 0 ? const Radius.circular(kCardRadius) : Radius.zero,
                            bottom: i == group.items.length - 1 ? const Radius.circular(kCardRadius) : Radius.zero,
                          ),
                          onTap: () => context.push(AppRoutes.transaction(group.items[i].id)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          Container(
            color: AppColors.primary,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 14),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Riwayat',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: AppColors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const _SyncNowButton(),
              ],
            ),
          ),
          Container(
            color: AppColors.white,
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: _FilterBar(selected: _filter, onChanged: _onFilterChanged),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.line),
          const SyncStatusLine(),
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
        side: BorderSide(color: isSelected ? AppColors.primary : AppColors.lineStrong),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: isSelected ? AppColors.white : AppColors.inkSoft,
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        pill(const Key('filter-all'), 'Semua', null),
        pill(const Key('filter-in'), 'Masuk', TransactionType.stockIn),
        pill(const Key('filter-out'), 'Keluar', TransactionType.stockOut),
      ],
    );
  }
}

class _SyncNowButton extends ConsumerWidget {
  const _SyncNowButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing = ref.watch(syncSummaryProvider).value?.isSyncing ?? false;
    return Semantics(
      button: true,
      label: 'Sinkronkan data sekarang',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('sync-now'),
          borderRadius: BorderRadius.circular(999),
          onTap: syncing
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: AppColors.primaryDark, borderRadius: BorderRadius.circular(999)),
                child: syncing
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sync, size: 15, color: AppColors.white),
                          SizedBox(width: 6),
                          Text(
                            'Sinkronkan',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.white),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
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
