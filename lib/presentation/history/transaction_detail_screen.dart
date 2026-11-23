import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';

/// Layar 08: Detail Transaksi (FR-17, FR-21). Nomor, status sinkronisasi (dengan aksi Coba lagi
/// untuk FAILED), rincian barang beserta harga modal saat transaksi, catatan, pencatat, waktu.
class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({required this.transactionId, super.key});

  final String transactionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transaction = ref.watch(transactionDetailProvider(transactionId));
    final value = transaction.value;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.history)),
        title: const Text('Detail Transaksi'),
        actions: [
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: SyncStatusChip(status: value.syncStatus)),
            ),
        ],
      ),
      body: transaction.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(messageOf(error))),
        data: (t) => t == null
            ? Center(
                child: Text(
                  'Transaksi tidak ditemukan.',
                  key: const Key('detail-not-found'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            : _DetailBody(transaction: t, onBack: () => popOrGo(context, AppRoutes.history)),
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.transaction, required this.onBack});

  final StockTransaction transaction;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    final session = ref.watch(sessionProvider).value;
    final recordedBy = session != null && session.userId == t.createdBy
        ? '${session.userName} (Owner)'
        : 'Pengguna lain';
    final sign = t.type.sign;
    final infoRows = <Widget>[
      _InfoRow(label: 'Waktu Kejadian', value: formatFullDateTime(t.transactionAt)),
      _InfoRow(label: 'Dicatat Oleh', value: recordedBy),
      _InfoRow(label: 'Total Item & Unit', value: '${t.itemCount} Produk • $sign${t.totalQuantity} Unit'),
      if ((t.notes ?? '').trim().isNotEmpty) _InfoRow(label: 'Catatan', value: t.notes!.trim()),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.type.tint,
            borderRadius: BorderRadius.circular(kRadius),
            border: Border.all(color: t.type.color.withValues(alpha: 0.2)),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${t.type.label}  ',
                  style: TextStyle(color: t.type.textColor, fontWeight: FontWeight.w800),
                ),
                TextSpan(
                  text: '#${t.number}',
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            key: const Key('detail-number'),
            style: const TextStyle(fontSize: 14),
          ),
        ),
        const SizedBox(height: 12),
        _Card(
          children: [
            for (var i = 0; i < infoRows.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.line),
              infoRows[i],
            ],
          ],
        ),
        const SizedBox(height: 16),
        Text('Rincian Barang (${t.itemCount} Item)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _Card(
          children: [
            for (var i = 0; i < t.items.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.line),
              _ItemRow(
                item: t.items[i],
                type: t.type,
                onTap: () => context.push(AppRoutes.product(t.items[i].productId)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        _SyncInfo(transaction: t),
        const SizedBox(height: 16),
        OutlinedButton(key: const Key('detail-back'), onPressed: onBack, child: const Text('Kembali ke Riwayat')),
      ],
    );
  }
}

class _SyncInfo extends ConsumerWidget {
  const _SyncInfo({required this.transaction});

  final StockTransaction transaction;

  Future<void> _retryFailed(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(syncRepositoryProvider).retryFailed();
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    final (background, borderColor, color, icon, message) = switch (t.syncStatus) {
      SyncStatus.synced => (
        AppColors.primarySoft,
        AppColors.primaryLine,
        AppColors.primaryText,
        Icons.cloud_done_outlined,
        'Tersinkron ke Cloud Server',
      ),
      SyncStatus.pending => (
        AppColors.pendingTint,
        AppColors.pending.withValues(alpha: 0.4),
        AppColors.pendingText,
        Icons.schedule,
        'Menunggu sinkronisasi. Data aman di HP.',
      ),
      SyncStatus.failed => (
        AppColors.errorTint,
        AppColors.error.withValues(alpha: 0.28),
        AppColors.error,
        Icons.error_outline,
        'Ditolak server: ${syncErrorMessage(t.syncErrorCode)}',
      ),
    };
    return Semantics(
      liveRegion: t.syncStatus == SyncStatus.failed,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(kRadius),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(icon, color: color, size: 17),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    key: const Key('detail-sync-message'),
                    style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13, height: 1.3),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText('ID: ${t.id}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (t.syncStatus == SyncStatus.failed) ...[
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('detail-retry'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(kMinTouchTarget),
                  backgroundColor: AppColors.error,
                ),
                onPressed: () => _retryFailed(context, ref),
                child: const Text('Coba lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Column(children: children),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.type, required this.onTap});

  final StockTransactionItem item;
  final TransactionType type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      hint: 'Lihat detail produk',
      child: InkWell(
        key: Key('detail-item-${item.productId}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ProductMonogram(name: item.productName, size: 40, borderRadius: 8, soft: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Modal: ${formatRupiah(item.unitCostSnapshot)}/${item.unit}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${type.sign}${item.quantity} ${item.unit}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: type.textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 108, maxWidth: 124),
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
